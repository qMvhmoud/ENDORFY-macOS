import AppKit
import EndorfyCore
import Foundation

/// Where firmware packets go: the keyboard's HID interface, or a file in a dry run.
@MainActor
protocol FirmwareTransport {
    /// Declared length of output report 5, if known.
    var reportLength: Int? { get }
    /// Writes one packet and waits for the device's reply (`V3`).
    func exchange(_ packet: [UInt8], timeout: TimeInterval) async throws
    /// Writes one packet without waiting (the end command, after which the device restarts).
    func write(_ packet: [UInt8]) throws
}

@MainActor
struct HIDFirmwareTransport: FirmwareTransport {
    let kb: HIDKeyboard
    var reportLength: Int? { kb.outputReportLength(ThockFirmware.reportID) }

    func exchange(_ packet: [UInt8], timeout: TimeInterval) async throws {
        _ = try await kb.exchangeReport(ThockFirmware.reportID, packet, accept: [ThockFirmware.reportID, ThockProtocol.reportID], timeout: timeout)
    }

    func write(_ packet: [UInt8]) throws { try kb.sendReport(ThockFirmware.reportID, packet) }
}

/// `ENDORFY_FIRMWARE_DRYRUN=<file>`: runs the whole update but writes each packet, as hex, to the file
/// instead of the keyboard, and answers every packet itself. Nothing is sent to the device.
@MainActor
final class DryRunTransport: FirmwareTransport {
    let reportLength: Int?
    private let url: URL
    private let delay: UInt64
    private var lines: [String] = []

    init(url: URL, reportLength: Int?) {
        self.url = url
        self.reportLength = reportLength
        let ms = UInt64(ProcessInfo.processInfo.environment["ENDORFY_FIRMWARE_DRYRUN_DELAY_MS"] ?? "") ?? 1
        delay = ms * 1_000_000
    }

    static var requested: URL? {
        ProcessInfo.processInfo.environment["ENDORFY_FIRMWARE_DRYRUN"].map { URL(fileURLWithPath: $0) }
    }

    func exchange(_ packet: [UInt8], timeout: TimeInterval) async throws {
        record(packet)
        if lines.count % 1000 == 0 { flush() }
        if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
    }

    func write(_ packet: [UInt8]) throws {
        record(packet)
        flush()
    }

    private func record(_ packet: [UInt8]) {
        lines.append(packet.map { String(format: "%02x", $0) }.joined())
    }

    private func flush() {
        try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

/// The configurator's `FirmwareUpgradeDialog` for one firmware tool: device authorisation, the online
/// firmware list, the install page with its warnings, the flash itself and the success page.
@MainActor
final class FirmwareUpdater: ObservableObject {
    enum Stage { case list, install, success }

    /// True while firmware is being written; the app refuses to quit meanwhile.
    static private(set) var isFlashing = false

    let tool: ThockFirmware.Tool
    let demo: Bool
    @Published var stage: Stage = .list
    @Published private(set) var authorized = false
    /// `I`: the flashing panel is showing.
    @Published private(set) var flashing = false
    /// `E`: percent shown under the bar.
    @Published private(set) var progress = 0

    private unowned let state: AppState
    private var device: HIDKeyboard?
    /// Data packets are going out (`firmwareFlashInProgress`).
    private var transferring = false
    /// The last data packet has been written; only its reply is outstanding.
    private var wroteLastPacket = false
    private var aborted = false
    private var demoTask: Task<Void, Never>?

    init(tool: ThockFirmware.Tool, demo: Bool, state: AppState) {
        self.tool = tool
        self.demo = demo
        self.state = state
    }

    /// The dialog's close button and Escape work except while flashing and on the success page.
    var canClose: Bool { !flashing && stage != .success }

    /// One entry, the current tool's version, as `J` builds it.
    var versionLabel: String { tool.version }

    // MARK: Actions

    /// `Qx`: the "+ Authorize Device" button. On macOS this opens the tool's HID interface.
    func authorize() {
        if demo {
            authorized = true
            state.show(.success, state.t("firmwareUpgrade.demoAuthSuccess"))
            return
        }
        guard let kb = state.hid.keyboards.first(where: { $0.productID == tool.pid && $0.vendorID == ThockProtocol.vendorID }) else {
            state.show(.warning, state.t("firmwareUpgrade.deviceNotConnected"))
            return
        }
        do {
            try kb.open()
            device = kb
            authorized = true
            state.show(.success, state.t("firmwareUpgrade.authRealSuccess"))
        } catch {
            state.show(.error, state.t("firmwareUpgrade.authFail"))
        }
    }

    /// `e6`: "Update Now!" on the version card.
    func install() {
        guard authorized else { state.show(.warning, state.t("firmwareUpgrade.authDeviceTip")); return }
        if !demo, let s = state.session {
            let current = (s.connection == .dongle ? s.receiverVersion : s.firmwareVersion).trimmingCharacters(in: .whitespaces)
            if !current.isEmpty, current != "--", current.uppercased() == tool.version.uppercased() {
                state.show(.warning, state.t("firmwareUpgrade.alreadyLatest"))
                return
            }
        }
        stage = .install
        flashing = false
    }

    /// `c6`: "Update Now!" on the install page.
    func start() {
        guard !flashing else { return }
        if demo { simulate(); return }
        guard authorized, let kb = device else { state.show(.error, state.t("firmwareUpgrade.authDeviceTip")); return }
        guard tool.isSupported else { state.show(.error, state.t("firmwareUpgrade.updateFail")); return }
        // Interlock for automated runs: a scripted session never writes firmware to a real keyboard.
        if ProcessInfo.processInfo.environment["ENDORFY_SNAPSHOT_SCRIPT"] != nil, DryRunTransport.requested == nil {
            NSLog("ENDORFY firmware: refused, scripted session without ENDORFY_FIRMWARE_DRYRUN")
            state.show(.error, state.t("firmwareUpgrade.updateFail"))
            return
        }
        flashing = true
        progress = 0
        aborted = false
        wroteLastPacket = false
        Task { await run(kb) }
    }

    /// `Ox`: "Finish" on the success page, and the end of a failed update: back to the device list.
    func finish() {
        demoTask?.cancel()
        state.closeFirmware(returnHome: true)
    }

    /// `zx` / `Xx`: the close button.
    func close() {
        guard canClose else { return }
        demoTask?.cancel()
        state.closeFirmware(returnHome: false)
    }

    // MARK: Flashing

    /// `a6`: demo mode adds 2 % every 100 ms.
    private func simulate() {
        flashing = true
        progress = 0
        demoTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled else { return }
                self.progress += 2
                if self.progress >= 100 { self.succeed(); return }
            }
        }
    }

