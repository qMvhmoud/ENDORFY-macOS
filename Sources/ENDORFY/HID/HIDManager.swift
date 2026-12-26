import EndorfyCore
import Foundation
import IOKit.hid

enum HIDError: LocalizedError {
    case accessDenied
    case openFailed(IOReturn)
    case sendFailed(IOReturn)
    case timeout(UInt8)
    case disconnected
    case busy

    var errorDescription: String? {
        switch self {
        case .accessDenied: return "Input Monitoring permission is required to talk to the keyboard."
        case let .openFailed(r): return String(format: "Could not open the keyboard (0x%08X).", r)
        case let .sendFailed(r): return String(format: "Could not send to the keyboard (0x%08X).", r)
        case let .timeout(c): return String(format: "The keyboard did not answer command 0x%02X.", c)
        case .disconnected: return "The keyboard was disconnected."
        case .busy: return "Another transfer to the keyboard is still running."
        }
    }
}

/// One matched configuration interface (VID 0x3738, usage page 0xFF1C, usage 0x92).
@MainActor
final class HIDKeyboard: Identifiable {
    let device: IOHIDDevice
    let id: UInt64
    let vendorID: Int
    let productID: Int
    let productName: String
    private(set) var isOpen = false
    private var buffer: UnsafeMutablePointer<UInt8>
    private let bufferSize = 256
    private var waiters: [(id: UUID, cmd: UInt8, cont: CheckedContinuation<[UInt8], Error>)] = []
    /// The firmware updater's single outstanding report exchange.
    private var reportWaiter: (id: UUID, accept: Set<UInt8>, cont: CheckedContinuation<[UInt8], Error>)?

