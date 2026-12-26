import EndorfyCore
import SwiftUI

/// The settings page's "Firmware Tools" card (`FirmwareTools`): one button per firmware tool for the
/// connected device, opening the update dialog.
struct FirmwareToolsCard: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p

    var body: some View {
        let tools = state.firmwareTools
        VStack(alignment: .leading, spacing: 18) {
            Text(state.t("firmwareTools.title")).font(.system(size: 13.3, weight: .semibold))
            LazyVGrid(columns: [GridItem(.fixed(223), spacing: 10, alignment: .leading), GridItem(.fixed(223), alignment: .leading)],
                      alignment: .leading, spacing: 10) {
                ForEach(tools) { tool in
                    Button { state.openFirmware(tool) } label: {
                        Text(state.t(tool.labelKey)).font(.system(size: 10)).lineLimit(2).multilineTextAlignment(.leading)
                            .padding(.horizontal, 10)
                            .frame(width: 223, height: 30, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 3).fill(p.panel))
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(p.border, lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if tools.isEmpty {
                Text(state.t("firmwareUpgrade.noDevice")).font(.system(size: 10.8)).foregroundStyle(p.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(17)
        .frame(width: 500, height: 282, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 6).fill(p.panelMuted))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(p.border, lineWidth: 1))
    }
}

/// `FirmwareUpgradeDialog`, 850 points wide like the original's el-dialog.
struct FirmwareDialog: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var updater: FirmwareUpdater

    static let warning = Color(red: 0.96, green: 0.42, blue: 0.0)

    var body: some View {
        GeometryReader { geo in
        ZStack(alignment: .top) {
            // `close-on-click-modal: false`: the dimmed backdrop swallows clicks.
            Color.black.opacity(0.5).ignoresSafeArea().contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.bottom, 16)
                Group {
                    switch updater.stage {
                    case .list: listPage
                    case .install: installPage
                    case .success: successPage
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(EdgeInsets(top: 14, leading: 14, bottom: 6, trailing: 14))
            .frame(width: 850, height: 600)
            .background(RoundedRectangle(cornerRadius: 4).fill(p.panel).shadow(color: .black.opacity(0.3), radius: 20, y: 10))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.softBorder, lineWidth: 1))
            // el-dialog's default `top: 15vh`.
            .padding(.top, max(10, min(geo.size.height * 0.15, geo.size.height - 610)))
        }
        .frame(width: geo.size.width, height: geo.size.height)
        }
        .onExitCommand { updater.close() }
    }

    var header: some View {
        HStack {
            Text(state.t("firmwareUpgrade.title")).font(.system(size: 15, weight: .semibold))
            Spacer()
            if updater.canClose {
                Button { updater.close() } label: {
                    Image(systemName: "xmark").font(.system(size: 11)).foregroundStyle(p.secondaryText).frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: List

    var listPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(state.t("firmwareUpgrade.selectDevice")).font(.system(size: 11.7)).foregroundStyle(p.secondaryText).padding(.bottom, 7)
            HStack(spacing: 10) {
                Menu {
                    Button(updater.tool.key) {}
                } label: {
                    HStack {
                        Text(updater.tool.key).font(.system(size: 11.7)).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 6)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .padding(.horizontal, 11)
                    .frame(width: 300, height: 36)
                    .background(RoundedRectangle(cornerRadius: 4).fill(p.panel))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.border, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                Button(state.t("firmwareUpgrade.authDevice")) { updater.authorize() }
                    .buttonStyle(DialogButtonStyle(height: 26.7, fontSize: 11.7, horizontal: 13))
            }
            HStack(spacing: 0) {
                Text(state.t("firmwareUpgrade.onlineFirmware")).font(.system(size: 11.7, weight: .semibold))
                    .foregroundStyle(p.onAccent).padding(.horizontal, 13).frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 2).fill(p.accent))
            }
            .padding(.vertical, 7)
            versionCard
            Spacer(minLength: 0)
        }
    }

    var versionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(updater.versionLabel).font(.system(size: 15, weight: .semibold))
                Text(state.t("firmwareUpgrade.latest")).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.02))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color(red: 0.996, green: 0.953, blue: 0.78)))
                Spacer()
                Button(state.t("firmwareUpgrade.install")) { updater.install() }
                    .buttonStyle(DialogButtonStyle(height: 26.7, fontSize: 11.7, horizontal: 13, radius: 5))
            }
            Text(state.t("firmwareUpgrade.updateContent")).font(.system(size: 11))
            Text(state.t("firmwareUpgrade.changelog1")).font(.system(size: 11))
        }
        .padding(13.3)
        .frame(width: 683, alignment: .topLeading)
        .frame(minHeight: 131, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(p.panelMuted))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.softBorder, lineWidth: 1))
    }

    // MARK: Install

    var installPage: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle().fill(Self.warning).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 0.5 }
                Text(state.t("firmwareUpgrade.warning1")).font(.system(size: 11.7)).foregroundStyle(Self.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 4).fill(Self.warning.opacity(p.isDark ? 0.14 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Self.warning.opacity(0.35), lineWidth: 1))
            .padding(.bottom, 18)

            VStack(spacing: 13.3) {
                UpdateIllustration().frame(width: 700, height: 160)
                Text(state.t(updater.tool.kind == .keyboard ? "firmwareUpgrade.warning2" : "firmwareUpgrade.warning4"))
                    .font(.system(size: 11.7)).multilineTextAlignment(.center)
            }
            .padding(16.7)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(p.panelMuted))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(p.softBorder, lineWidth: 1))

            Spacer(minLength: 0)
            Group {
                if updater.flashing { flashingPanel } else { startPanel }
            }
            .frame(maxWidth: .infinity, minHeight: 100)
        }
    }

    var startPanel: some View {
        VStack(spacing: 0) {
            Text(state.t("firmwareUpgrade.note")).font(.system(size: 11.7)).foregroundStyle(p.secondaryText).multilineTextAlignment(.center)
                .padding(.bottom, 8.3)
            Button(state.t("firmwareUpgrade.startFlash")) { updater.start() }
                .buttonStyle(DialogButtonStyle(width: 134, height: 32, fontSize: 12.5))
                .padding(.top, 8)
        }
    }

    var flashingPanel: some View {
        VStack(spacing: 7) {
            Text(state.t("firmwareUpgrade.flashing")).font(.system(size: 13.3, weight: .semibold))
            HStack(spacing: 6) {
                ProgressBar(value: Double(updater.progress) / 100).frame(width: 611, height: 16)
                Image(systemName: "checkmark.circle").font(.system(size: 14)).foregroundStyle(Color(red: 0.4, green: 0.76, blue: 0.23))
            }
            Text("\(updater.progress)%").font(.system(size: 13.3, weight: .medium))
            Text(state.t("firmwareUpgrade.flashTip")).font(.system(size: 10.8)).foregroundStyle(p.secondaryText)
        }
    }

    // MARK: Success

    var successPage: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ZStack {
                Circle().fill(state.baseColorHex.isEmpty ? p.secondaryText : p.accent).frame(width: 44, height: 44)
                Image(systemName: "checkmark").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
            }
            .padding(.bottom, 22)
            Text(state.t("firmwareUpgrade.successTitle")).font(.system(size: 16.7, weight: .semibold)).padding(.bottom, 16)
            Text(state.t("firmwareUpgrade.successTip")).font(.system(size: 11.7)).foregroundStyle(p.secondaryText).multilineTextAlignment(.center)
            Button(state.t("firmwareUpgrade.finish")) { updater.finish() }
                .buttonStyle(DialogButtonStyle(width: 134, height: 32, fontSize: 11.7))
                .padding(.top, 50)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 28)
    }
}

