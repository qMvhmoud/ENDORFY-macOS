import AppKit
import ImageIO
import EndorfyCore
import Foundation

enum Res {
    /// Folder holding the configurator's data and images (inside the .app, or SwiftPM's bundle under `swift run`).
    static let root: URL = {
        if let r = Bundle.main.resourceURL?.appendingPathComponent("Resources"),
           FileManager.default.fileExists(atPath: r.appendingPathComponent("i18n.json").path) { return r }
        return Bundle.module.resourceURL!.appendingPathComponent("Resources")
    }()

    static func url(_ path: String) -> URL {
        root.appendingPathComponent(path.hasPrefix("./") ? String(path.dropFirst(2)) : path)
    }

    static func data(_ path: String) -> Data? { try? Data(contentsOf: url(path)) }

    private static var imageCache: [String: NSImage] = [:]
    private static var fullImage: (path: String, image: NSImage)?

    /// Small images (icons, device pictures, thumbnails) are cached. With `maxPixel` the image is decoded at
    /// that size instead of its full resolution, so a 1920-px wallpaper shown as a thumbnail costs ~0.5 MB
    /// rather than ~8 MB.
    static func image(_ path: String, maxPixel: Int? = nil) -> NSImage? {
        let key = maxPixel.map { "\(path)@\($0)" } ?? path
        if let i = imageCache[key] { return i }
        let loaded: NSImage?
        if let maxPixel { loaded = downsampled(path, maxPixel: maxPixel) } else { loaded = NSImage(contentsOf: url(path)) }
        guard let i = loaded else { return nil }
        imageCache[key] = i
        return i
    }

    /// A full-resolution image that only one view shows at a time (the window wallpaper): only the latest
    /// one is kept.
    static func fullSizeImage(_ path: String) -> NSImage? {
        if let f = fullImage, f.path == path { return f.image }
        guard let i = NSImage(contentsOf: url(path)) else { return nil }
        fullImage = (path, i)
        return i
    }

    private static func downsampled(_ path: String, maxPixel: Int) -> NSImage? {
        guard let src = CGImageSourceCreateWithURL(url(path) as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2))
    }

    static func decode<T: Decodable>(_ type: T.Type, _ path: String) -> T? {
        guard let d = data(path) else { return nil }
        do { return try JSONDecoder().decode(T.self, from: d) } catch {
            NSLog("ENDORFY: cannot decode \(path): \(error)")
            return nil
        }
    }
}

/// Accepts "57", 57 or 57.5 in the layout files.
struct Num: Codable, Hashable {
    let value: Double
    init(_ v: Double) { value = v }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) { value = d } else if let s = try? c.decode(String.self) { value = Double(s) ?? 0 } else { value = 0 }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(value)
    }
}

// MARK: - Device registry (configurator table K5 and the device configs)

struct DeviceModel: Hashable {
    let name: String
    let layoutFile: String
    let image: String
    let wiredPID: Int
    let donglePID: Int
    /// `ids.join("")`, the key for stored profiles and exported files.
    var configID: String { "\(ThockProtocol.vendorID)\(wiredPID)\(donglePID)" }

    static let all: [DeviceModel] = [
        DeviceModel(name: "Thock V2 75% Wireless", layoutFile: "K90-US", image: "images/devices/connect-k90-CZ-keyboard.webp", wiredPID: 212, donglePID: 213),
        DeviceModel(name: "Thock V2 TKL Wireless", layoutFile: "K82-US", image: "images/devices/connect-k82-US-keyboard.webp", wiredPID: 192, donglePID: 193),
        DeviceModel(name: "Thock V2 Wireless", layoutFile: "K87-US", image: "images/devices/connect-k87-US-keyboard.webp", wiredPID: 198, donglePID: 199),
        DeviceModel(name: "Thock V2 75% Wireless", layoutFile: "K90-US", image: "images/devices/connect-k90-US-keyboard.webp", wiredPID: 196, donglePID: 197),
        DeviceModel(name: "Thock V2 Compact Wireless", layoutFile: "K89-US", image: "images/devices/connect-k89-US-keyboard.webp", wiredPID: 194, donglePID: 195),
        DeviceModel(name: "Thock V2 TKL Wireless", layoutFile: "K82-w-US", image: "images/devices/connect-k82-w-US-keyboard.webp", wiredPID: 244, donglePID: 245),
    ]

    static func find(pid: Int) -> (DeviceModel, ThockProtocol.Link)? {
        for m in all {
            if m.wiredPID == pid { return (m, .wired) }
            if m.donglePID == pid { return (m, .dongle) }
        }
        return nil
    }

    static let demo = all.first { $0.wiredPID == 196 }!
}

// MARK: - Layout files (K*-keyboard-full chunks)

struct LayoutFile: Decodable { let data: Layout }

