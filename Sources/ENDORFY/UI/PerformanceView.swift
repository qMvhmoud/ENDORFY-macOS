import EndorfyCore
import SwiftUI

struct PerformanceView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession

    var settings: Layout.Performance? { session.layout.performanceSettings }
    var f: [UInt8] { session.funcArea }
    func on(_ off: Int) -> Bool { f[off] != 0 && f[off] != 0x00 }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let kl = settings?.keyLayout, kl.enabled {
                    section(state.t("performance.keyLayout")) {
                        if kl.macMode == true {
                            SettingSwitch(title: state.t("performance.macMode"), detail: state.t("performance.macModeDesc"), isOn: on(FuncField.macMode)) { v in
                                session.currentLayer = 0
                                write(FuncField.macMode, v ? 0x01 : 0x00)
                            }
                        }
                        if kl.swapWASD == true {
                            SettingSwitch(title: state.t("performance.swapWASD"), detail: state.t("performance.swapWASDDesc"), isOn: on(FuncField.swapWASD)) { v in
                                write(FuncField.swapWASD, v ? 0x01 : 0x00)
                            }
                        }
                        if kl.key1ToF1 == true {
                            SettingSwitch(title: state.t("performance.key1ToF1"), detail: state.t("performance.key1ToF1Desc"), isOn: on(FuncField.key1ToF1)) { v in
                                write(FuncField.key1ToF1, v ? 0x01 : 0x00)
                            }
                        }
                        if kl.altRToArrow == true {
                            SettingSwitch(title: state.t("performance.altRToArrow"), detail: state.t("performance.altRToArrowDesc"), isOn: on(FuncField.altRToArrow)) { v in
                                write(FuncField.altRToArrow, v ? 0x01 : 0x00)
                            }
                        }
                        if kl.keyYToPrint == true {
                            SettingSwitch(title: state.t("performance.keyYToPrint"), detail: state.t("performance.keyYToPrintDesc"), isOn: on(FuncField.keyYToPrint)) { v in
                                write(FuncField.keyYToPrint, v ? 0x01 : 0x00)
                            }
                        }
                    }
                }
                if let kc = settings?.keyConflict, kc.enabled {
                    section(state.t("performance.keyConflict")) {
                        if kc.winLock == true {
                            SettingSwitch(title: state.t("performance.winLock"), detail: state.t("performance.winLockDesc"), isOn: f[FuncField.winLock] == 0xFF) { v in
                                write(FuncField.winLock, v ? 0xFF : 0x00)
                            }
                        }
                        if kc.sixKeyAntiGhost == true {
                            SettingSwitch(title: state.t("performance.sixKeyAntiGhost"), detail: state.t("performance.sixKeyAntiGhostDesc"), isOn: f[FuncField.sixKeyRollover] == 0x00) { v in
                                write(FuncField.sixKeyRollover, v ? 0x00 : 0xFF)
                            }
                        }
                    }
                }
                if let pw = settings?.powerPerformance, pw.enabled, let rates = pw.pollingRates, !rates.isEmpty {
                    section(state.t("performance.powerPerformance")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(state.t("performance.pollingRate")).font(.system(size: 13))
                            Text(state.t("performance.pollingRateDesc")).font(.system(size: 10.5)).foregroundStyle(p.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 4) {
                                ForEach(Array(rates.enumerated()), id: \.offset) { i, r in
                                    let sel = Int(f[FuncField.pollingRate]) == i
                                    Button { write(FuncField.pollingRate, UInt8(i)) } label: {
                                        Text(verbatim: String(r)).font(.system(size: 11.5, weight: sel ? .semibold : .regular))
                                            .frame(width: 41, height: 24)
                                            .foregroundStyle(sel ? p.onAccent : p.text)
                                            .background(RoundedRectangle(cornerRadius: 3).fill(sel ? p.accent : p.softBorder.opacity(0.7)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.top, 4)
                        }
                    }
                }
            }
            .frame(width: 517)
            .padding(.top, 10)
            .frame(maxWidth: .infinity)
        }
    }

    func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 13.3, weight: .semibold))
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 6).fill(p.panelMuted))
    }

    func write(_ off: Int, _ v: UInt8) {
        state.run { try await session.setFunc([(off, v)]) }
    }
}

struct OtherSettingsView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.palette) var p
    @ObservedObject var session: KeyboardSession
    @State private var confirmReset = false
    @State private var resetting = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    Image(systemName: session.connection == .wired ? "cable.connector.horizontal" : "antenna.radiowaves.left.and.right").font(.system(size: 10))
                    Text(state.t(session.connection == .wired ? "otherSetting.wiredConnection" : "connectList.wireless")).font(.system(size: 10.5))
                    if session.connection == .dongle, let b = session.battery, b >= 0 {
                        Text("· \(state.t("otherSetting.battery")) \(b)%").font(.system(size: 10.5))
                    }
                }
                ResImage(path: session.model.image).frame(width: 600, height: 260)
                row {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(state.t("otherSetting.keyboardFirmware")).font(.system(size: 15, weight: .semibold))
                        if let latest = session.layout.versions?.currentFirmwareVersion {
                            Text(state.t("otherSetting.latestVersion") + latest).font(.system(size: 11.5)).foregroundStyle(p.secondaryText)
                        }
                    }
                    Spacer()
                    Text(session.firmwareVersion).font(.system(size: 13, weight: .medium))
                }
                if session.connection == .dongle {
                    row {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(state.t("otherSetting.dongleFirmware")).font(.system(size: 15, weight: .semibold))
                            if let latest = session.layout.versions?.currentReceiverVersion {
                                Text(state.t("otherSetting.latestVersion") + latest).font(.system(size: 11.5)).foregroundStyle(p.secondaryText)
                            }
                        }
                        Spacer()
                        Text(session.receiverVersion).font(.system(size: 13, weight: .medium))
                    }
                }
                row {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(state.t("otherSetting.resetTitle")).font(.system(size: 15, weight: .semibold))
                        Text(state.t("otherSetting.resetDesc")).font(.system(size: 11.5))
                    }
                    Spacer()
                    Button(state.t("otherSetting.resetBtn")) {
                        if state.blockedInDemo() { return }
                        confirmReset = true
                    }
                    .buttonStyle(PillButtonStyle(filled: true))
                    .disabled(resetting)
                }
            }
            .frame(width: 600)
            .padding(.top, 14)
            .frame(maxWidth: .infinity)
        }
        .alert(state.t("otherSetting.resetTitle"), isPresented: $confirmReset) {
            Button(state.t("otherSetting.cancel"), role: .cancel) {}
            Button(state.t("otherSetting.confirm"), role: .destructive) { reset() }
        } message: { Text(state.t("otherSetting.resetDesc")) }
    }

    func row<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .center) { content() }
            .padding(.horizontal, 18).padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 4).fill(p.panelMuted))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(p.border, lineWidth: 1))
    }

    /// Restore defaults like the configurator: send `00 00 0D`, close the device, return to the device page.
    func reset() {
        resetting = true
        Task { @MainActor in
            defer { resetting = false }
            do {
                try await session.factoryReset()
                state.disconnect()
                state.show(.success, state.t("otherSetting.resetSuccess"))
            } catch {
                state.show(.error, state.t("otherSetting.resetFail"))
            }
        }
    }
}
