import EndorfyCore
import Foundation

/// Serialises transactions like the configurator's lock queue (`b9`).
@MainActor
final class SerialQueue {
    private var tail: Task<Void, Never>?

    func run<T>(_ op: @escaping @MainActor () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task { @MainActor () -> Result<T, Error> in
            await previous?.value
            do { return .success(try await op()) } catch { return .failure(error) }
        }
        tail = Task { @MainActor in _ = await task.value }
        return try await task.value.get()
    }
}

/// The configuration protocol over one HID interface (wired keyboard or 2.4 GHz receiver).
@MainActor
final class KeyboardLink {
    let hid: HIDKeyboard
    let link: ThockProtocol.Link
    private let queue = SerialQueue()

    init(hid: HIDKeyboard, link: ThockProtocol.Link) {
        self.hid = hid
        self.link = link
    }

    private func pause(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }

    /// Fixed command with 3 tries and a 2 s timeout (`$7`).
    private func fixedLocked(_ cmd: ThockProtocol.Command, tries: Int = 3) async throws -> [UInt8] {
        var lastError: Error = HIDError.timeout(cmd.rawValue)
        for attempt in 1...tries {
            do { return try await hid.exchange(ThockProtocol.fixedPacket(cmd, link: link), timeout: 2) } catch {
                lastError = error
                if case HIDError.disconnected = error { throw error }
                if attempt < tries { await pause(100) }
            }
        }
        throw lastError
    }

    func fixed(_ cmd: ThockProtocol.Command) async throws -> [UInt8] {
        try await queue.run { try await self.fixedLocked(cmd) }
    }

    /// Reads `total` bytes of a table on `page`, wrapped in begin/end.
    func read(_ cmd: ThockProtocol.Command, total: Int, page: Int = 0, progress: (() -> Void)? = nil) async throws -> [UInt8] {
        try await queue.run {
            _ = try await self.fixedLocked(.begin)
            var out: [UInt8] = []
            do {
                for chunk in ThockProtocol.plan(total: total, page: page, link: self.link) {
                    let reply = try await self.hid.exchange(ThockProtocol.readPacket(cmd: cmd, chunk: chunk, link: self.link), timeout: 4)
                    out += ThockProtocol.payload(of: reply)
                    progress?()
                    await self.pause(2)
                }
            } catch {
                _ = try? await self.fixedLocked(.end, tries: 1)
                throw error
            }
            _ = try await self.fixedLocked(.end)
            return out
        }
    }

    /// Writes a whole table on `page`, wrapped in begin/end.
    func write(_ cmd: ThockProtocol.Command, data: [UInt8], page: Int = 0, progress: (() -> Void)? = nil) async throws {
        try await queue.run {
            _ = try await self.fixedLocked(.begin)
            do {
                for chunk in ThockProtocol.plan(total: data.count, page: page, link: self.link) {
                    _ = try await self.hid.exchange(ThockProtocol.writePacket(cmd: cmd, chunk: chunk, data: data, link: self.link), timeout: 4)
                    progress?()
                    await self.pause(2)
                }
            } catch {
                _ = try? await self.fixedLocked(.end, tries: 1)
                throw error
            }
            _ = try await self.fixedLocked(.end)
        }
    }

    /// Factory reset exactly as the configurator sends it (`br`): `00 00 0D`, no reply expected.
    func factoryReset() async throws {
        try await queue.run {
            try self.hid.send(ThockProtocol.packet([0, 0, ThockProtocol.Command.factoryReset.rawValue, 0, 0, 0, 0], link: self.link))
        }
    }

    func batteryPercent() async -> Int? {
        guard let online = try? await fixed(.online) else { return nil }
        let isOnline = online.count > 8 && (online[7] == 0xFF || online[8] == 0xFF)
        guard isOnline, let r = try? await fixed(.battery), r.count > 7 else { return -1 }
        return Int(r[7])
    }

    func version(_ cmd: ThockProtocol.Command) async -> String {
        guard let r = try? await fixed(cmd) else { return "" }
        return ThockProtocol.versionString(r)
    }
}
