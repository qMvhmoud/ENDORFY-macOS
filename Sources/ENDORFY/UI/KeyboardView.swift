import SwiftUI

/// Draws a model's `keyLayoutArr` the way the configurator's interaction view does, scaled to fit.
///
/// Keys are laid out once at the layout's natural size and the whole grid is scaled as one group, so a
/// window resize changes a single transform. The grid is equatable: redraws caused by unrelated settings
/// (brightness, speed, colour) skip it when no key's label, colour or selection changed.
struct KeyboardView: View {
    @Environment(\.palette) var p
    let layout: Layout
    var label: (Layout.Key) -> String = { $0.name }
    var fill: (Layout.Key) -> Color? = { _ in nil }
    var selected: (Layout.Key) -> Bool = { _ in false }
    var marked: (Layout.Key) -> Color? = { _ in nil }
    var onTap: ((Layout.Key) -> Void)?
    /// Called for every key the pointer passes over while dragging (paint mode).
    var onPaint: ((Layout.Key) -> Void)?
    /// Largest scale relative to the layout's natural size; pages with room to spare allow growth.
    var maxScale: CGFloat = 1.0
    /// Bubble shown above the selected key (the original's `.bind-tip`).
    var bindTip: String?

    private let pad: CGFloat = 18

    struct Geometry {
        let keys: [(Layout.Key, CGRect)]
        let size: CGSize
    }

    @MainActor private static var geometryCache: [String: Geometry] = [:]

    /// Positioned keys and natural size, computed once per layout.
    var geometry: Geometry {
        if let g = Self.geometryCache[layout.fileName] { return g }
        let keys = layout.keyLayoutArr.compactMap { k in k.frame.map { (k, $0) } }
        let r = keys.reduce(CGRect.null) { $0.union($1.1) }
        let size = r.isNull ? CGSize(width: layout.mainKeyboardStyle.width.value, height: layout.mainKeyboardStyle.height.value)
            : CGSize(width: r.maxX + 5, height: r.maxY + 5)
        let g = Geometry(keys: keys, size: size)
        Self.geometryCache[layout.fileName] = g
        return g
    }

    var keys: [(Layout.Key, CGRect)] { geometry.keys }
    var contentSize: CGSize { geometry.size }

    /// Scale and outer size of the keyboard card when drawn inside `avail`.
    func fit(in avail: CGSize) -> (scale: CGFloat, size: CGSize) {
        let size = contentSize
        let scale = max(0.1, min((avail.width - pad * 2) / size.width, (avail.height - pad * 2) / size.height, maxScale))
        return (scale, CGSize(width: size.width * scale + pad * 2, height: size.height * scale + pad * 2))
    }

    var body: some View {
        let g = geometry
        let items = g.keys.enumerated().map { i, item in
            KeyItem(index: i, key: item.0, rect: item.1, label: label(item.0), fill: fill(item.0),
                    selected: selected(item.0), mark: marked(item.0))
        }
        GeometryReader { geo in
            let fitted = fit(in: geo.size)
            let scale = fitted.scale
            let w = fitted.size.width
            let h = fitted.size.height
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 16)
                    .fill(p.isDark ? Color(white: 0.11) : Color(red: 0.98, green: 0.98, blue: 0.99))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(p.softBorder, lineWidth: 1))
                    .frame(width: w, height: h)
                KeyGrid(items: items, palette: p)
                    .equatable()
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                    .scaleEffect(scale, anchor: .topLeading)
                    .offset(x: pad, y: pad)
                if let bindTip, let sel = items.first(where: { $0.selected }) {
                    BindTip(text: bindTip)
                        .fixedSize()
                        .alignmentGuide(.leading) { $0[HorizontalAlignment.center] - (pad + sel.rect.midX * scale) }
                        .alignmentGuide(.top) { $0[.bottom] - (pad + sel.rect.minY * scale - 6) }
                        .allowsHitTesting(false)
                }
            }
            .frame(width: w, height: h, alignment: .topLeading)
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { v in if let k = hit(v.location, scale: scale) { onTap?(k) } }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { v in
                        guard onPaint != nil else { return }
                        if let k = hit(v.startLocation, scale: scale) { onPaint?(k) }
                        if let k = hit(v.location, scale: scale) { onPaint?(k) }
                    }
            )
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        // Scripted UI checks tap keys by name: synthesised clicks do not reach SwiftUI gestures.
        .onReceive(SnapshotDriver.tapKey) { name in
            if let k = keys.first(where: { $0.0.keyName == name })?.0 { onTap?(k) }
        }
    }

    private func hit(_ pt: CGPoint, scale: CGFloat) -> Layout.Key? {
        let x = (pt.x - pad) / scale, y = (pt.y - pad) / scale
        return keys.first { $0.1.contains(CGPoint(x: x, y: y)) }?.0
    }
}

/// `.bind-tip`: rounded bubble with a downward arrow, pointing at the selected key.
struct BindTip: View {
    @Environment(\.palette) var p
    let text: String