    init(device: IOHIDDevice) {
        self.device = device
        var entry: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &entry)
        id = entry
        vendorID = HIDKeyboard.intProperty(device, kIOHIDVendorIDKey)
        productID = HIDKeyboard.intProperty(device, kIOHIDProductIDKey)
        productName = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "ENDORFY"
        buffer = .allocate(capacity: bufferSize)
        buffer.initialize(repeating: 0, count: bufferSize)
    }

    deinit { buffer.deallocate() }

    static func intProperty(_ d: IOHIDDevice, _ key: String) -> Int {
        (IOHIDDeviceGetProperty(d, key as CFString) as? NSNumber)?.intValue ?? 0
    }

    func open() throws {
        guard !isOpen else { return }
        let r = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else {
            throw r == kIOReturnNotPermitted || UInt32(bitPattern: r) == 0xE00002E2 ? HIDError.accessDenied : HIDError.openFailed(r)
        }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, { ctx, _, _, _, reportID, report, length in
            guard let ctx else { return }
            let me = Unmanaged<HIDKeyboard>.fromOpaque(ctx).takeUnretainedValue()
            var bytes = Array(UnsafeBufferPointer(start: report, count: length))
            // macOS hands numbered reports over with the report ID still in front.
            if reportID != 0, bytes.first == UInt8(truncatingIfNeeded: reportID) { bytes.removeFirst() }
            // Only the vendor reports matter; key, consumer and mouse reports on this interface are ignored.
            guard reportID == UInt32(ThockProtocol.reportID) || reportID == UInt32(ThockFirmware.reportID) else { return }
            MainActor.assumeIsolated { me.received(UInt8(reportID), bytes) }
        }, ctx)
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        isOpen = true
    }

    func close() {
        guard isOpen else { return }
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, nil, nil)
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        isOpen = false
        failAll(HIDError.disconnected)
    }

    func failAll(_ error: Error) {
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.cont.resume(throwing: error) }
        if let w = reportWaiter {
            reportWaiter = nil
            w.cont.resume(throwing: error)
        }
    }

    private func received(_ reportID: UInt8, _ data: [UInt8]) {
        if let w = reportWaiter, w.accept.contains(reportID) {
            reportWaiter = nil
            w.cont.resume(returning: data)
            return
        }
        guard reportID == ThockProtocol.reportID,
              let i = waiters.firstIndex(where: { ThockProtocol.isValidReply(data, cmd: $0.cmd) }) else { return }
        waiters.remove(at: i).cont.resume(returning: data)
    }

    /// Declared length of output report `reportID` on this interface, from its report descriptor.
    func outputReportLength(_ reportID: UInt8) -> Int? {
        guard let d = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data else { return nil }
        return ThockFirmware.outputReportLength(descriptor: Array(d), reportID: reportID)
    }

    /// Writes one output report with the given ID. Used for report 5 by the firmware updater only.
    func sendReport(_ reportID: UInt8, _ payload: [UInt8]) throws {
        try open()
        var report = [reportID] + payload
        let r = report.withUnsafeMutableBufferPointer { p in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(reportID), p.baseAddress!, p.count)
        }
        guard r == kIOReturnSuccess else { throw HIDError.sendFailed(r) }
    }

    /// Writes an output report and waits for the next input report whose ID is in `accept`, like the
    /// configurator's `V3` (which takes the next input report of any non-keyboard collection).
    func exchangeReport(_ reportID: UInt8, _ payload: [UInt8], accept: Set<UInt8>, timeout: TimeInterval) async throws -> [UInt8] {
        let wid = UUID()
        return try await withCheckedThrowingContinuation { cont in
            guard reportWaiter == nil else { cont.resume(throwing: HIDError.busy); return }
            reportWaiter = (wid, accept, cont)
            do { try sendReport(reportID, payload) } catch {
                if reportWaiter?.id == wid { reportWaiter = nil }
                cont.resume(throwing: error)
                return
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard let self, let w = self.reportWaiter, w.id == wid else { return }
                self.reportWaiter = nil
                w.cont.resume(throwing: HIDError.timeout(reportID))
            }
        }
    }

    /// Declared length of output report 4, read once from the report descriptor (63 on the keyboard and
    /// on the receiver). The configurator builds 31-byte packets for the receiver; macOS passes a short
    /// report through as is, and the receiver ignores it, so every packet is zero-padded to this length.
    private lazy var configReportLength: Int = outputReportLength(ThockProtocol.reportID) ?? 0

    /// Sends one report-4 payload (without the report ID), zero-padded to the declared report length.
    func send(_ payload: [UInt8]) throws {
        try open()
        var report = [ThockProtocol.reportID] + payload
        if payload.count < configReportLength { report += [UInt8](repeating: 0, count: configReportLength - payload.count) }
        let r = report.withUnsafeMutableBufferPointer { p in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(ThockProtocol.reportID), p.baseAddress!, p.count)
        }
        guard r == kIOReturnSuccess else { throw HIDError.sendFailed(r) }
    }

    /// Sends a payload and waits for the validated echo of `payload[2]`.
    func exchange(_ payload: [UInt8], timeout: TimeInterval) async throws -> [UInt8] {
        let cmd = payload[2]
        let wid = UUID()
        return try await withCheckedThrowingContinuation { cont in
            waiters.append((wid, cmd, cont))
            do { try send(payload) } catch {
                if let i = waiters.firstIndex(where: { $0.id == wid }) { waiters.remove(at: i).cont.resume(throwing: error) }
                return
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                guard let self, let i = self.waiters.firstIndex(where: { $0.id == wid }) else { return }
                self.waiters.remove(at: i).cont.resume(throwing: HIDError.timeout(cmd))
            }
        }
    }
}

/// Watches for ENDORFY configuration interfaces being plugged and unplugged.
@MainActor
final class HIDManager: ObservableObject {
    @Published private(set) var keyboards: [HIDKeyboard] = []
    @Published private(set) var accessGranted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    /// Called after an interface has gone away.
    var onRemove: ((HIDKeyboard) -> Void)?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let match: [String: Any] = [
            kIOHIDVendorIDKey: ThockProtocol.vendorID,
            kIOHIDDeviceUsagePageKey: ThockProtocol.usagePage,
            kIOHIDDeviceUsageKey: ThockProtocol.usage,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<HIDManager>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.added(device) }
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<HIDManager>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.removed(device) }
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }

    /// Shows the system prompt for Input Monitoring the first time; returns whether access is granted.
    @discardableResult
    func requestAccess() -> Bool {
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        }
        accessGranted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
        return accessGranted
    }

    func refreshAccess() {
        accessGranted = IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    private func added(_ device: IOHIDDevice) {
        let kb = HIDKeyboard(device: device)
        guard !keyboards.contains(where: { $0.id == kb.id }) else { return }
        keyboards.append(kb)
    }

    private func removed(_ device: IOHIDDevice) {
        guard let i = keyboards.firstIndex(where: { $0.device == device }) else { return }
        let kb = keyboards.remove(at: i)
        kb.failAll(HIDError.disconnected)
        onRemove?(kb)
    }
}
