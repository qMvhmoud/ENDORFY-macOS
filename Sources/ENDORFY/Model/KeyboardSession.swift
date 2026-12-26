import EndorfyCore
import Foundation

/// The connected (or demo) keyboard: its tables, as the configurator's `useKeyBoardStore` keeps them.
@MainActor
final class KeyboardSession: ObservableObject {
    let model: DeviceModel
    let layout: Layout
    let connection: ThockProtocol.Link
    let link: KeyboardLink?
    let profiles: ProfileStore
    var isDemo: Bool { link == nil }

    @Published var basic: [UInt8] = []
    @Published var funcArea = [UInt8](repeating: 0, count: 64)
    @Published var defaultMatrix: [UInt8] = [] { didSet { matrixIndexMap = nil } }
    /// 0 Windows base, 1 Mac base, 2 Fn1, 3 Fn2.
    @Published var layers: [[UInt8]] = [[], [], [], []] { didSet { layersVersion &+= 1 } }
    /// Bumped on every keymap change, so label caches know when to drop their entries.
    private(set) var layersVersion = 0
    private var matrixIndexMap: [UInt32: Int]?
    @Published var keyColors: [UInt8] = []
    @Published var macros: [Macro] = Macro.defaults()
    @Published var currentProfileID = 0
    @Published var currentLayer = 0

    @Published var battery: Int?
    @Published var firmwareVersion = ""
    @Published var receiverVersion = ""
    @Published var loadProgress: Double?
    @Published var busy = false

    var profileNumber: Int { Int(funcArea.first ?? 0) }
    var matrixSize: Int { layout.basicInfo.matrixSize }
    var profileSize: Int { layout.basicInfo.profileSize }

    init(model: DeviceModel, layout: Layout, connection: ThockProtocol.Link, link: KeyboardLink?) {
        self.model = model
        self.layout = layout
        self.connection = connection
        self.link = link
        profiles = ProfileStore(model: model, deviceType: layout.basicInfo.deviceType, inMemory: link == nil)
    }

    // MARK: Loading

    func load() async throws {
        guard let link else { loadDemo(); return }
        let m = matrixSize
        let steps: Double = 9
        var done = 0.0
        func tick() { done += 1; loadProgress = min(1, done / steps) }
        loadProgress = 0
        defer { loadProgress = nil }
        let current = try await link.read(.readFunc, total: 1); tick()
        basic = try await link.read(.readBasic, total: 34); tick()
        let profile = Int(current.first ?? 0)
        funcArea = try await link.read(.readFunc, total: profileSize, page: profile); tick()
        defaultMatrix = try await link.read(.readDefaultMatrix, total: m); tick()
        layers[0] = try await link.read(.readMatrix, total: m, page: 0); tick()
        layers[1] = try await link.read(.readMatrix, total: m, page: 1); tick()
        layers[2] = try await link.read(.readFnMatrix, total: m, page: 0); tick()
        layers[3] = try await link.read(.readFnMatrix, total: m, page: 1); tick()
        keyColors = try await link.read(.readKeyColors, total: m); tick()
        syncProfilesAfterLoad()
        await refreshStatus()
    }

    func refreshStatus() async {
        guard let link else { return }
        if connection == .wired {
            firmwareVersion = await link.version(.firmwareVersion)
        } else {
            receiverVersion = await link.version(.receiverVersion)
            battery = await link.batteryPercent()
        }
    }

    private func loadDemo() {
        let d = layout.defaultMatrix
        let def = Hex.bytes(d.defaultkeymatrix ?? [])
        defaultMatrix = def
        layers = [def, Hex.bytes(d.macLayerArr ?? []), Hex.bytes(d.fnLayerArr ?? []), Hex.bytes(d.fn2LayerArr ?? [])]
        keyColors = Hex.bytes(d.maincustomBoligthArr ?? []).isEmpty ? [UInt8](repeating: 0, count: matrixSize) : Hex.bytes(d.maincustomBoligthArr ?? [])
        var f = [UInt8](repeating: 0, count: profileSize)
        f[FuncField.lightMode] = 0x01; f[FuncField.brightness] = 2; f[FuncField.speed] = 2
        f[FuncField.multicolor] = 0xFF; f[FuncField.red] = 0xFF; f[FuncField.green] = 0x00; f[FuncField.blue] = 0x80
        f[FuncField.sixKeyRollover] = 0xFF; f[FuncField.pollingRate] = 3
        funcArea = f
        basic = []
        syncProfilesAfterLoad()
    }

    /// The device holds the truth for the active configuration; macros live only on the computer.
    private func syncProfilesAfterLoad() {
        currentProfileID = profiles.activeFileID
        if let p = profiles.profile(currentProfileID) {
            macros = Self.normalized(p.macroInfo)
        } else if let onboard = profiles.profile(0) {
            currentProfileID = 0
            macros = Self.normalized(onboard.macroInfo)
        } else {
            macros = Macro.defaults()
        }
        saveLocal()
    }

    static func normalized(_ list: [Macro]) -> [Macro] {
        var out = Array(list.prefix(16))
        while out.count < 16 { out.append(Macro(id: out.count, name: "M\(out.count + 1)")) }
        return out
    }

    // MARK: Snapshot (`O3`) and local save (`X3`)

    func snapshot(fileID: Int, name: String) -> DeviceProfile {
        DeviceProfile(fileID: fileID, name: name,
                      funcInformationInfo: Hex.strings(funcArea), keyColorInformation: Hex.strings(keyColors),
                      basicDeviceInfo: Hex.strings(layers[0]), macMatrixInformation: Hex.strings(layers[1]),
                      fn1MatrixInformation: Hex.strings(layers[2]), fn2MatrixInformation: Hex.strings(layers[3]),
                      macroInfo: macros)
    }

