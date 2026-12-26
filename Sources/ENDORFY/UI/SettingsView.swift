import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @State private var section = "system"

    static let appVersion = "V0.1.1.1"
    static let portVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"

    var body: some View {
        HStack(alignment: .top, spacing: 36) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach([("system", "settingsMenu.system"), ("firmware", "settingsMenu.firmware"), ("help", "settingsMenu.help"), ("about", "settingsMenu.about")], id: \.0) { id, key in
                    Button { section = id } label: {
                        Text(state.t(key)).font(.system(size: 12, weight: section == id ? .semibold : .regular))
                            .foregroundStyle(section == id ? p.onAccent : p.text)
                            .lineLimit(1).fixedSize()
                            .padding(.leading, 20).frame(width: 125, height: 29, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(section == id ? p.accent : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.fixed(500), spacing: 14, alignment: .top), GridItem(.fixed(500), alignment: .top)], alignment: .leading, spacing: 14) {
                        systemCard.id("system")
                        interfaceCard
                        FirmwareToolsCard().id("firmware")
                        helpCard.id("help")
                        aboutCard.id("about")
                    }
                    .padding(.bottom, 30)
                }
                .onChange(of: section) { _, s in withAnimation { proxy.scrollTo(s, anchor: .top) } }
            }
            .frame(width: 500 * 2 + 14)
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity)
    }

    func card<C: View>(_ title: String, height: CGFloat = 204, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title).font(.system(size: 13.3, weight: .semibold))
            content()
            Spacer(minLength: 0)
        }
        .padding(17)
        .frame(width: 500, height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 6).fill(p.panelMuted))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(p.border, lineWidth: 1))
    }

    var systemCard: some View {
        card(state.t("systemSettings.title")) {
            HStack {
                Text(state.t("systemSettings.demoMode")).font(.system(size: 13))
                Spacer()
                Button(state.t(state.demoMode ? "systemSettings.exitDemoMode" : "systemSettings.enterDemoMode")) {
                    if state.demoMode { state.exitDemo() } else { state.enterDemo(); state.route = .home }
                }
                .buttonStyle(PillButtonStyle(compact: true))
            }
        }
    }

    var interfaceCard: some View {
        card(state.t("uiSettings.title")) {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.t("uiSettings.language")).font(.system(size: 11.5, weight: .medium))
                    Picker("", selection: $state.language) {
                        ForEach(I18n.languages, id: \.code) { Text($0.name).tag($0.code) }
                    }
                    .labelsHidden().frame(width: 220)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(state.t("theme.title")).font(.system(size: 11.5, weight: .medium))
                    HStack(spacing: 0) {
                        themeButton(.light, "sun.max", "theme.light")
                        themeButton(.dark, "moon", "theme.dark")
                        themeButton(.auto, "arrow.triangle.2.circlepath", "theme.auto")
                    }
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(p.border, lineWidth: 1))
                }
            }
        }
    }

    func themeButton(_ mode: ThemeMode, _ icon: String, _ key: String) -> some View {
        let sel = state.themeMode == mode.rawValue
        return Button { state.themeMode = mode.rawValue } label: {
            HStack(spacing: 5) { Image(systemName: icon).font(.system(size: 10)); Text(state.t(key)).font(.system(size: 11.5)) }
                .foregroundStyle(sel ? p.onAccent : p.text)
                .frame(width: 74, height: 30)
                .background(sel ? p.accent : p.panel)
        }
        .buttonStyle(.plain)
    }

    var helpCard: some View {
        card(state.t("helpSettings.title"), height: 282) {
            HStack(spacing: 18) {
                Button { NSWorkspace.shared.open(URL(string: "mailto:support-software@cooling.pl")!) } label: {
                    Text("support-software@cooling.pl").font(.system(size: 11.5))
                        .frame(width: 224, height: 100)
                        .background(RoundedRectangle(cornerRadius: 2).fill(p.softBorder.opacity(0.6)))
                }
                .buttonStyle(.plain)
                Button { NSWorkspace.shared.open(URL(string: "https://discord.com/invite/endorfy-1037741571996663859")!) } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "bubble.left.and.bubble.right.fill").font(.system(size: 26)).foregroundStyle(Color(red: 0.35, green: 0.40, blue: 0.95))
                        Text("Discord").font(.system(size: 11))
                    }
                    .frame(width: 224, height: 100)
                    .background(RoundedRectangle(cornerRadius: 2).fill(p.softBorder.opacity(0.6)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    var aboutCard: some View {
        card(state.t("aboutSettings.title")) {
            Text(state.t("aboutSettings.currentVersion") + Self.appVersion).font(.system(size: 13))
            Text(state.t("aboutSettings.copyright")).font(.system(size: 10.5))
            Text("Unofficial macOS port \(Self.portVersion), not made or supported by ENDORFY.")
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
            Button(state.t("aboutSettings.officialSite")) { NSWorkspace.shared.open(URL(string: "https://endorfy.com")!) }
                .buttonStyle(.plain).font(.system(size: 10.5))
        }
    }
}

struct WallpaperView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    static let swatches = ["#000000", "#BDBDBD", "#FFFFFF", "#FFB300", "#2F00FF"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(state.t("wallpaperPage.theme")).font(.system(size: 12, weight: .semibold))
                    HStack(spacing: 8) {
                        modeButton(.light, "☀︎", "wallpaperPage.light")
                        modeButton(.dark, "☾", "wallpaperPage.dark")
                        modeButton(.auto, "▭", "wallpaperPage.auto")
                    }
                }
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Text(state.t("wallpaperPage.customBaseColor")).font(.system(size: 13))
                            Button(state.t("wallpaperPage.resetDefault")) { state.baseColorHex = "" }.buttonStyle(PillButtonStyle(compact: true))
                        }
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 8) {
                                    ColorPicker("", selection: Binding(get: { Color(hex: state.baseColorHex) ?? (p.isDark ? .white : .black) },
                                                                       set: { state.baseColorHex = $0.hexString }), supportsOpacity: false)
                                        .labelsHidden()
                                    Text(state.baseColorHex.isEmpty ? (p.isDark ? "#FFFFFF" : "#000000") : state.baseColorHex).font(.system(size: 13))
                                }
                                HStack(spacing: 6) {
                                    ForEach(Self.swatches, id: \.self) { hex in
                                        Button { state.baseColorHex = hex } label: {
                                            Circle().fill(Color(hex: hex)!).frame(width: 10, height: 10).overlay(Circle().stroke(p.border, lineWidth: 0.5))
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                            Text(state.t("wallpaperPage.colorTip")).font(.system(size: 10)).frame(width: 290, alignment: .leading)
                        }
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 18) {
                        Text(state.t("wallpaperPage.imageCustom")).font(.system(size: 12, weight: .semibold))
                        HStack(spacing: 24) {
                            percentSlider(state.t("wallpaperPage.bgBlur"), value: $state.wallpaperBlur)
                            percentSlider(state.t("wallpaperPage.bgBrightness"), value: $state.wallpaperBrightness)
                        }
                    }
                    .frame(width: 360)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(state.t("wallpaperPage.bgWallpaper")).font(.system(size: 12, weight: .semibold))
                    HStack(spacing: 13) {
                        wallpaperTile(id: "", name: state.t("wallpaperPage.noBg"), image: nil)
                        ForEach(Wallpaper.all) { w in wallpaperTile(id: w.id, name: state.t(w.nameKey), image: w.file) }
                    }
                }
            }
            .frame(width: 6 * 161 + 5 * 13, alignment: .leading)
            .padding(.top, 14)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity)
        }
    }

    func modeButton(_ m: ThemeMode, _ icon: String, _ key: String) -> some View {
        let sel = state.themeMode == m.rawValue
        return Button { state.themeMode = m.rawValue } label: {
            Text(icon + " " + state.t(key)).font(.system(size: 13))
                .padding(.horizontal, 10).frame(height: 27)
                .foregroundStyle(sel ? p.onAccent : p.text)
                .background(RoundedRectangle(cornerRadius: 3).fill(sel ? p.accent : p.panelMuted))
        }
        .buttonStyle(.plain)
    }

    func percentSlider(_ title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text(title).font(.system(size: 11.5)); Spacer(); Text("\(Int(value.wrappedValue))%").font(.system(size: 11.5)) }
            Slider(value: value, in: 0...100).tint(p.accent).controlSize(.small)
        }
        .frame(width: 168)
    }

    func wallpaperTile(id: String, name: String, image: String?) -> some View {
        let sel = state.wallpaperID == id
        return Button { state.wallpaperID = id } label: {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3).fill(p.panelMuted)
                    if let image, let img = Res.image(image, maxPixel: 420) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 161, height: 125).clipped()
                    } else {
                        Text("/").font(.system(size: 26, weight: .ultraLight)).foregroundStyle(p.secondaryText)
                    }
                }
                .frame(width: 161, height: 125)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(sel ? p.text : .clear, lineWidth: 1))
                Text(name).font(.system(size: 10, weight: sel ? .semibold : .regular))
            }
        }
        .buttonStyle(.plain)
    }
}

extension Color {
    var hexString: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
