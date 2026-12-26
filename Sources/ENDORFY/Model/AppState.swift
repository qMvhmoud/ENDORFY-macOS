import AppKit
import EndorfyCore
import SwiftUI

enum Route { case home, driver, settings, wallpaper }

enum Page: String, CaseIterable, Identifiable {
    case lighting, changekey, macro, performance, configManage, other
    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .lighting: return "keyboardMenu.light"
        case .changekey: return "keyboardMenu.keyRemap"
        case .macro: return "keyboardMenu.macro"
        case .performance: return "keyboardMenu.performance"
        case .configManage: return "keyboardMenu.configManage"
        case .other: return "keyboardMenu.other"
        }
    }

    var symbol: String {
        switch self {
        case .lighting: return "cloud"
        case .changekey: return "pencil.line"
        case .macro: return "doc.text"
        case .performance: return "chart.bar.fill"
        case .configManage: return "square.grid.3x3.fill"
        case .other: return "gearshape"
        }
    }
}

enum ThemeMode: String, CaseIterable { case light, dark, auto }

struct Toast: Identifiable, Equatable {
    enum Kind { case success, warning, error }
    let id = UUID()
    let kind: Kind
    let text: String
}

/// Wallpapers from the configurator's background page.
struct Wallpaper: Identifiable, Hashable {
    let id: String
    let file: String
    let nameKey: String
    static let all: [Wallpaper] = [
        Wallpaper(id: "dark01", file: "images/wallpapers/DarkMode01.webp", nameKey: "wallpaperPage.dark01Full"),
        Wallpaper(id: "dark02", file: "images/wallpapers/DarkMode02.webp", nameKey: "wallpaperPage.dark02Full"),
        Wallpaper(id: "extra01", file: "images/wallpapers/Extra01.webp", nameKey: "wallpaperPage.extra01Full"),
        Wallpaper(id: "light01", file: "images/wallpapers/LightMode01.webp", nameKey: "wallpaperPage.light01Full"),
        Wallpaper(id: "light02", file: "images/wallpapers/LightMode02.webp", nameKey: "wallpaperPage.light02Full"),
    ]
}

@MainActor
final class AppState: ObservableObject {
    @Published var route: Route = .home
    @Published var page: Page = .lighting
    @Published var demoMode = false
    @Published var session: KeyboardSession?
    @Published var connecting = false
    @Published var toast: Toast?
    @Published var needsPermission = false
    /// The open firmware update dialog.
    @Published var firmware: FirmwareUpdater?
    /// Where the settings page was opened from (`backToPage`); firmware tools need the driver page.
    @Published var settingsFrom: Route = .home

    private static let defaults = UserDefaults.standard
    @Published var language: String { didSet { Self.defaults.set(language, forKey: "ENDORFY-hub-lang") } }
    @Published var themeMode: String { didSet { Self.defaults.set(themeMode, forKey: "theme-mode") } }
    @Published var baseColorHex: String { didSet { Self.defaults.set(baseColorHex, forKey: "theme-color") } }
    @Published var wallpaperID: String { didSet { Self.defaults.set(wallpaperID, forKey: "global-bg-id") } }
    @Published var wallpaperBlur: Double { didSet { Self.defaults.set(wallpaperBlur, forKey: "global-bg-blur") } }
    @Published var wallpaperBrightness: Double { didSet { Self.defaults.set(wallpaperBrightness, forKey: "global-bg-brightness") } }

    let hid = HIDManager()
    private var toastTask: Task<Void, Never>?

    init() {
        let d = Self.defaults
        if let l = d.string(forKey: "ENDORFY-hub-lang") {
            language = l
        } else {
            let pref = String(Locale.preferredLanguages.first?.prefix(2) ?? "en").lowercased()
            language = I18n.languages.contains { $0.code == pref } ? pref : "en"
        }
        themeMode = d.string(forKey: "theme-mode") ?? ThemeMode.auto.rawValue
        baseColorHex = d.string(forKey: "theme-color") ?? ""
        wallpaperID = d.string(forKey: "global-bg-id") ?? ""
        wallpaperBlur = d.object(forKey: "global-bg-blur") as? Double ?? 0
        wallpaperBrightness = d.object(forKey: "global-bg-brightness") as? Double ?? 100
        hid.onRemove = { [weak self] kb in self?.deviceRemoved(kb) }
        hid.start()
    }

