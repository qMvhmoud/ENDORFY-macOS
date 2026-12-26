import AppKit
import SwiftUI

/// Colours measured from the web configurator (light and dark CSS themes).
struct Palette {
    let isDark: Bool
    let accent: Color          // --theme-color: selection background
    let onAccent: Color        // --selection-text-active
    let text: Color
    let secondaryText: Color
    let background: Color
    let sidebar: Color
    let panel: Color
    let panelMuted: Color
    let border: Color
    let softBorder: Color
    let keyFill: Color
    let control: Color
    let danger = Color(red: 1, green: 77 / 255, blue: 79 / 255)

    static func make(dark: Bool, baseHex: String) -> Palette {
        let custom = Color(hex: baseHex)
        let accent = custom ?? (dark ? .white : .black)
        let onAccent: Color = (custom.map { $0.isLight } ?? dark) ? .black : .white
        if dark {
            return Palette(isDark: true, accent: accent, onAccent: onAccent,
                           text: Color(white: 0.96), secondaryText: Color(white: 0.62),
                           background: Color(red: 0.07, green: 0.07, blue: 0.08), sidebar: Color(red: 0.12, green: 0.12, blue: 0.13),
                           panel: Color(red: 0.10, green: 0.10, blue: 0.11), panelMuted: Color(red: 0.14, green: 0.14, blue: 0.15),
                           border: Color(white: 0.24), softBorder: Color(white: 0.18), keyFill: Color(red: 0.13, green: 0.13, blue: 0.14),
                           control: Color(white: 0.2))
        }
        return Palette(isDark: false, accent: accent, onAccent: onAccent,
                       text: Color(red: 17 / 255, green: 24 / 255, blue: 39 / 255), secondaryText: Color(red: 0.42, green: 0.45, blue: 0.5),
                       background: .white, sidebar: Color(red: 243 / 255, green: 244 / 255, blue: 246 / 255),
                       panel: .white, panelMuted: Color(red: 243 / 255, green: 244 / 255, blue: 246 / 255),
                       border: Color(red: 209 / 255, green: 213 / 255, blue: 219 / 255), softBorder: Color(red: 229 / 255, green: 231 / 255, blue: 235 / 255),
                       keyFill: .white, control: Color(red: 249 / 255, green: 250 / 255, blue: 251 / 255))
    }
}

private struct PaletteKey: EnvironmentKey { static let defaultValue = Palette.make(dark: false, baseHex: "") }
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    init(r: UInt8, g: UInt8, b: UInt8) { self.init(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }

    var isLight: Bool {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return true }
        return (0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) > 0.6
    }
}

// MARK: - Components shared by every page

struct PillButtonStyle: ButtonStyle {
    @Environment(\.palette) var p
    var filled = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 12.5))
            .padding(.horizontal, compact ? 10 : 14)
            .padding(.vertical, compact ? 5 : 7)
            .foregroundStyle(filled ? p.onAccent : p.text)
            .background(RoundedRectangle(cornerRadius: 6).fill(filled ? p.accent : p.control))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(filled ? p.accent : p.border, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

/// The selectable chips used for light modes, directions and polling rates.
struct Chip: View {
    @Environment(\.palette) var p
    let title: String
    let selected: Bool
    var width: CGFloat? = nil
    var height: CGFloat = 25
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: width == nil ? .infinity : width, minHeight: height)
                .padding(.horizontal, 6)
                .foregroundStyle(selected ? p.onAccent : p.text)
                .background(RoundedRectangle(cornerRadius: 3.5).fill(selected ? p.accent : p.panel))
                .overlay(RoundedRectangle(cornerRadius: 3.5).stroke(selected ? p.accent : p.softBorder, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct Card<Content: View>: View {
    @Environment(\.palette) var p
    var muted = false
    @ViewBuilder var content: Content
    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: 10).fill(muted ? p.panelMuted : p.panel))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.border, lineWidth: muted ? 0 : 1))
    }
}

struct SettingSwitch: View {
    @Environment(\.palette) var p
    let title: String
    let detail: String
    let isOn: Bool
    let action: (Bool) -> Void
    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13)).foregroundStyle(p.text)
                Text(detail).font(.system(size: 10.5)).foregroundStyle(p.secondaryText).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 20)
            Toggle("", isOn: Binding(get: { isOn }, set: { action($0) }))
                .toggleStyle(.switch)
                .tint(p.accent)
                .labelsHidden()
                .controlSize(.small)
        }
    }
}

struct ToastView: View {
    let toast: Toast
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.kind == .success ? "checkmark.circle.fill" : toast.kind == .warning ? "exclamationmark.triangle.fill" : "xmark.circle.fill")
                .foregroundStyle(toast.kind == .success ? Color.green : toast.kind == .warning ? Color.orange : Color.red)
            Text(toast.text).font(.system(size: 12.5)).foregroundStyle(Color.black.opacity(0.85))
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white).shadow(color: .black.opacity(0.15), radius: 10, y: 3))
    }
}

struct ResImage: View {
    let path: String
    var body: some View {
        if let img = Res.image(path) {
            Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
        } else {
            Color.clear
        }
    }
}
