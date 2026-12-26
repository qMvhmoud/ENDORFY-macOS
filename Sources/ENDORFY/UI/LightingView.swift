import AppKit
import EndorfyCore
import SwiftUI

struct LightingView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    @State private var pickColor = Color(hex: "#ff0080")!
    @State private var pickRGB: (UInt8, UInt8, UInt8) = (0xFF, 0x00, 0x80)

    var mode: Layout.LightMode? { session.currentMode }
    var f: [UInt8] { session.funcArea }

    /// `isColorEnabled`: no mode → on, custom → off, no colour support → on, else byte 5 == FF.
    var multicolorOn: Bool {
        guard let mode else { return true }
        if mode.customBol { return false }
        if !mode.colourfulBol { return true }
        return f[FuncField.multicolor] == 0xFF
    }

    var body: some View {
        GeometryReader { geo in
            let split = PageSplit(height: geo.size.height)
            VStack(spacing: PageSplit.gap) {
                KeyboardView(layout: session.layout,
                             label: { state.keyCapLabel($0, session: session) },
                             fill: { k in keyColor(k) },
                             onTap: { k in tapKey(k) },
                             onPaint: mode?.customBol == true ? { k in paintKey(k) } : nil,
                             maxScale: 1.3)
                    .frame(height: split.top)
                HStack(alignment: .top, spacing: 0) {
                    modeColumn.frame(maxWidth: .infinity)
                    Divider()
                    effectColumn.frame(maxWidth: .infinity)
                    Divider()
                    ColorColumn(session: session, multicolorOn: multicolorOn, showSwitch: mode?.colourfulBol == true,
                                pickRGB: $pickRGB, onSwitch: setMulticolor, onColor: setColor)
                        .frame(maxWidth: .infinity)
                }
                .frame(height: split.bottom)
                .background(RoundedRectangle(cornerRadius: 10).fill(p.panel))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.border, lineWidth: 1))
            }
            .frame(maxWidth: PageSplit.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
        .onAppear { syncPickFromDevice() }
        .onChange(of: session.funcArea) { _, _ in syncPickFromDevice() }
    }

    /// Configurator `oe`: whenever the functional area changes, the picker follows bytes 6–8, except in Custom
    /// mode where the picker is the paint colour.
    func syncPickFromDevice() {
        guard f.count > FuncField.blue, mode?.customBol != true else { return }
        let c = (f[FuncField.red], f[FuncField.green], f[FuncField.blue])
        if c != pickRGB { pickRGB = c }
    }

    // MARK: Keyboard (Custom mode paints per-key colours)

    func keyColor(_ k: Layout.Key) -> Color? {
        guard mode?.customBol == true, let idx = session.matrixIndex(of: k.KeyCode), let c = session.color(index: idx) else { return nil }
        if c == (0, 0, 0) { return nil }
        return Color(r: c.0, g: c.1, b: c.2)
    }

    func tapKey(_ k: Layout.Key) {
        guard mode?.customBol == true, let idx = session.matrixIndex(of: k.KeyCode), let c = session.color(index: idx) else { return }
        let new: (UInt8, UInt8, UInt8) = (c == pickRGB) ? (0, 0, 0) : pickRGB
        writeKey(idx, new)
    }

    func paintKey(_ k: Layout.Key) {
        guard let idx = session.matrixIndex(of: k.KeyCode), let c = session.color(index: idx), c != pickRGB else { return }
        writeKey(idx, pickRGB)
    }

    func writeKey(_ idx: Int, _ c: (UInt8, UInt8, UInt8)) {
        var colors = session.keyColors
        guard idx * 3 + 2 < colors.count else { return }
        colors[idx * 3] = c.0; colors[idx * 3 + 1] = c.1; colors[idx * 3 + 2] = c.2
        session.keyColors = colors
        debounceColors()
    }

    @State private var colorTask: Task<Void, Never>?
    func debounceColors() {
        colorTask?.cancel()
        colorTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            do { try await session.writeKeyColors(session.keyColors) } catch { state.show(.error, error.localizedDescription) }
        }
    }

    // MARK: Columns

    var modeColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(state.t("lighting.effectMode")).font(.system(size: 13.3, weight: .semibold)).frame(height: 50)
            let cols = Array(repeating: GridItem(.flexible(minimum: 96, maximum: 150), spacing: 10), count: 3)
            LazyVGrid(columns: cols, alignment: .leading, spacing: 10) {
                ForEach(session.layout.mainBackLight, id: \.command) { m in
                    Chip(title: state.t(m.lightName), selected: mode?.command == m.command) { setMode(m) }
                }
            }
            .frame(maxWidth: 3 * 150 + 20, alignment: .leading)
            .padding(.leading, 17)
            Spacer()
        }
        .padding(.horizontal, 13)
    }

    var effectColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(state.t("lighting.effectSetting")).font(.system(size: 13.3, weight: .semibold)).frame(height: 50)
            VStack(alignment: .leading, spacing: 22) {
                if mode?.brightnessBol ?? true {
                    StepSlider(title: state.t("lighting.brightness"), level: Int(f[FuncField.brightness]), max: session.brightnessMax) { lvl in
                        write([(FuncField.brightness, UInt8(lvl))])
                    }
                }
                if mode?.speedBol == true {
                    let level = session.speedMax - Int(f[FuncField.speed])
                    StepSlider(title: state.t("lighting.speed"), level: max(0, level), max: session.speedMax) { lvl in
                        write([(FuncField.speed, UInt8(session.speedMax - lvl))])
                    }
                }
                if mode?.directionBol == true {
                    HStack(spacing: 20) {
                        Text(state.t("lighting.direction")).font(.system(size: 11.7))
                        HStack(spacing: 16) {
                            dirChip(state.t("lighting.mode1"), value: 0x00)
                            dirChip(state.t("lighting.mode2"), value: 0xFF)
                        }
                    }
                }
                if mode?.presetColorBol == true {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(state.t("lighting.colorPreset")).font(.system(size: 11.7))
                        HStack(spacing: 8) {
                            ForEach(0..<4) { i in
                                Chip(title: state.t("lighting.preset\(i + 1)"), selected: Int(f[FuncField.preset]) == i, width: 70, height: 30) {
                                    write([(FuncField.preset, UInt8(i))])
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: 460, alignment: .leading)
            .padding(.horizontal, 17)
            Spacer()
        }
        .padding(.horizontal, 13)
    }

    func dirChip(_ title: String, value: UInt8) -> some View {
        Button { write([(FuncField.direction, value)]) } label: {
            let sel = f[FuncField.direction] == value
            Text(title).font(.system(size: 11.7))
                .frame(width: 75, height: 33)
                .foregroundStyle(sel ? p.onAccent : p.text)
                .background(RoundedRectangle(cornerRadius: 4.2).fill(sel ? p.accent : p.control))
                .overlay(RoundedRectangle(cornerRadius: 4.2).stroke(p.text, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: Writes

    func write(_ changes: [(Int, UInt8)]) {
        state.run { try await session.setFunc(changes) }
    }

    func setMode(_ m: Layout.LightMode) {
        if session.isDemo, m.customBol, session.keyColors.allSatisfy({ $0 == 0 }) {
            session.keyColors = Hex.bytes(session.layout.defaultMatrix.maincustomBoligthArr ?? [])
        }
        write([(FuncField.lightMode, Hex.byte(m.command))])
    }

    func setMulticolor(_ on: Bool) { write([(FuncField.multicolor, on ? 0xFF : 0x00)]) }

    @State private var rgbTask: Task<Void, Never>?
    func setColor(_ c: (UInt8, UInt8, UInt8)) {
        pickRGB = c
        guard let mode, !mode.customBol, mode.colourfulBol, !multicolorOn else { return }
        rgbTask?.cancel()
        rgbTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
            do { try await session.setFunc([(FuncField.red, c.0), (FuncField.green, c.1), (FuncField.blue, c.2)]) } catch { state.show(.error, error.localizedDescription) }
        }
    }
}

/// 0–100 % slider that snaps to the device's levels (brightness 0–4, speed 0–4).
struct StepSlider: View {
    @Environment(\.palette) var p
    let title: String
    let level: Int
    let max: Int
    let onChange: (Int) -> Void
    @State private var drag: Double?

    var body: some View {
        let value = drag ?? Double(level)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 13.3))
                Spacer()
                Text("\(Int((value / Double(max) * 100).rounded()))%").font(.system(size: 13.3, weight: .medium))
            }
            GeometryReader { geo in
                let knob: CGFloat = 16
                let x = CGFloat(value / Double(max)) * (geo.size.width - knob)
                ZStack(alignment: .leading) {
                    Capsule().fill(p.softBorder).frame(height: 4)
                    Capsule().fill(p.accent).frame(width: x + knob / 2, height: 4)
                    Circle().fill(p.panel).overlay(Circle().stroke(p.accent, lineWidth: 1.5)).frame(width: knob, height: knob).offset(x: x)
                }
                .frame(height: knob)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let t = Swift.min(1, Swift.max(0, (g.location.x - knob / 2) / (geo.size.width - knob)))
                        drag = (Double(t) * Double(max)).rounded()
                    }
                    .onEnded { _ in
                        if let d = drag, Int(d) != level { onChange(Int(d)) }
                        drag = nil
                    })
            }
            .frame(height: 16)
        }
    }
}