    func t(_ key: String, _ args: [String: String] = [:]) -> String { I18n.text(key, locale: language, args: args) }

    /// Catalog key names are either plain labels ("Esc") or i18n keys ("changeKey.keyArrayTips.mute").
    func label(_ s: String) -> String { s.hasPrefix("changeKey.") ? t(s) : s }

    func show(_ kind: Toast.Kind, _ text: String) {
        toast = Toast(kind: kind, text: text)
        toastTask?.cancel()
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if !Task.isCancelled { self.toast = nil }
        }
    }

    var colorScheme: ColorScheme? {
        switch ThemeMode(rawValue: themeMode) ?? .auto {
        case .light: return .light
        case .dark: return .dark
        case .auto: return nil
        }
    }

    // MARK: Connection

    func connect(_ kb: HIDKeyboard) async {
        guard let (model, linkType) = DeviceModel.find(pid: kb.productID), let layout = Layout.load(model.layoutFile) else {
            show(.error, t("driver.errorConfigNotFound"))
            return
        }
        hid.refreshAccess()
        connecting = true
        defer { connecting = false }
        do {
            try kb.open()
        } catch HIDError.accessDenied {
            hid.requestAccess()
            needsPermission = true
            return
        } catch {
            show(.error, error.localizedDescription)
            return
        }
        let link = KeyboardLink(hid: kb, link: linkType)
        if linkType == .dongle {
            // No answer counts as offline too: loading would only time out on every command.
            let r = try? await link.fixed(.online)
            guard let r, r.count > 8, r[7] == 0xFF || r[8] == 0xFF else {
                kb.close()
                show(.warning, t("driver.deviceOffline"))
                return
            }
        }
        let s = KeyboardSession(model: model, layout: layout, connection: linkType, link: link)
        session = s
        route = .driver
        page = .lighting
        do {
            try await s.load()
        } catch {
            show(.error, error.localizedDescription)
            disconnect()
        }
    }

    func enterDemo() {
        let model = DeviceModel.demo
        guard let layout = Layout.load(model.layoutFile) else { return }
        demoMode = true
        let s = KeyboardSession(model: model, layout: layout, connection: .wired, link: nil)
        Task { try? await s.load() }
        session = s
    }

    /// The top bar's demo button: leaves any real keyboard and shows the demo device list.
    func enterDemoFromTopBar() {
        if session != nil { disconnect() }
        enterDemo()
        route = .home
    }

    func openDemoDevice() {
        if session == nil { enterDemo() }
        route = .driver
        page = .lighting
    }

    func exitDemo() {
        demoMode = false
        if session?.isDemo == true { session = nil }
        route = .home
    }

    func disconnect() {
        session?.link?.hid.close()
        session = nil
        route = .home
    }

    /// The current keyboard was unplugged: back to the device list, as the configurator's disconnect
    /// listener (`Oe`) does, except while a firmware update is running or showing its success page.
    private func deviceRemoved(_ kb: HIDKeyboard) {
        if let fw = firmware, !fw.demo { fw.deviceRemoved(kb) }
        guard let link = session?.link, link.hid === kb else { return }
        if firmware != nil { return }
        disconnect()
    }

    // MARK: Settings and firmware

    func openSettings() {
        if route != .settings { settingsFrom = route }
        route = .settings
    }

    /// The tools the settings card lists (`FirmwareTools`): only when opened from the driver page.
    var firmwareTools: [ThockFirmware.Tool] {
        guard settingsFrom == .driver, let s = session else { return [] }
        if s.isDemo { return ThockFirmware.tools.filter { ThockFirmware.demoPIDs.contains($0.pid) } }
        guard let kb = s.link?.hid else { return [] }
        return ThockFirmware.tools(forPID: kb.productID, vendorID: kb.vendorID)
    }

    func openFirmware(_ tool: ThockFirmware.Tool) {
        firmware = FirmwareUpdater(tool: tool, demo: session?.isDemo ?? true, state: self)
    }

    /// Hides the dialog; `returnHome` goes back to the device list as `Ox` does.
    func closeFirmware(returnHome: Bool) {
        firmware = nil
        guard returnHome else { return }
        if session?.isDemo == false { disconnect() } else { route = .home }
    }

    func goHome() {
        if session?.isDemo == false { disconnect() } else { route = .home }
    }

    /// Re-reads everything from the keyboard (top-bar refresh button).
    func reload() async {
        guard let s = session else { return }
        do {
            try await s.load()
            show(.success, t("dataLoading.finishTitle"))
        } catch {
            show(.error, error.localizedDescription)
        }
    }

    /// Key cap text as the configurator draws it (`Oe`): macro-bound keys say "Macro", others show the catalog
    /// name of their current code, shortened by `Ce` (Right-/Left- → R-/L-, spaces → "-").
    /// Labels are looked up for every key on every redraw, so they are kept until the keymap, the
    /// session or the language changes.
    private var labelCache: [String: String] = [:]
    private var labelCacheStamp = ""

    func keyCapLabel(_ k: Layout.Key, session: KeyboardSession, layer: Int = 0) -> String {
        let stamp = "\(ObjectIdentifier(session).hashValue)|\(session.layersVersion)|\(language)"
        if stamp != labelCacheStamp {
            labelCache.removeAll(keepingCapacity: true)
            labelCacheStamp = stamp
        }
        let cacheKey = "\(layer)|\(k.KeyCode)|\(k.name)"
        if let hit = labelCache[cacheKey] { return hit }
        let value = computeKeyCapLabel(k, session: session, layer: layer)
        labelCache[cacheKey] = value
        return value
    }

    private func computeKeyCapLabel(_ k: Layout.Key, session: KeyboardSession, layer: Int) -> String {
        var name = k.name
        if let idx = session.matrixIndex(of: k.KeyCode), let code = session.code(layer: layer, index: idx) {
            if code.hasPrefix("70") || code.hasPrefix("71") { return t("changeKey.macroName") }
            if let c = Catalog.byCode[code] {
                name = label(c.keyName)
            } else if let lk = session.layout.keyLayoutArr.first(where: { $0.KeyCode == code }) {
                name = lk.keyName
            }
        }
        return Self.shorten(name)
    }

    static func shorten(_ s: String) -> String {
        var r = s.replacingOccurrences(of: "——", with: " ")
        if let m = r.range(of: #"^Right[\s\-—]+"#, options: [.regularExpression, .caseInsensitive]) { r.replaceSubrange(m, with: "R-") }
        if let m = r.range(of: #"^Left[\s\-—]+"#, options: [.regularExpression, .caseInsensitive]) { r.replaceSubrange(m, with: "L-") }
        return r.replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
    }

    /// Demo-mode guard used by every page that would write to the keyboard.
    func blockedInDemo(_ key: String = "otherSetting.demoModeError") -> Bool {
        guard session?.isDemo == true else { return false }
        show(.error, t(key))
        return true
    }

    /// Connected keyboards this app supports, wired first (the home list's order).
    var supportedKeyboards: [HIDKeyboard] {
        hid.keyboards.filter { DeviceModel.find(pid: $0.productID) != nil }
            .sorted { (DeviceModel.find(pid: $0.productID)?.1.rawValue ?? 9, $0.productID) < (DeviceModel.find(pid: $1.productID)?.1.rawValue ?? 9, $1.productID) }
    }

    /// Writes a stored config to the keyboard, as the Configuration page and the sidebar's config menu do.
    /// Each of those shows its own success and failure messages in the original.
    func applyConfig(_ id: Int, on session: KeyboardSession, success: String, failure: String, then: (() -> Void)? = nil) {
        guard id != session.currentProfileID else { return }
        session.saveLocal()
        guard let profile = session.profiles.profile(id) ?? (id == 0 ? session.snapshot(fileID: 0, name: "Onboard Config 1") : nil) else { return }
        Task { @MainActor in
            do {
                try await session.apply(profile)
                then?()
                self.show(.success, success)
            } catch {
                NSLog("ENDORFY: applying config %d failed: %@", id, String(describing: error))
                self.show(.error, failure)
            }
        }
    }

    func run(_ op: @escaping () async throws -> Void, success: String? = nil) {
        Task { @MainActor in
            do {
                try await op()
                if let success { self.show(.success, success) }
            } catch {
                self.show(.error, error.localizedDescription)
            }
        }
    }
}
