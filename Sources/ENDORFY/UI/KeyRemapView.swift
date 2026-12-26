import EndorfyCore
import SwiftUI

struct KeyRemapView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    @State private var selectedKey: Layout.Key?
    @State private var tab = "key"
    @State private var search = ""
    @State private var confirmReset = false
    /// Local key monitor while a key is selected: the next key released on the keyboard is bound to it.
    @State private var keyMonitor: Any?

    /// The configurator offers only the Windows base layer on these models.
    let layer = 0

    var body: some View {
        GeometryReader { geo in
            let split = PageSplit(height: geo.size.height)
            let width = min(geo.size.width, PageSplit.maxContentWidth)
            let keyboard = KeyboardView(layout: session.layout,
                                        label: { k in state.keyCapLabel(k, session: session, layer: layer) },
                                        selected: { k in k == selectedKey },
                                        marked: { k in mark(for: k) },
                                        onTap: { k in select(k) },
                                        maxScale: 1.3,
                                        bindTip: selectedKey == nil ? nil : bindTipText)
            let side: CGFloat = 107, gap: CGFloat = 36
            let kbSize = keyboard.fit(in: CGSize(width: width - 2 * (side + gap), height: split.top)).size
            VStack(spacing: PageSplit.gap) {
                // The keyboard stays centred on the page; the layer controls sit beside it.
                HStack(alignment: .top, spacing: gap) {
                    Color.clear.frame(width: side, height: 1)
                    keyboard.frame(width: kbSize.width, height: split.top)
                    sideControls.frame(width: side).padding(.top, max(20, (split.top - 90) / 2.6))
                }
                .frame(maxWidth: .infinity)
                picker
                    .frame(height: split.bottom)
                    .background(RoundedRectangle(cornerRadius: 10).fill(p.panel))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.border, lineWidth: 1))
            }
            .frame(width: width)
            .frame(maxWidth: .infinity)
        }
        .onAppear(perform: startKeyCapture)
        .onDisappear(perform: stopKeyCapture)
        .alert(state.t("changeKey.resetModel.hint"), isPresented: $confirmReset) {
            Button(state.t("changeKey.resetModel.btn1"), role: .cancel) {}
            Button(state.t("changeKey.resetModel.btn2")) { restoreDefaults() }
        } message: { Text(state.t("changeKey.resetModel.tips")) }
    }

    var sideControls: some View {
        VStack(spacing: 14) {
            Text(state.t("changeKey.DefaultLayer"))
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(p.onAccent)
                .frame(width: 107, height: 39)
                .background(RoundedRectangle(cornerRadius: 3).fill(p.accent))
            Button { confirmReset = true } label: {
                Text(state.t("changeKey.btn")).font(.system(size: 13)).multilineTextAlignment(.center)
                    .frame(width: 107, height: 37)
                    .background(RoundedRectangle(cornerRadius: 3).fill(p.control))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(p.softBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Keyboard

    func mark(for k: Layout.Key) -> Color? {
        if k.KeyCode == "A0 01 00", selectedKey == k { return Color(red: 0.85, green: 0.45, blue: 0.47) }
        guard let idx = session.matrixIndex(of: k.KeyCode), let code = session.code(layer: layer, index: idx) else { return nil }
        return code != k.KeyCode ? p.accent.opacity(0.18) : nil
    }

    func select(_ k: Layout.Key) {
        if k.KeyCode == "A0 01 00" {
            selectedKey = k
            state.show(.warning, state.t("changeKey.notRemappable"))
            return
        }
        selectedKey = (selectedKey == k) ? nil : k
    }

    // MARK: Picker

    var picker: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 0) {
                    tabButton(state.t("changeKey.keyboardKey"), "key")
                    tabButton(state.t("changeKey.extendKey"), "extend")
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                    TextField(state.t("changeKey.placeholder"), text: $search).textFieldStyle(.plain).font(.system(size: 12))
                }
                .padding(.horizontal, 10).frame(width: 166, height: 30)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.softBorder, lineWidth: 1))
            }
            ScrollView {
                if !search.isEmpty {
                    searchResults
                } else if tab == "key" {
                    keyboardKeys
                } else {
                    extraKeys
                }
            }
        }
        .padding(10)
    }

    func tabButton(_ title: String, _ value: String) -> some View {
        Button { tab = value } label: {
            Text(title).font(.system(size: 12.5)).padding(.horizontal, 9).frame(height: 24)
                .foregroundStyle(tab == value ? p.onAccent : p.text)
                .background(RoundedRectangle(cornerRadius: 2).fill(tab == value ? p.accent : p.panelMuted))
        }
        .buttonStyle(.plain)
    }

    var keyboardKeys: some View {
        let keys = Catalog.groups.first?.keys ?? []
        let maxX = keys.compactMap { k -> Double? in guard let l = k.left, let w = k.width else { return nil }; return l.value + w.value }.max() ?? 950
        let maxY = keys.compactMap { k -> Double? in guard let t = k.top, let h = k.height else { return nil }; return t.value + h.value }.max() ?? 240
        return ZStack(alignment: .topLeading) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                if let l = k.left, let t = k.top, let w = k.width, let h = k.height {
                    pickKey(k, width: w.value, height: h.value).offset(x: l.value, y: t.value)
                }
            }
        }
        .frame(width: maxX, height: maxY, alignment: .topLeading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var extraKeys: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(Catalog.groups.dropFirst().enumerated()), id: \.offset) { _, g in
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.t(g.title)).font(.system(size: 12, weight: .semibold))
                    FlowKeys(keys: g.keys) { k in pickKey(k, width: k.isMacro == true ? 70 : 88, height: 40) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var searchResults: some View {
        let q = search.lowercased()
        let all = Catalog.groups.flatMap(\.keys).filter {
            state.label($0.keyName).lowercased().contains(q) || ($0.name ?? "").lowercased().contains(q) || state.label($0.tips ?? "").lowercased().contains(q)
        }
        return Group {
            if all.isEmpty { Text(state.t("changeKey.noMatch")).font(.system(size: 12)).foregroundStyle(p.secondaryText) }
            FlowKeys(keys: all) { k in pickKey(k, width: 88, height: 40) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func pickKey(_ k: CatalogKey, width: Double, height: Double) -> some View {
        let title = k.isMacro == true ? (k.macroIndex.map { session.macros[$0].name } ?? k.keyName) : state.label(k.keyName)
        return Button { assign(k) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 3).fill(p.panel)
                RoundedRectangle(cornerRadius: 3).stroke(p.softBorder, lineWidth: 1)
                if let icon = k.icon, k.isMacro != true, let img = Res.image(icon) {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit).frame(width: 20, height: 20)
                        .colorInvert(p.isDark)
                } else {
                    Text(title.replacingOccurrences(of: "——", with: "\n")).font(.system(size: 11.5)).multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.6).padding(.horizontal, 2)
                }
            }
            .frame(width: width - 4, height: height - 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(k.tips.map { state.t($0) } ?? title)
    }

    // MARK: Writes

    /// The original's bubble text comes from a CSS default that is never translated ("按任意键绑定").
    var bindTipText: String { state.language == "zh" ? "按任意键绑定" : "Press any key to bind" }

    // MARK: Binding by key press (the original's keyup listener)

    func startKeyCapture() {
        stopKeyCapture()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .flagsChanged]) { ev in
            guard selectedKey != nil else { return ev }
            // Typing in the search field is not a binding.
            if ev.window?.firstResponder is NSText { return ev }
            if ev.type == .flagsChanged {
                guard MacKeyMap.codes[ev.keyCode] != nil, !MacKeyMap.isModifierDown(ev) else { return ev }
            }
            bindPressed(keyCode: ev.keyCode)
            return nil
        }
    }

    func stopKeyCapture() {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        keyMonitor = nil
    }

    /// Finds the board key whose default code is the pressed key's HID code and binds that code to the
    /// selected key. Modifiers are matched as `20 <bit> 00`, other keys as `20 00 <usage>`.
    func bindPressed(keyCode: UInt16) {
        guard let webCode = MacKeyMap.codes[keyCode],
              let def = Catalog.macroKeys.first(where: { $0.code == webCode }) else { return }
        let modifiers: Set<String> = ["ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight", "AltLeft", "AltRight", "MetaLeft", "MetaRight"]
        let hid = def.hidCode.uppercased()
        let match = session.layout.keyLayoutArr.first { k in
            let parts = k.KeyCode.split(separator: " ").map(String.init)
            guard parts.count == 3, parts[0] == "20" else { return false }
            return modifiers.contains(webCode) ? (parts[2] == "00" && parts[1] == hid) : (parts[1] == "00" && parts[2] == hid)
        }
        guard let match else {
            state.show(.warning, state.t("changeKey.keyNotSupported"))
            selectedKey = nil
            return
        }
        writeCode(match.KeyCode)
    }

    func assign(_ k: CatalogKey) {
        guard selectedKey != nil else { return }
        var code = k.KeyCode
        if k.isMacro == true, let mi = k.macroIndex {
            let macro = session.macros[mi]
            if macro.isEmpty {
                state.show(.warning, state.t("changeKey.emptyMacroTip"))
                state.page = .macro
                return
            }
            code = MacroCodec.keyCode(index: mi, mode: macro.mode ?? 0)
        } else if layer >= 2, k.KeyCode == "A0 01 00" || k.KeyCode == "A0 D1 00" {
            state.show(.error, state.t("changeKey.message"))
            return
        }
        writeCode(code, isMacro: k.isMacro == true)
    }

    /// Writes `code` into the selected key's slot of the current layer.
    func writeCode(_ code: String, isMacro: Bool = false) {
        guard let sel = selectedKey, let idx = session.matrixIndex(of: sel.KeyCode) else { return }
        let bytes = Hex.bytes(code.split(separator: " ").map(String.init))
        guard bytes.count == 3 else { return }
        var m = session.layers[layer]
        guard idx * 3 + 2 < m.count else { return }
        m[idx * 3] = bytes[0]; m[idx * 3 + 1] = bytes[1]; m[idx * 3 + 2] = bytes[2]
        state.run({
            try await session.writeLayer(layer, m)
            if isMacro { try await session.writeMacros(session.macros) }
        }, success: isMacro ? state.t("changeKey.macroBindSuccess") : nil)
        selectedKey = nil
    }

    func restoreDefaults() {
        if state.blockedInDemo("changeKey.demoModeErrorMessage2") { return }
        let d = session.layout.defaultMatrix
        let source: [UInt8]
        switch layer {
        case 1: source = Hex.bytes(d.macLayerArr ?? []).isEmpty ? session.defaultMatrix : Hex.bytes(d.macLayerArr ?? [])
        case 2: source = Hex.bytes(d.fnLayerArr ?? []).isEmpty ? session.defaultMatrix : Hex.bytes(d.fnLayerArr ?? [])
        case 3: source = Hex.bytes(d.fn2LayerArr ?? []).isEmpty ? session.defaultMatrix : Hex.bytes(d.fn2LayerArr ?? [])
        default: source = session.defaultMatrix
        }
        state.run({ try await session.writeLayer(layer, source) }, success: state.t("changeKey.resetSuccess"))
    }
}

/// Wrapping row of picker keys.
struct FlowKeys<Item: View>: View {
    let keys: [CatalogKey]
    let item: (CatalogKey) -> Item
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88, maximum: 92), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, k in item(k) }
        }
    }
}