    private func run(_ kb: HIDKeyboard) async {
        Self.isFlashing = true
        setWindowsClosable(false)
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Keyboard firmware update")
        defer {
            ProcessInfo.processInfo.endActivity(activity)
            Self.isFlashing = false
            setWindowsClosable(true)
        }

        // `tx`: download and decode. The original goes on to "succeed" when this fails; the port stops here.
        let image: [UInt8]
        do {
            image = try await download()
        } catch {
            NSLog("ENDORFY firmware: load failed: \(error)")
            flashing = false
            state.show(.error, state.t("firmwareUpgrade.loadFail"))
            return
        }

        let plan = ThockFirmware.plan(image, kind: tool.kind)
        let transport: FirmwareTransport = DryRunTransport.requested.map { DryRunTransport(url: $0, reportLength: kb.outputReportLength(ThockFirmware.reportID)) }
            ?? HIDFirmwareTransport(kb: kb)
        // Size every packet before anything is sent, so a mismatch cannot stop the update half-way.
        let packets: [[UInt8]]
        do {
            guard let length = transport.reportLength else { throw ThockFirmware.FitError.noReport }
            packets = try plan.all.map { try ThockFirmware.fit($0, reportLength: length) }
        } catch {
            NSLog("ENDORFY firmware: report 5 does not fit: \(error)")
            flashing = false
            state.show(.error, state.t("firmwareUpgrade.updateFail"))
            return
        }
        let start = packets[0], data = packets.dropFirst().dropLast(), end = packets[packets.count - 1]

        do {
            try await transport.exchange(start, timeout: 30)
            transferring = true
            for (i, p) in data.enumerated() {
                if aborted { return }
                if i == data.count - 1 { wroteLastPacket = true }
                try await transport.exchange(p, timeout: 10)
                progress = plan.progress(afterSending: i + 1)
            }
            transferring = false
            if aborted { return }
            progress = 100
            // `lx` / `Ix` are sent without waiting: the device restarts after it.
            try? transport.write(end)
            succeed()
        } catch {
            transferring = false
            if aborted || stage == .success { return }
            NSLog("ENDORFY firmware: transfer failed at \(progress)%: \(error)")
            fail()
        }
    }

    private func download() async throws -> [UInt8] {
        var request = URLRequest(url: tool.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = "GET"
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try ThockFirmware.decode(Array(data))
    }

    /// `Nx`.
    private func succeed() {
        transferring = false
        flashing = false
        progress = 100
        stage = .success
        state.show(.success, state.t(demo ? "firmwareUpgrade.demoUpgradeComplete" : "firmwareUpgrade.upgradeComplete"))
    }

    private func fail() {
        flashing = false
        state.show(.error, state.t("firmwareUpgrade.updateFail"))
        finish()
    }

    /// The authorised device went away.
    func deviceRemoved(_ kb: HIDKeyboard) {
        guard !demo, kb === device || device == nil else { return }
        if stage == .success { return }            // the keyboard restarting after the update
        if flashing && wroteLastPacket {           // restarted before answering the last packet
            aborted = true
            succeed()
            return
        }
        aborted = true
        if flashing { fail() } else { finish() }
    }

    private func setWindowsClosable(_ on: Bool) {
        for w in NSApp.windows where w.isVisible { w.standardWindowButton(.closeButton)?.isEnabled = on }
    }
}