struct Layout: Decodable {
    struct Versions: Decodable { let currentFirmwareVersion: String?; let currentReceiverVersion: String? }
    struct MacroLimit: Decodable { let total: Int; let single: Int }
    struct BasicInfo: Decodable { let deviceType: Int; let profileTotalNumber: Int; let profileSize: Int; let matrixSize: Int; let macroSize: Int }
    struct Style: Decodable { let width: Num; let height: Num; let paddingLeft: Num? }
    struct LightConfig: Decodable { let mainBackLightSupport: Int; let mainBackLightSpeedSupport: Int }
    struct DefaultMatrix: Decodable {
        let defaultkeymatrix: [String]?
        let macLayerArr: [String]?
        let fnLayerArr: [String]?
        let fn2LayerArr: [String]?
        let maincustomBoligthArr: [String]?
    }

    struct LightMode: Decodable, Hashable {
        let name: String
        let lightName: String
        let command: String
        let customBol: Bool
        let speedBol: Bool
        let directionBol: Bool
        let colourfulBol: Bool
        let brightnessBol: Bool
        let presetColorBol: Bool?
        let directionIcons: [Int]?
    }

    struct Performance: Decodable {
        struct KeyLayout: Decodable { let enabled: Bool; let macMode: Bool?; let swapWASD: Bool?; let key1ToF1: Bool?; let altRToArrow: Bool?; let keyYToPrint: Bool? }
        struct KeyConflict: Decodable { let enabled: Bool; let winLock: Bool?; let sixKeyAntiGhost: Bool? }
        struct Power: Decodable { let enabled: Bool; let pollingRates: [Int]? }
        let keyLayout: KeyLayout?
        let keyConflict: KeyConflict?
        let powerPerformance: Power?
    }

    struct Key: Decodable, Hashable {
        let name: String
        let keyName: String
        let KeyCode: String
        let width: Num?
        let height: Num?
        let top: Num?
        let left: Num?

        /// Keys without a position (hidden F-row keys on compact boards) are not drawn.
        var frame: CGRect? {
            guard let width, let height, let top, let left else { return nil }
            return CGRect(x: left.value, y: top.value, width: width.value, height: height.value)
        }
    }

    let fileName: String
    let versions: Versions?
    let macroSizeLimit: MacroLimit?
    let basicInfo: BasicInfo
    let mainKeyboardStyle: Style
    let lightConfig: LightConfig
    let defaultMatrix: DefaultMatrix
    let mainBackLight: [LightMode]
    let performanceSettings: Performance?
    let menuAuth: [String]
    let keyLayoutArr: [Key]

    static func load(_ name: String) -> Layout? { Res.decode(LayoutFile.self, "layouts/\(name).json")?.data }
}

// MARK: - Key catalog (`Ca`) and macro key tables (`a9`, `dr`)

struct CatalogKey: Decodable, Hashable {
    let keyName: String
    let name: String?
    let KeyCode: String
    let tips: String?
    let icon: String?
    let isMacro: Bool?
    let macroIndex: Int?
    let width: Num?
    let height: Num?
    let top: Num?
    let left: Num?
}

struct CatalogGroup: Decodable { let title: String; let keys: [CatalogKey] }

enum Catalog {
    static let groups: [CatalogGroup] = Res.decode([CatalogGroup].self, "key-catalog.json") ?? []
    static let byCode: [String: CatalogKey] = {
        var m: [String: CatalogKey] = [:]
        for g in groups { for k in g.keys where m[k.KeyCode] == nil { m[k.KeyCode] = k } }
        return m
    }()

    static let macroKeys: [MacroKeyDef] = Res.decode([MacroKeyDef].self, "macro-keys.json") ?? []
    static let macroMouse: [MacroMouseDef] = Res.decode([MacroMouseDef].self, "macro-mouse.json") ?? []
}

// MARK: - Translations (vue-i18n messages for en, ja, ko, pt, ru, zh)

struct I18nFile: Decodable {
    let locales: [String]
    let messages: [String: JSONValue]
}

enum JSONValue: Decodable {
    case string(String)
    case object([String: JSONValue])
    case other

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .string(s) } else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) } else { self = .other }
    }

    func lookup(_ path: [Substring]) -> String? {
        guard let first = path.first else {
            if case let .string(s) = self { return s }
            return nil
        }
        guard case let .object(o) = self, let next = o[String(first)] else { return nil }
        return next.lookup(Array(path.dropFirst()))
    }
}

enum I18n {
    static let file: I18nFile? = Res.decode(I18nFile.self, "i18n.json")
    static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("ja", "日本語"), ("ko", "한국어"), ("pt", "Português"), ("ru", "Русский"), ("zh", "简体中文"),
    ]

    static func text(_ key: String, locale: String, args: [String: String] = [:]) -> String {
        let path = key.split(separator: ".")
        var s = file?.messages[locale]?.lookup(path) ?? file?.messages["en"]?.lookup(path) ?? key
        for (k, v) in args { s = s.replacingOccurrences(of: "{\(k)}", with: v) }
        return s
    }
}
