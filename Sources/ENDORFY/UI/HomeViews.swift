import EndorfyCore
import SwiftUI

struct TopBar: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p

    var body: some View {
        HStack(spacing: 14) {
            if state.route != .home {
                Button {
                    if state.route == .driver { state.goHome() } else { state.route = state.session == nil ? .home : .driver }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: state.route == .driver ? "arrow.uturn.backward" : "chevron.left").font(.system(size: 12, weight: .medium))
                        Text(state.route == .driver ? state.t("driveGather.home") : state.t("settingsMenu.back")).font(.system(size: 13, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
                .padding(.leading, state.route == .driver ? 120 : 14)
            }
            Spacer()
            if state.demoMode {
                Button { state.exitDemo() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.rectangle.fill").font(.system(size: 11))
                        Text(state.t("driveGather.exitDemo")).font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(p.danger))
                }
                .buttonStyle(.plain)
            } else {
                iconButton("video", help: state.t("driveGather.experienceDemo")) { state.enterDemoFromTopBar() }
            }
            iconButton("photo", help: state.t("driveGather.wallpaperSetting")) { state.route = .wallpaper }
            // The original's quick theme menu; its labels are not translated there either.
            Menu {
                ForEach([(ThemeMode.light, "Light"), (ThemeMode.dark, "Dark"), (ThemeMode.auto, "Auto")], id: \.0) { mode, name in
                    Button { state.themeMode = mode.rawValue } label: {
                        if state.themeMode == mode.rawValue { Label(name, systemImage: "checkmark") } else { Text(name) }
                    }
                }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 14))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            Menu {
                ForEach(I18n.languages, id: \.code) { lang in
                    Button { state.language = lang.code } label: {
                        if lang.code == state.language { Label(lang.name, systemImage: "checkmark") } else { Text(lang.name) }
                    }
                }
            } label: {
                Image(systemName: "globe").font(.system(size: 14))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            iconButton("gearshape", help: state.t("driveGather.systemSetting")) { state.openSettings() }
        }
    }

    func iconButton(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 14)).frame(width: 22, height: 22) }
            .buttonStyle(.plain)
            .help(help)
    }
}

/// Start screen ("Please connect your device.") or, once keyboards are present, the device list.
struct HomeView: View {
    @EnvironmentObject var state: AppState
    var body: some View { HomeContent(hid: state.hid) }
}

struct HomeContent: View {
    @EnvironmentObject var state: AppState
    @ObservedObject var hid: HIDManager
    @Environment(\.palette) var p

    var supported: [HIDKeyboard] {
        hid.keyboards.filter { DeviceModel.find(pid: $0.productID) != nil }
            .sorted { (DeviceModel.find(pid: $0.productID)?.1.rawValue ?? 9, $0.productID) < (DeviceModel.find(pid: $1.productID)?.1.rawValue ?? 9, $1.productID) }
    }

    var body: some View {
        if state.demoMode || !supported.isEmpty {
            DeviceListView(keyboards: supported)
        } else {
            ConnectView()
        }
    }
}

struct ConnectView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p

    var body: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 0)
            VStack(spacing: 0) {
                Capsule().fill(Color(white: 0.45)).frame(width: 10, height: 50)
                RoundedRectangle(cornerRadius: 2).fill(Color(white: 0.55)).frame(width: 16, height: 14)
                RoundedRectangle(cornerRadius: 1).fill(Color(white: 0.85)).frame(width: 10, height: 8)
            }
            .padding(.bottom, 70)
            ResImage(path: "images/main-keyboard-preview.png")
                .frame(width: 660)
                .colorInvert(p.isDark)
            Button {
                state.hid.requestAccess()
                state.hid.refreshAccess()
                if !state.hid.accessGranted { state.needsPermission = true }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                    Text(state.t("connect.details4")).font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(p.onAccent)
                .padding(.horizontal, 32).padding(.vertical, 11)
                .background(RoundedRectangle(cornerRadius: 9).fill(p.accent).shadow(color: .black.opacity(0.2), radius: 4, y: 2))
            }
            .buttonStyle(.plain)
            .padding(.top, 36)
            Text(state.t("connect.title")).font(.system(size: 16, weight: .semibold)).padding(.top, 16)
            Text(state.t("connect.desc")).font(.system(size: 12)).multilineTextAlignment(.center).frame(width: 330).padding(.top, 10)
            Button(state.t("connect.enterDemoMode")) { state.enterDemo() }
                .buttonStyle(PillButtonStyle())
                .padding(.top, 18)
            Spacer()
        }
        .padding(.top, 0)
    }
}