struct ColorColumn: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    let multicolorOn: Bool
    let showSwitch: Bool
    @Binding var pickRGB: (UInt8, UInt8, UInt8)
    let onSwitch: (Bool) -> Void
    let onColor: ((UInt8, UInt8, UInt8)) -> Void

    @AppStorage("lighting-preset-colors") private var presetsRaw = ""
    @State private var editing = false
    @State private var editIndex = -1
    @State private var tab = 1
    @State private var hexText = ""

    static let defaultPresets = ["#ff6b6b", "#4d96ff", "#ffb74d", "#5c87ff", "#fff176", "#9c66e4", "#aed581", "#f06292", "#69db7c", "#ffcdd2", "#80cbc4", "#757575"]
    var presets: [String] {
        let list = presetsRaw.split(separator: ",").map(String.init)
        return list.count == 12 ? list : Self.defaultPresets
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(state.t("lighting.colorAdjustment")).font(.system(size: 13.3, weight: .semibold))
                if showSwitch {
                    // On = pick one colour (multicolour off). The web app's switch is the multicolour flag
                    // itself, which reads as reversed next to the "Color Management" title.
                    Toggle("", isOn: Binding(get: { !multicolorOn }, set: { onSwitch(!$0) }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.mini).tint(p.accent)
                        .help(state.t("lighting.enableColor"))
                        .padding(.leading, 10)
                }
                Spacer()
            }
            .frame(height: 50)
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 40) {
                    VStack(spacing: 18) {
                        ColorWheel(rgb: $pickRGB, onChange: onColor).frame(width: 170, height: 170)
                        ValueSlider(rgb: $pickRGB, onChange: onColor).frame(width: 170, height: 26)
                    }
                    VStack(spacing: 12) {
                        Grid(horizontalSpacing: 21, verticalSpacing: 12) {
                            ForEach(0..<(presets.count + 1) / 2, id: \.self) { row in
                                GridRow {
                                    ForEach([row * 2, row * 2 + 1].filter { $0 < presets.count }, id: \.self) { i in
                                        swatch(i, presets[i])
                                    }
                                }
                            }
                        }
                        .fixedSize()
                        Button(editing ? state.t("lighting.finish") : state.t("lighting.custom")) {
                            editing.toggle()
                            if !editing { editIndex = -1 }
                        }
                        .buttonStyle(PillButtonStyle(filled: editing, compact: true))
                        .fixedSize()
                    }
                    // Wide enough for either button label, so the swatches stay put when it changes.
                    .frame(width: 100)
                }
                Divider()
                inputs
            }
            .frame(maxWidth: 460, alignment: .leading)
            .padding(.horizontal, 20)
            .disabled(multicolorOn)
            .opacity(multicolorOn ? 0.45 : 1)
            Spacer()
        }
        .padding(.horizontal, 13)
        .onChange(of: pickRGB.0) { _, _ in afterPick() }
        .onChange(of: pickRGB.1) { _, _ in afterPick() }
        .onChange(of: pickRGB.2) { _, _ in afterPick() }
        .onAppear { hexText = hex(pickRGB) }
    }

    func afterPick() {
        hexText = hex(pickRGB)
    }

    /// In edit mode a swatch opens its own picker (the original's `.inline-color-picker`); only Confirm
    /// stores the colour, and the keyboard is not changed.
    func swatch(_ i: Int, _ hex: String) -> some View {
        Button {
            if editing { editIndex = i } else if let c = rgb(hex) { onColor(c) }
        } label: {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: hex) ?? .gray).frame(width: 18, height: 18)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(editIndex == i ? p.accent : .clear, lineWidth: 2).padding(-3))
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(get: { editing && editIndex == i }, set: { if !$0, editIndex == i { editIndex = -1 } }),
                 arrowEdge: .leading) {
            SwatchEditor(initial: rgb(hex) ?? (0, 0, 0)) { picked in
                if let picked {
                    var list = presets
                    list[i] = "#" + self.hex(picked).lowercased()
                    presetsRaw = list.joined(separator: ",")
                }
                editIndex = -1
            }
            .environmentObject(state)
        }
    }

    var inputs: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                tabButton("HEX", 0)
                tabButton("RGB", 1)
            }
            .overlay(RoundedRectangle(cornerRadius: 6.7).stroke(p.softBorder, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 6.7))
            if tab == 0 {
                TextField("", text: $hexText).textFieldStyle(.roundedBorder).frame(width: 110)
                    .onSubmit { if let c = rgb(hexText) { onColor(c) } }
            } else {
                channel("R", pickRGB.0) { onColor(($0, pickRGB.1, pickRGB.2)) }
                channel("G", pickRGB.1) { onColor((pickRGB.0, $0, pickRGB.2)) }
                channel("B", pickRGB.2) { onColor((pickRGB.0, pickRGB.1, $0)) }
            }
            Spacer()
        }
    }

    func tabButton(_ t: String, _ i: Int) -> some View {
        Button { tab = i } label: {
            Text(t).font(.system(size: 11.7)).frame(width: 50, height: 30)
                .foregroundStyle(tab == i ? p.onAccent : p.text)
                .background(tab == i ? p.accent : p.panel)
        }
        .buttonStyle(.plain)
    }

    func channel(_ name: String, _ v: UInt8, set: @escaping (UInt8) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.system(size: 11.7)).foregroundStyle(p.secondaryText).fixedSize()
            TextField("", value: Binding(get: { Int(v) }, set: { set(UInt8(Swift.max(0, Swift.min(255, $0)))) }), format: .number)
                .textFieldStyle(.roundedBorder).frame(width: 46).multilineTextAlignment(.center)
        }
    }

    func hex(_ c: (UInt8, UInt8, UInt8)) -> String { String(format: "%02X%02X%02X", c.0, c.1, c.2) }
    func rgb(_ s: String) -> (UInt8, UInt8, UInt8)? {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return (UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }
}