    var body: some View {
        VStack(spacing: -1) {
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(p.secondaryText)
                .padding(.vertical, 10).padding(.horizontal, 22)
                .background(RoundedRectangle(cornerRadius: 15).fill(p.isDark ? Color(white: 0.17) : .white))
                .overlay(RoundedRectangle(cornerRadius: 15).stroke(p.border, lineWidth: 1))
            Triangle()
                .fill(p.isDark ? Color(white: 0.17) : .white)
                .overlay(Triangle().stroke(p.border, lineWidth: 1).mask(Rectangle().padding(.top, 1)))
                .frame(width: 14, height: 7)
        }
        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
    }

    struct Triangle: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.minX, y: r.minY))
                p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
                p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            }
        }
    }
}

/// What one key shows; equal items draw identically.
struct KeyItem: Equatable {
    let index: Int
    let key: Layout.Key
    let rect: CGRect
    let label: String
    let fill: Color?
    let selected: Bool
    let mark: Color?

    static func == (a: KeyItem, b: KeyItem) -> Bool {
        a.index == b.index && a.rect == b.rect && a.label == b.label && a.fill == b.fill
            && a.selected == b.selected && a.mark == b.mark && a.key.KeyCode == b.key.KeyCode
    }
}

/// All keys at the layout's natural size (scale 1).
struct KeyGrid: View, Equatable {
    let items: [KeyItem]
    let palette: Palette

    static func == (a: KeyGrid, b: KeyGrid) -> Bool {
        a.items == b.items && a.palette.keyFill == b.palette.keyFill && a.palette.border == b.palette.border
            && a.palette.accent == b.palette.accent && a.palette.text == b.palette.text
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(items, id: \.index) { item in
                KeyCap(key: item.key, rect: item.rect, label: item.label, fill: item.fill, selected: item.selected, mark: item.mark)
                    .offset(x: item.rect.minX, y: item.rect.minY)
            }
        }
    }
}

struct KeyCap: View {
    @Environment(\.palette) var p
    let key: Layout.Key
    let rect: CGRect
    let label: String
    let fill: Color?
    let selected: Bool
    let mark: Color?

    /// Key sizes in the layouts are drawn at 0.83 of their CSS size in the original; text and corners keep
    /// that ratio.
    private static let unit: CGFloat = 1 / 0.83

    var isKnob: Bool { key.keyName == "Mute" && rect.width == rect.height && key.KeyCode == "30 E2 00" }
    var isSmallRound: Bool { (key.keyName == "-" || key.keyName == "+") && key.KeyCode.hasPrefix("30 ") && rect.width < 40 }

    var body: some View {
        let w = rect.width - 2, h = rect.height - 2
        let shape = RoundedRectangle(cornerRadius: (isKnob || isSmallRound) ? min(w, h) / 2 : 5 * Self.unit)
        ZStack {
            shape.fill(mark ?? fill ?? p.keyFill)
            shape.stroke(selected ? p.accent : p.border, lineWidth: selected ? 1.6 : 1)
            content(w: w)
        }
        .frame(width: w, height: h)
        .modifier(KnobShadow(on: isKnob))
    }

    @ViewBuilder func content(w: CGFloat) -> some View {
        if isKnob {
            Image(systemName: "speaker.wave.2").font(.system(size: 11 * Self.unit))
        } else if isSmallRound {
            Image(systemName: key.keyName == "+" ? "speaker.plus" : "speaker.minus").font(.system(size: 9 * Self.unit))
        } else {
            Text(label.replacingOccurrences(of: "——", with: "\n"))
                .font(.system(size: 9.2 * Self.unit, weight: .semibold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.5)
                .foregroundStyle(textColor)
                .padding(.horizontal, 2)
                .frame(width: w)
        }
    }

    var textColor: Color {
        guard let f = mark ?? fill else { return p.text }
        return f.isLight ? Color(red: 17 / 255, green: 24 / 255, blue: 39 / 255) : .white
    }
}

/// Only the volume knob has a shadow; other keys skip the effect entirely.
private struct KnobShadow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.shadow(color: .black.opacity(0.12), radius: 3, y: 1) } else { content }
    }
}

/// Height split for pages with a keyboard on top and a control panel below (Backlight, Keys Remap). The
/// panel keeps its design height, and the keyboard takes what is left within its useful range, so tall windows
/// enlarge the keyboard first and give the panel any surplus.
struct PageSplit {
    static let gap: CGFloat = 10
    static let panelHeight: CGFloat = 470
    static let keyboardRange: ClosedRange<CGFloat> = 300...470
    static let maxContentWidth: CGFloat = 1800

    let top: CGFloat
    let bottom: CGFloat

    init(height: CGFloat) {
        let available = max(0, height - Self.gap)
        top = min(Self.keyboardRange.upperBound, max(Self.keyboardRange.lowerBound, available - Self.panelHeight))
        bottom = max(0, available - top)
    }
}
