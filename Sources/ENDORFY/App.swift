import AppKit
import SwiftUI

@main
struct EndorfyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var state = AppState()

    var body: some Scene {
        WindowGroup("ENDORFY") {
            RootView()
                .environmentObject(state)
                .frame(minWidth: CanvasScale.minWindow.width, minHeight: CanvasScale.minWindow.height)
        }
        .defaultSize(width: 1500, height: 940)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Quitting while firmware is being written could leave the keyboard without working firmware.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard MainActor.assumeIsolated({ FirmwareUpdater.isFlashing }) else { return .terminateNow }
        let lang = UserDefaults.standard.string(forKey: "ENDORFY-hub-lang") ?? "en"
        let alert = NSAlert()
        alert.messageText = I18n.text("firmwareUpgrade.flashing", locale: lang, args: [:])
        alert.informativeText = I18n.text("firmwareUpgrade.flashTip", locale: lang, args: [:])
        alert.alertStyle = .warning
        alert.runModal()
        return .terminateCancel
    }
}

struct RootView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.colorScheme) var systemScheme

    var body: some View {
        let dark = (state.colorScheme ?? systemScheme) == .dark
        let palette = Palette.make(dark: dark, baseHex: state.baseColorHex)
        ZStack {
            DesignCanvas {
                ZStack {
                    VStack(spacing: 0) {
                        TopBar()
                            .padding(.horizontal, 20)
                            .frame(height: 44)
                        content
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if let s = state.session {
                        SessionProgress(session: s)
                    }
                    if state.connecting {
                        LoadingOverlay(progress: nil)
                    }
                    if let fw = state.firmware {
                        FirmwareDialog(updater: fw)
                    }
                    VStack {
                        if let toast = state.toast {
                            ToastView(toast: toast).transition(.move(edge: .top).combined(with: .opacity)).padding(.top, 14)
                        }
                        Spacer()
                    }
                    .animation(.easeOut(duration: 0.2), value: state.toast)
                }
            }
        }
        .background { background(palette) }
        .environment(\.palette, palette)
        .preferredColorScheme(state.colorScheme)
        .foregroundStyle(palette.text)
        .sheet(isPresented: $state.needsPermission) { PermissionSheet() }
        .onAppear { if !BenchDriver.runIfRequested(state) { SnapshotDriver.runIfRequested(state) } }
    }

    @ViewBuilder var content: some View {
        switch state.route {
        case .home: HomeView()
        case .driver: DriverView()
        case .settings: SettingsView()
        case .wallpaper: WallpaperView()
        }
    }

    @ViewBuilder func background(_ p: Palette) -> some View {
        if let wp = Wallpaper.all.first(where: { $0.id == state.wallpaperID }), let img = Res.fullSizeImage(wp.file) {
            // Scaled to fill, the image is larger than the window in one direction. It is drawn in an
            // overlay of a view that takes exactly the window's size, so it never widens the pages.
            Color.clear
                .overlay {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                        .blur(radius: state.wallpaperBlur / 5, opaque: true)
                        .brightness((state.wallpaperBrightness - 100) / 200)
                }
                .clipped()
                .ignoresSafeArea()
        } else {
            p.background.ignoresSafeArea()
        }
    }
}

/// Observes the session so its read/write progress shows above every page.
struct SessionProgress: View {
    @ObservedObject var session: KeyboardSession
    var body: some View {
        if let progress = session.loadProgress { LoadingOverlay(progress: progress) }
    }
}

struct LoadingOverlay: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    let progress: Double?
    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(spacing: 14) {
                Text(state.t("dataLoading.title")).font(.system(size: 15, weight: .semibold))
                if let progress {
                    ProgressView(value: progress).progressViewStyle(.linear).frame(width: 260).tint(p.accent)
                    Text("\(Int(progress * 100))%").font(.system(size: 12)).foregroundStyle(p.secondaryText)
                } else {
                    ProgressView().controlSize(.small)
                }
                Text(state.t((progress ?? 0) < 1 ? "dataLoading.loadingTip" : "dataLoading.finishTip"))
                    .font(.system(size: 12)).foregroundStyle(p.secondaryText)
            }
            .padding(28)
            .background(RoundedRectangle(cornerRadius: 12).fill(p.panel))
        }
    }
}

struct PermissionSheet: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Input Monitoring permission needed").font(.system(size: 15, weight: .semibold))
            Text("macOS only lets apps talk to the keyboard's configuration interface after you allow Input Monitoring. Turn on ENDORFY in System Settings → Privacy & Security → Input Monitoring, then reopen the app.")
                .font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { state.needsPermission = false }.buttonStyle(PillButtonStyle())
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
                    state.needsPermission = false
                }.buttonStyle(PillButtonStyle(filled: true))
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

/// The configurator renders one fixed design and scales it with the window (`fontSize = 16 × innerWidth / 1920`).
/// This does the same: pages are laid out on a canvas of at least `design` points, scaled uniformly so the
/// canvas fits the window. The canvas grows in whichever direction the window is relatively larger, so pages
/// stretch instead of letterboxing. Scaling up stops at `maxScale`; past that, pages get more room instead.
enum CanvasScale {
    static let design = CGSize(width: 1500, height: 940)
    static let minScale: CGFloat = 0.72
    static let maxScale: CGFloat = 1.3
    static let minWindow = CGSize(width: (design.width * minScale).rounded(), height: (design.height * minScale).rounded())

    static func scale(for size: CGSize) -> CGFloat {
        guard size.width > 0, size.height > 0 else { return 1 }
        return min(maxScale, max(minScale, min(size.width / design.width, size.height / design.height)))
    }
}

struct DesignCanvas<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            let s = CanvasScale.scale(for: geo.size)
            content
                .frame(width: geo.size.width / s, height: geo.size.height / s)
                .scaleEffect(s, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }
}
