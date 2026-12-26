import AppKit
import EndorfyCore
import SwiftUI

struct MacroView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    @State private var editing: Int?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(state.t("macro.macroList")).font(.system(size: 13.3, weight: .semibold)).padding(.horizontal, 16).frame(height: 48)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(session.macros.indices, id: \.self) { i in
                            let sel = editing == i
                            Button { editing = i } label: {
                                HStack {
                                    Text(session.macros[i].name).font(.system(size: 11.7))
                                    Spacer()
                                    if !session.macros[i].isEmpty { Circle().fill(sel ? p.onAccent : p.secondaryText).frame(width: 5, height: 5) }
                                }
                                .foregroundStyle(sel ? p.onAccent : p.text)
                                .padding(.horizontal, 14).frame(height: 35)
                                .background(RoundedRectangle(cornerRadius: 5).fill(sel ? p.accent : Color.clear))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            .frame(width: 400)
            .background(RoundedRectangle(cornerRadius: 6).fill(p.panel))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(p.softBorder, lineWidth: 1))

            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(p.panel)
                RoundedRectangle(cornerRadius: 6).stroke(p.softBorder, lineWidth: 1)
                if let i = editing {
                    MacroEditor(session: session, index: i) { editing = nil }.id(i)
                } else {
                    GridBackdrop()
                    VStack(spacing: 14) {
                        Image(systemName: "arrow.down").font(.system(size: 18)).foregroundStyle(p.secondaryText)
                        Text(state.t("macro.selectMacroPrompt")).font(.system(size: 11.7))
                    }
                }
            }
        }
    }
}

struct GridBackdrop: View {
    @Environment(\.palette) var p
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 20
            var path = Path()
            stride(from: 0, through: size.width, by: step).forEach { x in path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)) }
            stride(from: 0, through: size.height, by: step).forEach { y in path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)) }
            ctx.stroke(path, with: .color(p.softBorder.opacity(0.6)), lineWidth: 0.5)
        }
        .mask(RadialGradient(colors: [.black, .clear], center: .center, startRadius: 40, endRadius: 360))
        .padding(40)
    }
}