/// `.inline-color-picker`: eyedropper, wheel, brightness, HEX/RGB fields, Cancel and Confirm.
struct SwatchEditor: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @State private var rgb: (UInt8, UInt8, UInt8)
    @State private var tab = 0
    @State private var hexText = ""
    let done: ((UInt8, UInt8, UInt8)?) -> Void

    init(initial: (UInt8, UInt8, UInt8), done: @escaping ((UInt8, UInt8, UInt8)?) -> Void) {
        _rgb = State(initialValue: initial)
        _hexText = State(initialValue: String(format: "%02X%02X%02X", initial.0, initial.1, initial.2))
        self.done = done
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button {
                    NSColorSampler().show { color in
                        guard let c = color?.usingColorSpace(.sRGB) else { return }
                        set((UInt8((c.redComponent * 255).rounded()), UInt8((c.greenComponent * 255).rounded()), UInt8((c.blueComponent * 255).rounded())))
                    }
                } label: { Image(systemName: "eyedropper").font(.system(size: 12)) }
                    .buttonStyle(.plain)
                Spacer()
                RoundedRectangle(cornerRadius: 3).fill(Color(red: Double(rgb.0) / 255, green: Double(rgb.1) / 255, blue: Double(rgb.2) / 255))
                    .frame(width: 22, height: 14)
            }
            ColorWheel(rgb: $rgb) { set($0) }.frame(width: 150, height: 150).frame(maxWidth: .infinity)
            ValueSlider(rgb: $rgb) { set($0) }.frame(height: 22)
            HStack(spacing: 6) {
                Picker("", selection: $tab) { Text("HEX").tag(0); Text("RGB").tag(1) }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 92)
                if tab == 0 {
                    TextField("", text: $hexText).textFieldStyle(.roundedBorder).font(.system(size: 11))
                        .onSubmit { if let c = Self.parse(hexText) { set(c) } }
                } else {
                    channel(rgb.0) { set(($0, rgb.1, rgb.2)) }
                    channel(rgb.1) { set((rgb.0, $0, rgb.2)) }
                    channel(rgb.2) { set((rgb.0, rgb.1, $0)) }
                }
            }
            Divider()
            HStack(spacing: 6) {
                Spacer()
                Button(state.t("lighting.cancel")) { done(nil) }.controlSize(.small)
                Button(state.t("lighting.confirm")) {
                    if tab == 0, let c = Self.parse(hexText) { rgb = c }
                    done(rgb)
                }
                .controlSize(.small).buttonStyle(.borderedProminent).tint(p.accent)
            }
        }
        .font(.system(size: 12))
        .padding(8)
        .frame(width: 230)
    }

    func set(_ c: (UInt8, UInt8, UInt8)) {
        rgb = c
        hexText = String(format: "%02X%02X%02X", c.0, c.1, c.2)
    }

    func channel(_ v: UInt8, set: @escaping (UInt8) -> Void) -> some View {
        TextField("", value: Binding(get: { Int(v) }, set: { set(UInt8(Swift.max(0, Swift.min(255, $0)))) }), format: .number)
            .textFieldStyle(.roundedBorder).font(.system(size: 11)).multilineTextAlignment(.center)
    }

    static func parse(_ s: String) -> (UInt8, UInt8, UInt8)? {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return (UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF))
    }
}

