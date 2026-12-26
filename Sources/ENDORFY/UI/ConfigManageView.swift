import AppKit
import EndorfyCore
import SwiftUI
import UniformTypeIdentifiers

struct ConfigManageView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession

    @State private var revision = 0
    @State private var batch = false
    @State private var selection: Set<Int> = []
    @State private var nameSheet: NameSheet?
    @State private var confirmDelete: [Int]?

    struct NameSheet: Identifiable {
        enum Purpose { case create, rename(Int), importing(ExportedConfig) }
        let id = UUID()
        let purpose: Purpose
        var name: String
        let title: String
    }

    var custom: [DeviceProfile] { _ = revision; return session.profiles.customProfiles }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                header
                Text(boldPrefix: state.t("configManage.onboardConfig"), rest: state.t("configManage.onboardConfigDesc"))
                    .padding(.top, 6)
                onboardRow.padding(.top, 14)
                Text(boldPrefix: state.t("configManage.customConfig"), rest: state.t("configManage.customConfigDesc"))
                    .padding(.top, 22)
                if custom.isEmpty {
                    Text(state.t("cloudConfigPanel.emptyPrompt"))
                        .font(.system(size: 11)).frame(maxWidth: .infinity, minHeight: 46)
                        .background(RoundedRectangle(cornerRadius: 4).fill(p.panelMuted.opacity(0.5)))
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.border, lineWidth: 1))
                        .padding(.top, 14)
                } else {
                    ScrollView {
                        VStack(spacing: 8) { ForEach(custom) { configRow($0) } }.padding(.vertical, 2)
                    }
                    .padding(.top, 14)
                }
                Spacer()
            }
            .padding(14)
            .frame(width: 660)
            .background(RoundedRectangle(cornerRadius: 6).fill(p.panel))
            RoundedRectangle(cornerRadius: 6).fill(p.panelMuted.opacity(0.4))
        }
        .padding(12)
        .sheet(item: $nameSheet) { sheet in
            NamePrompt(title: sheet.title, initial: sheet.name) { name in
                nameSheet = nil
                if let name { commitName(sheet.purpose, name) }
            }
        }
        .alert(state.t("configManage.deleteConfig"), isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button(state.t("configManage.cancel"), role: .cancel) {}
            Button(state.t("configManage.confirm"), role: .destructive) { if let ids = confirmDelete { delete(ids) } }
        } message: { Text(state.t("configManage.deleteConfirm")) }
    }

    var header: some View {
        HStack(spacing: 10) {
            Text(state.t("configManage.localConfig")).font(.system(size: 13.3, weight: .semibold))
            Spacer()
            if batch {
                Button(state.t("configManage.selectAll")) { selection = Set(custom.map(\.fileID)) }.buttonStyle(PillButtonStyle(compact: true))
                Button(state.t("configManage.batchDelete")) {
                    let ids = Array(selection.filter { $0 != session.currentProfileID })
                    if selection.contains(session.currentProfileID) { state.show(.warning, state.t("configManage.usingNotDelete")) }
                    if !ids.isEmpty { confirmDelete = ids }
                }.buttonStyle(PillButtonStyle(compact: true))
                Button(state.t("configManage.finish")) { batch = false; selection = [] }.buttonStyle(PillButtonStyle(filled: true, compact: true))
            } else {
                Button(state.t("configManage.batchOperate")) { batch = true }.buttonStyle(PillButtonStyle(compact: true))
                Button(state.t("configManage.importConfig")) { importFile() }.buttonStyle(PillButtonStyle(compact: true))
                Button(state.t("configManage.newConfig")) {
                    guard custom.count < ProfileStore.maxCustomConfigs else { state.show(.warning, state.t("configManage.maxConfigWarning")); return }
                    nameSheet = NameSheet(purpose: .create, name: "", title: state.t("configManage.createConfig"))
                }.buttonStyle(PillButtonStyle(filled: true, compact: true))
            }
        }
    }

    var onboardRow: some View {
        let active = session.currentProfileID == 0
        return HStack(spacing: 10) {
            Menu {
                Button(state.t("configManage.copy")) { copy(0) }
                Button(state.t("configManage.export")) { export(0) }
            } label: { Image(systemName: "gearshape.fill").font(.system(size: 12)) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 4).fill(p.panelMuted))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.border, lineWidth: 1))
            Button { apply(0) } label: {
                HStack(spacing: 8) {
                    Text(state.t("configManage.onboardConfigN", ["num": "1"])).font(.system(size: 12.5))
                    if active { badge }
                    Spacer()
                    Button { copy(0) } label: { Image(systemName: "doc.on.doc").font(.system(size: 13)) }.buttonStyle(.plain).help(state.t("configManage.copy"))
                }
                .foregroundStyle(active ? p.onAccent : p.text)
                .padding(.horizontal, 12).frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 4).fill(active ? p.accent : p.panelMuted))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    var badge: some View {
        Text(state.t("configManage.applying")).font(.system(size: 10.5))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.25)))
    }

    func configRow(_ c: DeviceProfile) -> some View {
        let active = session.currentProfileID == c.fileID
        return HStack(spacing: 10) {
            if batch {
                Toggle("", isOn: Binding(get: { selection.contains(c.fileID) }, set: { on in if on { selection.insert(c.fileID) } else { selection.remove(c.fileID) } }))
                    .toggleStyle(.checkbox).labelsHidden()
            }
            Button { if !batch { apply(c.fileID) } } label: {
                HStack(spacing: 8) {
                    Text(c.name).font(.system(size: 12.5)).lineLimit(1)
                    if active { badge }
                    Spacer()
                    if !batch {
                        rowIcon("doc.on.doc", state.t("configManage.copy")) { copy(c.fileID) }
                        rowIcon("pencil", state.t("configManage.rename")) {
                            nameSheet = NameSheet(purpose: .rename(c.fileID), name: c.name, title: state.t("configManage.rename"))
                        }
                        rowIcon("square.and.arrow.up", state.t("configManage.export")) { export(c.fileID) }
                        rowIcon("trash", state.t("configManage.delete")) {
                            if active { state.show(.warning, state.t("configManage.usingNotDelete")) } else { confirmDelete = [c.fileID] }
                        }
                    }
                }
                .foregroundStyle(active ? p.onAccent : p.text)
                .padding(.horizontal, 12).frame(height: 42)
                .background(RoundedRectangle(cornerRadius: 4).fill(active ? p.accent : p.panelMuted))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    func rowIcon(_ name: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 12)).frame(width: 22, height: 22) }
            .buttonStyle(.plain).help(help)
    }

    // MARK: Actions

    func refresh() { revision += 1 }

    func nameTaken(_ name: String, except: Int? = nil) -> Bool {
        session.profiles.profiles.contains { $0.name == name && $0.fileID != except }
    }

    func commitName(_ purpose: NameSheet.Purpose, _ raw: String) {
        let name = String(raw.trimmingCharacters(in: .whitespaces).prefix(20))
        guard !name.isEmpty else { state.show(.warning, state.t("configManage.nameEmptyWarning")); return }
        switch purpose {
        case .create:
            guard !nameTaken(name) else { state.show(.warning, state.t("configManage.nameExistWarning")); return }
            session.profiles.upsert(session.snapshot(fileID: session.profiles.newFileID(), name: name))
            state.show(.success, state.t("configManage.createSuccess"))
        case let .rename(id):
            guard !nameTaken(name, except: id) else { state.show(.warning, state.t("configManage.nameExistWarning")); return }
            session.profiles.rename(id, to: name)
            state.show(.success, state.t("configManage.renameSuccess"))
        case let .importing(cfg):
            guard custom.count < ProfileStore.maxCustomConfigs else { state.show(.warning, state.t("configManage.maxConfigWarning")); return }
            guard !nameTaken(name) else { state.show(.warning, state.t("configManage.nameExistWarning")); return }
            let profile = DeviceProfile(fileID: session.profiles.newFileID(), name: name,
                                        funcInformationInfo: cfg.funcInformationInfo, keyColorInformation: cfg.keyColorInformation,
                                        basicDeviceInfo: cfg.basicDeviceInfo, macMatrixInformation: cfg.macMatrixInformation,
                                        fn1MatrixInformation: cfg.fn1MatrixInformation, fn2MatrixInformation: cfg.fn2MatrixInformation,
                                        macroInfo: cfg.macroInfo)
            session.profiles.upsert(profile)
            state.show(.success, state.t("configManage.importSuccess"))
        }
        refresh()
    }

    func copy(_ id: Int) {
        guard custom.count < ProfileStore.maxCustomConfigs else { state.show(.warning, state.t("configManage.maxConfigWarning")); return }
        if id == session.currentProfileID { session.saveLocal() }
        guard var p = session.profiles.profile(id) else { return }
        let base = id == 0 ? state.t("configManage.onboardConfigN", ["num": "1"]) : p.name
        var name = String((base + state.t("configManage.copySuffix")).prefix(20))
        var n = 2
        while nameTaken(name) { name = String((base + state.t("configManage.copySuffix") + "\(n)").prefix(20)); n += 1 }
        p.fileID = session.profiles.newFileID()
        p.name = name
        p.createConfigFile = false
        session.profiles.upsert(p)
        refresh()
        state.show(.success, state.t("configManage.copySuccess"))
    }

    func delete(_ ids: [Int]) {
        if ids.contains(0) { state.show(.warning, state.t("configManage.defaultNotDelete")) }
        session.profiles.delete(ids.filter { $0 != 0 && $0 != session.currentProfileID })
        selection.subtract(ids)
        refresh()
        state.show(.success, state.t("configManage.deleteSuccess"))
    }

    func apply(_ id: Int) {
        state.applyConfig(id, on: session, success: state.t("configManage.switchSuccess"),
                          failure: state.t("configManage.switchFail")) { refresh() }
    }

    func export(_ id: Int) {
        if state.blockedInDemo("configManage.demoModeError") { return }
        if id == session.currentProfileID { session.saveLocal() }
        guard let p = session.profiles.profile(id) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (id == 0 ? "config" : p.name) + "." + ConfigFileCodec.fileExtension
        panel.allowedContentTypes = [UTType(filenameExtension: ConfigFileCodec.fileExtension) ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try ConfigFileCodec.export(ExportedConfig(id: session.model.configID, deviceType: session.layout.basicInfo.deviceType, profile: p))
            try data.write(to: url, options: .atomic)
            state.show(.success, state.t("configManage.exportSuccess"))
        } catch {
            state.show(.error, error.localizedDescription)
        }
    }

    func importFile() {
        if state.blockedInDemo("configManage.demoModeError") { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.message = state.t("configManage.importFormatTip")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.pathExtension.uppercased() == ConfigFileCodec.fileExtension else { state.show(.error, state.t("configManage.importFormatTip")); return }
        guard let data = try? Data(contentsOf: url), let cfg = try? ConfigFileCodec.import(data) else {
            state.show(.error, state.t("configManage.importFailFormat")); return
        }
        guard cfg.id == session.model.configID, cfg.deviceType == session.layout.basicInfo.deviceType else {
            state.show(.error, state.t("configManage.deviceMismatch")); return
        }
        let name = String(url.deletingPathExtension().lastPathComponent.prefix(20))
        nameSheet = NameSheet(purpose: .importing(cfg), name: name, title: state.t("configManage.importConfig"))
    }
}

struct NamePrompt: View {
    @EnvironmentObject var state: AppState
    let title: String
    let initial: String
    let done: (String?) -> Void
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.system(size: 14, weight: .semibold))
            TextField(state.t("configManage.unnamed"), text: $name).textFieldStyle(.roundedBorder)
                .onChange(of: name) { _, v in if v.count > 20 { name = String(v.prefix(20)) } }
                .onSubmit { done(name) }
            HStack {
                Spacer()
                Button(state.t("configManage.cancel")) { done(nil) }.buttonStyle(PillButtonStyle())
                Button(state.t("configManage.confirm")) { done(name) }.buttonStyle(PillButtonStyle(filled: true))
            }
        }
        .padding(22)
        .frame(width: 380)
        .onAppear { name = initial }
    }
}

extension Text {
    init(boldPrefix: String, rest: String) {
        self = Text(boldPrefix).font(.system(size: 11, weight: .semibold)) + Text("  " + rest).font(.system(size: 10.5))
    }
}
