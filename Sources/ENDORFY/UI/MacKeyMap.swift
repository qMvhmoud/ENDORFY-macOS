import AppKit

/// Maps macOS virtual key codes to the web `KeyboardEvent.code` names the macro key table uses.
enum MacKeyMap {
    static let codes: [UInt16: String] = [
        0x00: "KeyA", 0x01: "KeyS", 0x02: "KeyD", 0x03: "KeyF", 0x04: "KeyH", 0x05: "KeyG", 0x06: "KeyZ", 0x07: "KeyX",
        0x08: "KeyC", 0x09: "KeyV", 0x0B: "KeyB", 0x0C: "KeyQ", 0x0D: "KeyW", 0x0E: "KeyE", 0x0F: "KeyR", 0x10: "KeyY",
        0x11: "KeyT", 0x12: "Digit1", 0x13: "Digit2", 0x14: "Digit3", 0x15: "Digit4", 0x16: "Digit6", 0x17: "Digit5",
        0x18: "Equal", 0x19: "Digit9", 0x1A: "Digit7", 0x1B: "Minus", 0x1C: "Digit8", 0x1D: "Digit0", 0x1E: "BracketRight",
        0x1F: "KeyO", 0x20: "KeyU", 0x21: "BracketLeft", 0x22: "KeyI", 0x23: "KeyP", 0x24: "Enter", 0x25: "KeyL", 0x26: "KeyJ",
        0x27: "Quote", 0x28: "KeyK", 0x29: "Semicolon", 0x2A: "Backslash", 0x2B: "Comma", 0x2C: "Slash", 0x2D: "KeyN",
        0x2E: "KeyM", 0x2F: "Period", 0x30: "Tab", 0x31: "Space", 0x32: "Backquote", 0x33: "Backspace", 0x35: "Escape",
        0x36: "MetaRight", 0x37: "MetaLeft", 0x38: "ShiftLeft", 0x39: "CapsLock", 0x3A: "AltLeft", 0x3B: "ControlLeft",
        0x3C: "ShiftRight", 0x3D: "AltRight", 0x3E: "ControlRight", 0x41: "NumpadDecimal", 0x43: "NumpadMultiply",
        0x45: "NumpadAdd", 0x47: "NumLock", 0x4B: "NumpadDivide", 0x4C: "NumpadEnter", 0x4E: "NumpadSubtract",
        0x52: "Numpad0", 0x53: "Numpad1", 0x54: "Numpad2", 0x55: "Numpad3", 0x56: "Numpad4", 0x57: "Numpad5", 0x58: "Numpad6",
        0x59: "Numpad7", 0x5B: "Numpad8", 0x5C: "Numpad9", 0x60: "F5", 0x61: "F6", 0x62: "F7", 0x63: "F3", 0x64: "F8",
        0x65: "F9", 0x67: "F11", 0x69: "PrintScreen", 0x6B: "ScrollLock", 0x6D: "F10", 0x6E: "ContextMenu", 0x6F: "F12",
        0x71: "Pause", 0x72: "Insert", 0x73: "Home", 0x74: "PageUp", 0x75: "Delete", 0x76: "F4", 0x77: "End", 0x78: "F2",
        0x79: "PageDown", 0x7A: "F1", 0x7B: "ArrowLeft", 0x7C: "ArrowRight", 0x7D: "ArrowDown", 0x7E: "ArrowUp",
    ]

    static func keyName(for keyCode: UInt16) -> String? {
        guard let code = codes[keyCode] else { return nil }
        return Catalog.macroKeys.first { $0.code == code }?.keyName
    }

    /// Device-dependent modifier bits from IOLLEvent.h, so left and right keys are told apart.
    static func isModifierDown(_ ev: NSEvent) -> Bool {
        let raw = ev.modifierFlags.rawValue
        switch ev.keyCode {
        case 0x3B: return raw & 0x0001 != 0
        case 0x38: return raw & 0x0002 != 0
        case 0x3C: return raw & 0x0004 != 0
        case 0x37: return raw & 0x0008 != 0
        case 0x36: return raw & 0x0010 != 0
        case 0x3A: return raw & 0x0020 != 0
        case 0x3D: return raw & 0x0040 != 0
        case 0x3E: return raw & 0x2000 != 0
        case 0x39: return ev.modifierFlags.contains(.capsLock)
        default: return false
        }
    }
}