/// Hue/saturation wheel; brightness comes from `ValueSlider`.
struct ColorWheel: View {
    @Binding var rgb: (UInt8, UInt8, UInt8)
    let onChange: ((UInt8, UInt8, UInt8)) -> Void

    var body: some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            let hsv = HSV(rgb)
            let angle = hsv.h * 2 * .pi
            let marker = CGPoint(x: r + cos(angle) * hsv.s * r, y: r - sin(angle) * hsv.s * r)
            ZStack {
                Circle().fill(AngularGradient(colors: stride(from: 0.0, through: 1.0, by: 1.0 / 12).map { Color(hue: 1 - $0, saturation: 1, brightness: 1) }, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: r))
                Circle().fill(Color.black.opacity(1 - hsv.v))
                Circle().stroke(Color.white, lineWidth: 2).background(Circle().fill(Color(r: rgb.0, g: rgb.1, b: rgb.2)))
                    .frame(width: 14, height: 14).shadow(radius: 1.5).position(marker)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let dx = v.location.x - r, dy = r - v.location.y
                var h = atan2(dy, dx) / (2 * .pi)
                if h < 0 { h += 1 }
                let s = min(1, hypot(dx, dy) / r)
                onChange(HSV(h: h, s: s, v: max(hsv.v, 0.05)).rgb)
            })
        }
    }
}