extension View {
    @ViewBuilder func colorInvert(_ on: Bool) -> some View {
        if on { self.colorInvert() } else { self }
    }
}

struct DeviceListView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    let keyboards: [HIDKeyboard]

    /// Configurator `.device-list`: cards share a wrapping row (`flex: 1`), one card is 750 wide.
    var body: some View {
        let count = (state.demoMode ? 1 : 0) + keyboards.filter { DeviceModel.find(pid: $0.productID) != nil }.count
        let columns = max(1, min(count, 3))
        GeometryReader { geo in
            ScrollView {
                VStack(spacing: 22) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 300), spacing: 24, alignment: .top), count: columns), spacing: 24) {
                        if state.demoMode {
                            DeviceCard(model: DeviceModel.demo, link: .wired, online: true, battery: nil) { state.openDemoDevice() }
                        }
                        ForEach(keyboards) { kb in
                            if let (model, link) = DeviceModel.find(pid: kb.productID) {
                                DeviceCardLive(kb: kb, model: model, link: link)
                            }
                        }
                    }
                    .frame(maxWidth: columns == 1 ? 750 : CGFloat(columns) * 420 + CGFloat(columns - 1) * 24)
                    if state.demoMode {
                        Button(state.t("connectList.exitDemoMode")) { state.exitDemo() }.buttonStyle(PillButtonStyle())
                    } else {
                        Button(state.t("connectList.enterDemoMode")) { state.enterDemo() }.buttonStyle(PillButtonStyle())
                    }
                    Text(state.t("connectList.bluetoothTip")).font(.system(size: 11)).foregroundStyle(p.secondaryText)
                }
                .padding(.horizontal, 40)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollIndicators(.automatic)
        }
    }
}

/// Checks whether a receiver's keyboard is awake before offering it, like the configurator's battery poll.
struct DeviceCardLive: View {
    @EnvironmentObject var state: AppState
    let kb: HIDKeyboard
    let model: DeviceModel
    let link: ThockProtocol.Link
    @State private var online: Bool?
    @State private var battery: Int?

    var body: some View {
        DeviceCard(model: model, link: link, online: link == .wired ? true : online, battery: battery) {
            Task { await state.connect(kb) }
        }
        .task(id: kb.id) {
            guard link == .dongle, state.hid.accessGranted, (try? kb.open()) != nil else { return }
            let l = KeyboardLink(hid: kb, link: link)
            let b = await l.batteryPercent()
            online = (b ?? -1) >= 0
            battery = (b ?? -1) >= 0 ? b : nil
        }
    }
}

struct DeviceCard: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    let model: DeviceModel
    let link: ThockProtocol.Link
    let online: Bool?
    let battery: Int?
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                Text(model.name).font(.system(size: 18, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                ResImage(path: model.image).frame(maxWidth: 430).frame(height: 180)
                Circle().fill(online == true ? Color.green : Color.gray).frame(width: 11, height: 11)
                HStack(spacing: 8) {
                    Image(systemName: link == .wired ? "cable.connector.horizontal" : "antenna.radiowaves.left.and.right").font(.system(size: 11))
                    Text(state.t(link == .wired ? "connectList.wired" : "connectList.wireless")).font(.system(size: 11))
                    if let battery { Text("· \(battery)%").font(.system(size: 11)) }
                }
                if online == false {
                    Text(state.t("connectList.tips1")).font(.system(size: 11)).foregroundStyle(p.secondaryText)
                }
            }
            .padding(.vertical, 28)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(p.isDark ? Color(white: 0.16) : Color(red: 0.87, green: 0.88, blue: 0.9)).opacity(hover ? 1 : 0.92))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
