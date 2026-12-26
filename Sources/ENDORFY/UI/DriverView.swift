import EndorfyCore
import SwiftUI

struct DriverView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p

    var body: some View {
        if let s = state.session {
            DriverContent(session: s)
        } else {
            Color.clear.onAppear { state.route = .home }
        }
    }
}

struct DriverContent: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    @State private var collapsed = false

    var pages: [Page] { Page.allCases.filter { session.layout.menuAuth.contains($0.rawValue) } }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Sidebar(session: session, pages: pages, collapsed: $collapsed)
                .frame(width: collapsed ? 64 : 222)
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(p.panel.opacity(state.wallpaperID.isEmpty ? 1 : 0.8))
                RoundedRectangle(cornerRadius: 8).stroke(p.border, lineWidth: 1)
                page.padding(8)
            }
        }
        .padding(.leading, 17).padding(.trailing, 0).padding(.bottom, 0)
    }

    @ViewBuilder var page: some View {
        switch state.page {
        case .lighting: LightingView(session: session)
        case .changekey: KeyRemapView(session: session)
        case .macro: MacroView(session: session)
        case .performance: PerformanceView(session: session)
        case .configManage: ConfigManageView(session: session)
        case .other: OtherSettingsView(session: session)
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    let pages: [Page]
    @Binding var collapsed: Bool
    @State private var showDevices = false
    @State private var showConfigs = false

    var configName: String {
        if session.currentProfileID == 0 { return state.t("driver.onboardConfig1") }
        return session.profiles.profile(session.currentProfileID)?.name ?? state.t("driver.onboardConfig1")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { showDevices.toggle() } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: session.connection == .wired ? "cable.connector.horizontal" : "antenna.radiowaves.left.and.right")
                            .font(.system(size: 9)).foregroundStyle(p.secondaryText)
                        if !collapsed { Text(session.model.name).font(.system(size: 11.5)).lineLimit(1) }
                    }
                    Spacer()
                    if !collapsed { Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(p.secondaryText) }
                }
                .padding(.horizontal, 10).frame(height: 53).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showDevices, arrowEdge: .trailing) {
                DevicePopover(session: session) { showDevices = false }.environmentObject(state)
            }
            Button { showConfigs.toggle() } label: {
                HStack {
                    if !collapsed { Text(configName).font(.system(size: 11.5)).lineLimit(1) } else { Image(systemName: "square.stack").font(.system(size: 12)) }
                    Spacer()
                    if !collapsed { Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(p.secondaryText) }
                }
                .padding(.horizontal, 10).frame(height: 37).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showConfigs, arrowEdge: .trailing) {
                ConfigPopover(session: session) { showConfigs = false }.environmentObject(state)
            }
            .padding(.top, 10)
            if !collapsed {
                Text(state.t("driver.keyboardConfig")).font(.system(size: 10.8)).padding(.horizontal, 10).frame(height: 30, alignment: .center).padding(.top, 8)
            }
            VStack(spacing: 3) {
                ForEach(pages) { pg in
                    let selected = state.page == pg
                    Button { state.page = pg } label: {
                        HStack(spacing: 8) {
                            Image(systemName: pg.symbol).font(.system(size: 12)).frame(width: 16)
                            if !collapsed { Text(state.t(pg.titleKey)).font(.system(size: 11.7)).lineLimit(1).minimumScaleFactor(0.8) }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(selected ? p.onAccent : p.text)
                        .padding(.horizontal, 11)
                        .frame(height: 37)
                        .background(RoundedRectangle(cornerRadius: 8.3).fill(selected ? p.accent : Color.clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(state.t(pg.titleKey))
                }
            }
            .padding(.top, 2)
            Spacer()
            HStack {
                Spacer()
                Button { collapsed.toggle() } label: {
                    Image(systemName: "line.3.horizontal").font(.system(size: 10)).frame(width: 20, height: 20)
                        .background(Circle().stroke(p.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 20)
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .background(RoundedRectangle(cornerRadius: 6.7).fill(p.sidebar.opacity(state.wallpaperID.isEmpty ? 1 : 0.75)))
        .overlay(RoundedRectangle(cornerRadius: 6.7).stroke(p.softBorder, lineWidth: 0.5))
    }
}

/// The sidebar's device menu (`device-dropdown`): connected keyboards, the current one highlighted.
struct DevicePopover: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PopoverHeader(title: state.t("driver.selectDevice"), link: state.t("driver.deviceList")) {
                dismiss()
                state.goHome()
            }
            if session.isDemo {
                row(model: DeviceModel.demo, link: .wired, battery: nil, active: true) {}
            } else {
                ForEach(state.supportedKeyboards) { kb in
                    if let (model, link) = DeviceModel.find(pid: kb.productID) {
                        let active = session.link?.hid.id == kb.id
                        row(model: model, link: link, battery: active ? session.battery : nil, active: active) {
                            guard !active else { return }
                            dismiss()
                            Task {
                                state.disconnect()
                                await state.connect(kb)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 300)
    }

    func row(model: DeviceModel, link: ThockProtocol.Link, battery: Int?, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ResImage(path: model.image).frame(width: 64, height: 28)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        if link == .wired {
                            Image(systemName: "cable.connector.horizontal").font(.system(size: 9))
                        } else {
                            Text("🔋").font(.system(size: 9))
                            Text(battery.map { "\($0)%" } ?? "--").font(.system(size: 10))
                        }
                    }
                    .foregroundStyle(active ? p.onAccent.opacity(0.8) : p.secondaryText)
                    Text(model.name).font(.system(size: 11.5)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .foregroundStyle(active ? p.onAccent : p.text)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? p.accent : p.panelMuted))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// The sidebar's config menu: the onboard config and the local configs; a click applies one.
struct ConfigPopover: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PopoverHeader(title: state.t("driver.configFile"), link: state.t("driver.manageConfig")) {
                dismiss()
                state.page = .configManage
            }
            Text(state.t("driver.onboardConfig")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(p.secondaryText)
            row(id: 0, name: state.t("driver.onboardConfig1"))
            Text(state.t("driver.customConfig")).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(p.secondaryText)
                .padding(.top, 4)
            let custom = session.profiles.customProfiles
            if custom.isEmpty {
                Text(state.t("cloudConfigPanel.emptyPrompt")).font(.system(size: 11)).foregroundStyle(p.secondaryText)
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(custom, id: \.fileID) { prof in row(id: prof.fileID, name: prof.name) }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    func row(id: Int, name: String) -> some View {
        let active = session.currentProfileID == id
        return Button {
            guard !active else { return }
            dismiss()
            state.applyConfig(id, on: session, success: state.t("driver.switchConfigSuccess"), failure: state.t("driver.switchConfigFail"))
        } label: {
            HStack(spacing: 6) {
                Text(name).font(.system(size: 11.5)).lineLimit(1)
                if active {
                    Text(state.t("configManage.applying")).font(.system(size: 9.5))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(p.onAccent.opacity(0.18)))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 34)
            .foregroundStyle(active ? p.onAccent : p.text)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? p.accent : p.panelMuted))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PopoverHeader: View {
    @Environment(\.palette) var p
    let title: String
    let link: String
    let action: () -> Void

    var body: some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .semibold))
            Spacer()
            Button(action: action) { Text(link + " >").font(.system(size: 11)).foregroundStyle(p.secondaryText) }
                .buttonStyle(.plain)
        }
    }
}