struct ValueSlider: View {
    @Binding var rgb: (UInt8, UInt8, UInt8)
    let onChange: ((UInt8, UInt8, UInt8)) -> Void

    var body: some View {
        GeometryReader { geo in
            let hsv = HSV(rgb)
            let full = HSV(h: hsv.h, s: hsv.s, v: 1).rgb
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: [Color(white: 0.55), Color(r: full.0, g: full.1, b: full.2)], startPoint: .leading, endPoint: .trailing))
                Circle().stroke(Color.white, lineWidth: 2).background(Circle().fill(Color(r: rgb.0, g: rgb.1, b: rgb.2)))
                    .frame(width: geo.size.height - 6, height: geo.size.height - 6)
                    .offset(x: 3 + hsv.v * (geo.size.width - geo.size.height))
                    .shadow(radius: 1.5)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let t = min(1, max(0, (v.location.x - geo.size.height / 2) / (geo.size.width - geo.size.height)))
                onChange(HSV(h: hsv.h, s: hsv.s, v: t).rgb)
            })
        }
    }
}

struct HSV {
    var h: Double, s: Double, v: Double
    init(h: Double, s: Double, v: Double) { self.h = h; self.s = s; self.v = v }
    init(_ c: (UInt8, UInt8, UInt8)) {
        let r = Double(c.0) / 255, g = Double(c.1) / 255, b = Double(c.2) / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        v = mx
        s = mx == 0 ? 0 : d / mx
        if d == 0 { h = 0 } else if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) / 6 } else if mx == g { h = ((b - r) / d + 2) / 6 } else { h = ((r - g) / d + 4) / 6 }
        if h < 0 { h += 1 }
    }

    var rgb: (UInt8, UInt8, UInt8) {
        let i = Int(h * 6) % 6, f = h * 6 - floor(h * 6)
        let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        let (r, g, b): (Double, Double, Double) = [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)][i]
        return (UInt8((r * 255).rounded()), UInt8((g * 255).rounded()), UInt8((b * 255).rounded()))
    }
}