/// The install page's drawing: the original's inline 700 × 160 SVG.
struct UpdateIllustration: View {
    var body: some View {
        Canvas { ctx, _ in
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ hex: UInt32) {
                let c = Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
                ctx.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(c))
            }
            rect(10, 10, 680, 140, 8, 0x444444)
            rect(100, 40, 160, 100, 4, 0x555555)
            rect(110, 50, 140, 70, 2, 0x333333)
            rect(110, 120, 140, 15, 0, 0x666666)
            rect(240, 120, 20, 15, 2, 0xFF7D00)
            var wire = Path()
            wire.move(to: CGPoint(x: 260, y: 125))
            wire.addLine(to: CGPoint(x: 350, y: 125))
            wire.addLine(to: CGPoint(x: 350, y: 40))
            wire.addLine(to: CGPoint(x: 450, y: 40))
            ctx.stroke(wire, with: .color(Color(white: 0.4)), lineWidth: 2)
            rect(440, 35, 15, 15, 2, 0xFF7D00)
            rect(460, 40, 180, 100, 4, 0x555555)
            rect(470, 50, 160, 70, 2, 0x333333)
        }
    }
}

struct ProgressBar: View {
    @Environment(\.palette) var p
    let value: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(p.softBorder)
                Capsule().fill(p.accent).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
    }
}

/// The dialog's dark primary buttons (`auth-btn`, `install-btn`, `start-flash-btn`, `finish-btn`).
struct DialogButtonStyle: ButtonStyle {
    @Environment(\.palette) var p
    var width: CGFloat? = nil
    var height: CGFloat
    var fontSize: CGFloat
    var horizontal: CGFloat = 0
    var radius: CGFloat = 3
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundStyle(p.onAccent)
            .padding(.horizontal, horizontal)
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: radius).fill(p.accent))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
    }
}
