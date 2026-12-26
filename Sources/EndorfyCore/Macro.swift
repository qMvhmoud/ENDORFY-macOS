import Foundation

/// One editor row of a macro, as the configurator stores it in `keyData`.
public struct MacroKeyEvent: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    /// Key name from the macro key table (`a9`, e.g. "A", "L-Shift") or mouse table ("Mouse-L").
    public var key: String
    /// "down" or "up".
    public var type: String
    /// Milliseconds to wait after this event.
    public var delay: Int

    public init(id: Int, key: String, type: String, delay: Int) {
        self.id = id
        self.key = key
        self.type = type
        self.delay = delay
    }

    public var isDown: Bool { type == "down" }
}

/// A macro slot (`macroInfo[i]`). Field names match the web configurator so exported files interoperate.
public struct Macro: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    /// 3 = loop while held, 2 = loop until another key is pressed, 0 = execute once.
    public var mode: Int?
    public var fixedTimeBol: Bool?
    public var inputMouseBol: Bool?
    public var keyData: [MacroKeyEvent]?
    public var macroData: [String]?
    public var keyCode: String?

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
        self.keyData = []
    }

    public var events: [MacroKeyEvent] { keyData ?? [] }
    public var isEmpty: Bool { (macroData ?? []).isEmpty && events.isEmpty }

    public static func defaults(count: Int = 16) -> [Macro] {
        (0..<count).map { Macro(id: $0, name: "M\($0 + 1)") }
    }

    public enum Mode: Int, CaseIterable, Sendable {
        case loopWhileHeld = 3
        case loopUntilKey = 2
        case once = 0
    }
}

public struct MacroKeyDef: Codable, Sendable {
    public var code: String
    public var key: String?
    public var hidCode: String
    public var keyName: String
}

public struct MacroMouseDef: Codable, Sendable {
    public var button: Int
    public var hidCode: String
    public var keyName: String
    public var icon: String?
}

public enum MacroCodec {
    static let modifierCodes: Set<String> = [
        "MetaLeft", "MetaRight", "ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight", "AltLeft", "AltRight",
    ]

    /// Converts editor rows into 4-byte events (`_r`): delayLo, delayHi, flags, code.
    /// flags = (press ? 0x80 : 0) | type, type 9 = modifier, 10 = key, 1 = mouse.
    public static func encode(_ events: [MacroKeyEvent], keys: [MacroKeyDef], mouse: [MacroMouseDef]) -> [String] {
        var out: [String] = []
        for e in events {
            let type: UInt8
            let code: String
            if let k = keys.first(where: { $0.keyName == e.key }) {
                type = modifierCodes.contains(k.code) ? 9 : 10
                code = k.hidCode
            } else if let m = mouse.first(where: { $0.keyName == e.key }) {
                type = 1
                code = m.hidCode
            } else {
                type = 10
                code = "00"
            }
            let delay = max(0, min(0xFFFF, e.delay))
            let flags = (e.isDown ? 0x80 : 0) | type
            out += [String(format: "%02X", delay & 0xFF), String(format: "%02X", (delay >> 8) & 0xFF), String(format: "%02X", flags), code.uppercased()]
        }
        return out
    }

    /// Builds the blob written with command 0x15 (`s9`).
    public static func blob(_ macros: [Macro]) -> [UInt8] {
        let count = macros.count
        func le(_ v: Int) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
        var out: [UInt8] = [0xAA, 0x55] + le(count * 26) + le(count) + [UInt8](repeating: 0, count: 10)
        var offset = 16 + count * 2
        var table: [UInt8] = []
        for m in macros {
            table += le(offset)
            offset += 4 + (m.macroData ?? []).count
        }
        out += table
        for m in macros {
            let data = Hex.bytes(m.macroData ?? [])
            out += le(data.count / 4) + [0, 0] + data
        }
        return out
    }

    /// Macro key code bound in the matrix (`E9`): "70 <index> <mode>".
    public static func keyCode(index: Int, mode: Int) -> String {
        String(format: "70 %02X %02X", index, mode)
    }

    /// Expands typed text into key presses (`i9`): uppercase and shifted symbols wrap the key in Shift.
    public static func expandText(_ text: String, keys: [MacroKeyDef], delay: Int, startID: Int) -> [MacroKeyEvent] {
        let shifted: [Character: Character] = [
            "~": "`", "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7", "*": "8", "(": "9",
            ")": "0", "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\", ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/",
        ]
        var id = startID
        var out: [MacroKeyEvent] = []
        let shiftName = keys.first(where: { $0.code == "ShiftLeft" })?.keyName ?? "L-Shift"
        for ch in text {
            var base = ch
            var shift = false
            if let s = shifted[ch] { base = s; shift = true } else if ch.isUppercase { base = Character(ch.lowercased()); shift = true }
            guard let def = keys.first(where: { $0.key == String(base) }) else { continue }
            func add(_ name: String, _ type: String, _ d: Int) { out.append(MacroKeyEvent(id: id, key: name, type: type, delay: d)); id += 1 }
            if shift { add(shiftName, "down", 10) }
            add(def.keyName, "down", delay)
            add(def.keyName, "up", 10)
            if shift { add(shiftName, "up", 10) }
        }
        return out
    }
}