struct MacroEditor: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    let index: Int
    let close: () -> Void

    @State private var events: [MacroKeyEvent] = []
    @State private var name = ""
    @State private var mode = 0
    @State private var fixedTime = false
    @State private var mouseInput = false
    @State private var recording = false
    @State private var selectedRow: Int?
    @State private var showKeyPicker = false
    @State private var showText = false
    @State private var textInput = ""
    @State private var confirmClose = false
    @State private var dirty = false

    @State private var monitor: Any?
    @State private var lastEventTime: Date?
    @State private var nextID = 0

    var singleLimit: Int { session.layout.macroSizeLimit?.single ?? 40 }
    var totalLimit: Int { session.layout.macroSizeLimit?.total ?? 900 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            options.padding(.horizontal, 14).padding(.bottom, 10)
            HStack(spacing: 8) {
                Button { showKeyPicker = true } label: { Label(state.t("macro.insertKeyboard"), systemImage: "keyboard").font(.system(size: 11.7)) }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .popover(isPresented: $showKeyPicker, arrowEdge: .bottom) { keyPicker }
                if mouseInput {
                    Menu {
                        ForEach(Array(Catalog.macroMouse.enumerated()), id: \.offset) { i, m in
                            Button(state.t("changeKey.macroModel.insertion\(6 + i)")) { insertPair(m.keyName) }
                        }
                    } label: { Label(state.t("macro.insertMouse"), systemImage: "computermouse").font(.system(size: 11.7)) }
                        .menuStyle(.borderlessButton).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(p.border, lineWidth: 1))
                }
                Button { showText = true } label: { Label(state.t("changeKey.macroModel.insertion4"), systemImage: "textformat").font(.system(size: 11.7)) }
                    .buttonStyle(PillButtonStyle(compact: true))
                    .popover(isPresented: $showText, arrowEdge: .bottom) { textPopover }
                Spacer()
                Text("\(events.count)/\(singleLimit)").font(.system(size: 11)).foregroundStyle(p.secondaryText)
            }
            .padding(.horizontal, 14)
            eventList
        }
        .onAppear(perform: loadMacro)
        .onDisappear(perform: stopRecording)
        // The original asks whenever the editor holds steps; Confirm closes without saving.
        .alert(state.t("macro.confirmClose"), isPresented: $confirmClose) {
            Button(state.t("macro.cancel"), role: .cancel) {}
            Button(state.t("macro.confirm")) { stopRecording(); close() }
        }
    }

    var header: some View {
        HStack(spacing: 8) {
            Button {
                if recording { state.show(.warning, state.t("macro.stopRecordBeforeExit")); return }
                if !events.isEmpty { confirmClose = true } else { close() }
            } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain)
            TextField("", text: $name)
                .textFieldStyle(.plain).font(.system(size: 12, weight: .semibold)).frame(width: 180)
                .onChange(of: name) { _, v in if v.count > 20 { name = String(v.prefix(20)) }; dirty = true }
            Spacer()
            Button(recording ? state.t("macro.stopRecord") : state.t("macro.startRecord")) { recording ? stopRecording() : startRecording() }
                .buttonStyle(PillButtonStyle(compact: true))
            Button(state.t("macro.reset")) { events = []; selectedRow = nil; dirty = true }
                .buttonStyle(PillButtonStyle(filled: true, compact: true))
            Button(state.t("macro.save")) { save(thenClose: false) }
                .buttonStyle(PillButtonStyle(filled: true, compact: true))
        }
        .padding(.horizontal, 14).frame(height: 46)
    }

    var options: some View {
        HStack(spacing: 18) {
            Picker(state.t("changeKey.macroModel.macroType"), selection: $mode) {
                Text(state.t("changeKey.macroModel.macroMode1")).tag(3)
                Text(state.t("changeKey.macroModel.macroMode2")).tag(2)
                Text(state.t("changeKey.macroModel.macroMode3")).tag(0)
            }
            .pickerStyle(.menu).font(.system(size: 11.5)).frame(width: 330)
            .onChange(of: mode) { _, _ in dirty = true }
            Toggle(state.t("changeKey.macroModel.standardDelay"), isOn: $fixedTime).toggleStyle(.checkbox).font(.system(size: 11.5))
                .onChange(of: fixedTime) { _, on in
                    if on { for i in events.indices { events[i].delay = 50 } }
                    dirty = true
                }
            Toggle(state.t("changeKey.macroModel.mouseInput"), isOn: $mouseInput).toggleStyle(.checkbox).font(.system(size: 11.5))
                .onChange(of: mouseInput) { _, _ in dirty = true }
            Spacer()
        }
    }

    var eventList: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(Array(events.enumerated()), id: \.element.id) { i, e in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(p.secondaryText).frame(width: 24, alignment: .trailing)
                        Image(systemName: e.isDown ? "arrow.down" : "arrow.up").font(.system(size: 10, weight: .bold))
                            .foregroundStyle(e.isDown ? Color.green : Color.orange)
                        Text(e.key).font(.system(size: 12, weight: .medium)).frame(width: 110, alignment: .leading)
                        Text(state.t(e.isDown ? "macro.actionDown" : "macro.actionUp")).font(.system(size: 11.5)).foregroundStyle(p.secondaryText).frame(width: 70, alignment: .leading)
                        HStack(spacing: 4) {
                            Image(systemName: "clock").font(.system(size: 10)).foregroundStyle(p.secondaryText)
                            TextField("", value: Binding(get: { events[i].delay }, set: { events[i].delay = max(0, min(65535, $0)); dirty = true }), format: .number)
                                .textFieldStyle(.roundedBorder).frame(width: 70).disabled(fixedTime)
                            Text("ms").font(.system(size: 11)).foregroundStyle(p.secondaryText)
                        }
                        Spacer()
                        Button { events.remove(at: i); dirty = true; selectedRow = nil } label: { Image(systemName: "trash").font(.system(size: 11)) }
                            .buttonStyle(.plain).foregroundStyle(p.secondaryText)
                    }
                    .padding(.horizontal, 10).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 5).fill(selectedRow == i ? p.panelMuted : Color.clear))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(selectedRow == i ? p.border : .clear, lineWidth: 1))
                    .contentShape(Rectangle())
                    .onTapGesture { selectedRow = selectedRow == i ? nil : i }
                    .contextMenu {
                        Button(state.t("changeKey.macroModel.insertion1")) { selectedRow = max(0, i - 1); showKeyPicker = true }
                        Button(state.t("changeKey.macroModel.insertion2")) { selectedRow = i; showKeyPicker = true }
                        Divider()
                        Button(state.t("configManage.delete")) { events.remove(at: i); dirty = true }
                    }
                }
                if recording {
                    HStack(spacing: 6) {
                        Circle().fill(Color.red).frame(width: 7, height: 7)
                        Text(state.t("macro.stopRecord")).font(.system(size: 11)).foregroundStyle(p.secondaryText)
                    }
                    .padding(.top, 8)
                }
            }
            .padding(14)
        }
    }

    var keyPicker: some View {
        KeyPickerPopover { name in
            insertPair(name)
            showKeyPicker = false
        }
    }

    var textPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(state.t("changeKey.macroModel.textPopupBox1")).font(.system(size: 12.5, weight: .semibold))
            TextField(state.t("changeKey.macroModel.textPopupBox2"), text: $textInput).textFieldStyle(.roundedBorder).frame(width: 260)
            Text(state.t("changeKey.macroModel.textPopupBox3")).font(.system(size: 10.5)).foregroundStyle(p.secondaryText)
            HStack {
                Spacer()
                Button(state.t("changeKey.macroModel.textPopupBoxBtn1")) { showText = false }.buttonStyle(PillButtonStyle(compact: true))
                Button(state.t("changeKey.macroModel.textPopupBoxBtn2")) {
                    guard textInput.allSatisfy({ $0.isASCII }) else { state.show(.error, state.t("changeKey.macroModel.message7")); return }
                    let new = MacroCodec.expandText(textInput, keys: Catalog.macroKeys, delay: fixedTime ? 50 : 10, startID: nextID)
                    nextID += new.count
                    insert(new)
                    textInput = ""
                    showText = false
                }.buttonStyle(PillButtonStyle(filled: true, compact: true))
            }
        }
        .padding(16)
    }

    // MARK: Editing

    func loadMacro() {
        let m = session.macros[index]
        events = m.events
        name = m.name
        mode = m.mode ?? 0
        fixedTime = m.fixedTimeBol ?? false
        mouseInput = m.inputMouseBol ?? false
        nextID = (events.map(\.id).max() ?? -1) + 1
        DispatchQueue.main.async { dirty = false }
    }

    func insertPair(_ keyName: String) {
        let d = fixedTime ? 50 : 10
        insert([MacroKeyEvent(id: nextID, key: keyName, type: "down", delay: d), MacroKeyEvent(id: nextID + 1, key: keyName, type: "up", delay: d)])
        nextID += 2
    }

    func insert(_ new: [MacroKeyEvent]) {
        guard events.count + new.count <= singleLimit else { state.show(.warning, state.t("macro.tipMaxLength")); return }
        if let r = selectedRow, r < events.count { events.insert(contentsOf: new, at: r + 1); selectedRow = r + new.count } else { events += new }
        dirty = true
    }

    func save(thenClose: Bool) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { state.show(.error, state.t("changeKey.macroModel.message3")); return }
        if session.macros.enumerated().contains(where: { $0.offset != index && $0.element.name == trimmed }) {
            state.show(.error, state.t("changeKey.macroModel.message8")); return
        }
        guard events.count <= singleLimit else { state.show(.error, state.t("changeKey.macroModel.message9")); return }
        var list = session.macros
        var m = list[index]
        m.name = trimmed
        m.mode = mode
        m.fixedTimeBol = fixedTime
        m.inputMouseBol = mouseInput
        m.keyData = events
        m.macroData = MacroCodec.encode(events, keys: Catalog.macroKeys, mouse: Catalog.macroMouse)
        m.keyCode = ""
        list[index] = m
        let totalBytes = list.reduce(0) { $0 + ($1.macroData ?? []).count }
        guard totalBytes <= totalLimit else { state.show(.error, state.t("changeKey.macroModel.message10")); return }
        state.run({
            try await session.writeMacros(list)
            dirty = false
            if thenClose { close() }
        }, success: state.t("macro.saveSuccess"))
    }

    // MARK: Recording (local key and mouse events of this window)

    func startRecording() {
        recording = true
        lastEventTime = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp]) { ev in
            handle(ev)
        }
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    func handle(_ ev: NSEvent) -> NSEvent? {
        var keyName: String?
        var down = true
        switch ev.type {
        case .keyDown:
            if ev.isARepeat { return nil }
            keyName = MacKeyMap.keyName(for: ev.keyCode)
        case .keyUp:
            keyName = MacKeyMap.keyName(for: ev.keyCode)
            down = false
        case .flagsChanged:
            keyName = MacKeyMap.keyName(for: ev.keyCode)
            down = MacKeyMap.isModifierDown(ev)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard mouseInput else { return ev }
            down = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(ev.type)
            let button = ev.type == .leftMouseDown || ev.type == .leftMouseUp ? 0 : ev.type == .rightMouseDown || ev.type == .rightMouseUp ? 2 : ev.buttonNumber
            keyName = Catalog.macroMouse.first { $0.button == button }?.keyName
        default: break
        }
        guard let keyName else { return ev.type == .keyDown || ev.type == .keyUp ? nil : ev }
        guard events.count < singleLimit else { state.show(.warning, state.t("macro.tipMaxLength")); stopRecording(); return nil }
        let now = Date()
        if !events.isEmpty {
            events[events.count - 1].delay = fixedTime ? 50 : min(65535, Int(now.timeIntervalSince(lastEventTime ?? now) * 1000))
        }
        lastEventTime = now
        events.append(MacroKeyEvent(id: nextID, key: keyName, type: down ? "down" : "up", delay: 0))
        nextID += 1
        dirty = true
        return ev.type == .keyDown || ev.type == .keyUp ? nil : ev
    }
}

struct KeyPickerPopover: View {
    @Environment(\.palette) var p
    let pick: (String) -> Void
    @State private var search = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Search", text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 4), count: 8), spacing: 4) {
                    ForEach(Catalog.macroKeys.filter { search.isEmpty || $0.keyName.lowercased().contains(search.lowercased()) }, id: \.code) { k in
                        Button { pick(k.keyName) } label: {
                            Text(k.keyName).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.6)
                                .frame(width: 62, height: 30)
                                .background(RoundedRectangle(cornerRadius: 3).fill(p.panel))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(p.softBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 300)
        }
        .padding(12)
        .frame(width: 560)
    }
}