    func saveLocal() {
        let name = profiles.profile(currentProfileID)?.name ?? "Onboard Config 1"
        var p = snapshot(fileID: currentProfileID, name: name)
        p.createConfigFile = true
        profiles.upsert(p)
        profiles.setActive(currentProfileID)
    }

    // MARK: Writes

    private func perform(_ op: @escaping @MainActor (KeyboardLink) async throws -> Void) async throws {
        guard let link else { saveLocal(); return }
        busy = true
        defer { busy = false }
        try await op(link)
        saveLocal()
    }

    /// `Ye`: change some bytes of the functional area and rewrite all of it with command 06.
    func setFunc(_ changes: [(Int, UInt8)]) async throws {
        for (off, v) in changes where off < funcArea.count { funcArea[off] = v }
        let area = funcArea
        let page = profileNumber
        try await perform { try await $0.write(.writeFunc, data: area, page: page) }
    }

    /// `j3`: layers 0/1 use command 09, layers 2/3 use 27; pages 0/1.
    func writeLayer(_ layer: Int, _ matrix: [UInt8]) async throws {
        layers[layer] = matrix
        let cmd: ThockProtocol.Command = layer < 2 ? .writeMatrix : .writeFnMatrix
        try await perform { try await $0.write(cmd, data: matrix, page: layer % 2) }
    }

    func writeKeyColors(_ colors: [UInt8]) async throws {
        keyColors = colors
        try await perform { try await $0.write(.writeKeyColors, data: colors) }
    }

    func writeMacros(_ list: [Macro]) async throws {
        macros = list
        let blob = MacroCodec.blob(list)
        try await perform { try await $0.write(.writeMacros, data: blob) }
    }

    /// Applies a stored configuration: func, four layers, colours, then macros (configurator `z0`).
    func apply(_ p: DeviceProfile) async throws {
        loadProgress = 0
        defer { loadProgress = nil }
        let f = Hex.bytes(p.funcInformationInfo)
        let ls = [p.basicDeviceInfo, p.macMatrixInformation, p.fn1MatrixInformation, p.fn2MatrixInformation].map(Hex.bytes)
        let colors = Hex.bytes(p.keyColorInformation)
        let ms = Self.normalized(p.macroInfo)
        let blob = MacroCodec.blob(ms)
        if let link {
            busy = true
            defer { busy = false }
            let total = Double([f.count, ls[0].count, ls[1].count, ls[2].count, ls[3].count, colors.count, blob.count]
                .reduce(0) { $0 + max(1, ($1 + connection.chunk - 1) / connection.chunk) })
            var n = 0.0
            let tick = { n += 1; self.loadProgress = min(1, n / total) }
            if f.count == profileSize { try await link.write(.writeFunc, data: f, page: Int(f[0]), progress: tick) }
            for (i, l) in ls.enumerated() where l.count == matrixSize {
                try await link.write(i < 2 ? .writeMatrix : .writeFnMatrix, data: l, page: i % 2, progress: tick)
            }
            if colors.count == matrixSize { try await link.write(.writeKeyColors, data: colors, progress: tick) }
            try await link.write(.writeMacros, data: blob, progress: tick)
        }
        if f.count == profileSize { funcArea = f }
        for (i, l) in ls.enumerated() where l.count == matrixSize { layers[i] = l }
        if colors.count == matrixSize { keyColors = colors }
        macros = ms
        currentProfileID = p.fileID
        profiles.setActive(p.fileID)
        saveLocal()
    }

    func factoryReset() async throws {
        guard let link else { return }
        try await link.factoryReset()
    }

    // MARK: Key matrix helpers (`hr`)

    /// Matrix index of a layout key: position of its code in the factory matrix (command 07), in 3-byte steps.
    /// Matrix position of a key's default code (the first match, as the original's linear search finds).
    func matrixIndex(of code: String) -> Int? {
        let target = Hex.bytes(code.split(separator: " ").map(String.init))
        guard target.count == 3 else { return nil }
        if matrixIndexMap == nil {
            var map: [UInt32: Int] = [:]
            var i = 0
            while i + 2 < defaultMatrix.count {
                let key = UInt32(defaultMatrix[i]) << 16 | UInt32(defaultMatrix[i + 1]) << 8 | UInt32(defaultMatrix[i + 2])
                if map[key] == nil { map[key] = i / 3 }
                i += 3
            }
            matrixIndexMap = map
        }
        return matrixIndexMap?[UInt32(target[0]) << 16 | UInt32(target[1]) << 8 | UInt32(target[2])]
    }

    func code(layer: Int, index: Int) -> String? {
        let m = layers[layer]
        guard index * 3 + 2 < m.count else { return nil }
        return String(format: "%02X %02X %02X", m[index * 3], m[index * 3 + 1], m[index * 3 + 2])
    }

    func color(index: Int) -> (UInt8, UInt8, UInt8)? {
        guard index * 3 + 2 < keyColors.count else { return nil }
        return (keyColors[index * 3], keyColors[index * 3 + 1], keyColors[index * 3 + 2])
    }

    var currentMode: Layout.LightMode? {
        let cmd = String(format: "%02X", funcArea[FuncField.lightMode])
        return layout.mainBackLight.first { $0.command.uppercased() == cmd }
    }

    var brightnessMax: Int { max(1, layout.lightConfig.mainBackLightSupport - 1) }
    var speedMax: Int { max(1, layout.lightConfig.mainBackLightSpeedSupport - 1) }
}
