import Foundation

/// Firmware update of the Telink-based Thock V2 keyboards and 2.4 GHz receivers, as the configurator's
/// `FirmwareUpgradeDialog` performs it. Sources in DriveGather-dMTBMG75.js:
/// - tool list `wc` (≈10697) and device options `k` (9543), download paths in `tx` (9739);
/// - decoding `sx(file.slice(8), 0)` with key `ox[0]` (9707), block CRC `Y` (9727);
/// - keyboard packets `wx` / `Bx` / `lx`, receiver packets `ux` / `Rx` / `Ix` (9805–9891);
/// - each packet is sent as output report 5 by `V3` (2013), which then waits for the next input report.
/// See docs/PROTOCOL.md for the description and the differences from the original.
public enum ThockFirmware {
    public static let reportID: UInt8 = 5
    public static let downloadBase = "https://software.endorfy.com/thock-v2/firmware/"

    /// The tool's `connectionType` (1 keyboard, 2 receiver), which is also its device option's `type`.
    public enum Kind: Int, Sendable { case keyboard = 1, receiver = 2 }

    public struct Tool: Hashable, Sendable, Identifiable {
        /// The option value and label the dialog's device select shows.
        public let key: String
        public let labelKey: String
        public let pid: Int
        public let version: String
        public let kind: Kind
        /// Folder under `firmware/` that `tx` downloads from.
        public let folder: String

        public var id: String { key }
        public var fileName: String { kind == .keyboard ? "keyboard_encrypt.bin" : "dongle_encrypt.bin" }
        public var url: URL { URL(string: ThockFirmware.downloadBase + folder + "/" + fileName)! }
        /// PID 248 (Thock V2 Compact, "28A" chip) uses a separate boot-loader protocol (`dn`), not ported.
        public var isSupported: Bool { pid != 248 }
    }

    /// `wc`, in its order.
    public static let tools: [Tool] = [
        Tool(key: "ENDORFY Thock V2 75% Witeless CZ Keyboard Firmware", labelKey: "firmwareTools.tool3", pid: 212, version: "V1.0.9", kind: .keyboard, folder: "KA90-CZ"),
        Tool(key: "ENDORFY Thock V2 75% Wireless CZ 2.4GHz Dongle Firmware", labelKey: "firmwareTools.tool4", pid: 213, version: "V1.0.4", kind: .receiver, folder: "KA90-CZ"),
        Tool(key: "Thock V2 TKL Wireless US Keyboard Firmware", labelKey: "firmwareTools.tool5", pid: 192, version: "V1.1.4", kind: .keyboard, folder: "K82-US"),
        Tool(key: "Thock V2 TKL Wireless US 2.4GHz Dongle Firmware", labelKey: "firmwareTools.tool6", pid: 193, version: "V1.0.3", kind: .receiver, folder: "K82-US"),
        Tool(key: "ENDORFY Thock V2 75% Wireless US Keyboard Firmware", labelKey: "firmwareTools.tool7", pid: 196, version: "V1.1.6", kind: .keyboard, folder: "K90-US"),
        Tool(key: "ENDORFY Thock V2 75% Wireless US 2.4GHz Dongle Firmware", labelKey: "firmwareTools.tool8", pid: 197, version: "V1.0.3", kind: .receiver, folder: "K90-US"),
        Tool(key: "Thock V2 Wireless US Keyboard Firmware", labelKey: "firmwareTools.tool9", pid: 198, version: "V0.1.1.4", kind: .keyboard, folder: "K87-US"),
        Tool(key: "Thock V2 Wireless US 2.4GHz Dongle Firmware", labelKey: "firmwareTools.tool10", pid: 199, version: "V0.1.0.7", kind: .receiver, folder: "K87-US"),
        Tool(key: "Thock V2 Compact Wireless US Keyboard Firmware", labelKey: "firmwareTools.tool11", pid: 194, version: "V0.1.1.1", kind: .keyboard, folder: "K89-US"),
        Tool(key: "Thock V2 Compact Wireless US 2.4GHz Dongle Firmware", labelKey: "firmwareTools.tool12", pid: 195, version: "V0.1.0.5", kind: .receiver, folder: "K89-US"),
        Tool(key: "Thock V2 Compact Keyboard Firmware", labelKey: "firmwareTools.tool13", pid: 248, version: "V0.1.1.6", kind: .keyboard, folder: "K90-WS-US"),
        Tool(key: "Thock V2 TKL Wireless US White Keyboard Firmware", labelKey: "firmwareTools.tool14", pid: 244, version: "V0.1.0.1", kind: .keyboard, folder: "K82-W-US"),
        Tool(key: "Thock V2 TKL Wireless 2.4 GHz US White Dongle Firmware", labelKey: "firmwareTools.tool15", pid: 245, version: "V0.1.0.1", kind: .receiver, folder: "K82-W-US"),
    ]

    /// Demo mode lists the Czech 75% tools whatever the demo device is (`FirmwareTools`, `n`).
    public static let demoPIDs = [212, 213]

    /// The tools the settings card lists for a connected device (`FirmwareTools`, `f`).
    public static func tools(forPID pid: Int, vendorID: Int) -> [Tool] {
        vendorID == ThockProtocol.vendorID ? tools.filter { $0.pid == pid } : []
    }

    // MARK: Firmware files

    public enum DecodeError: Error, Equatable {
        case notFirmware, badSignature, badSize, badChecksum, tooLarge
    }

    /// The first 8 bytes of every `*_encrypt.bin`; `tx` skips them without checking.
    public static let fileMagic: [UInt8] = Array("Eevision".utf8)

    /// `ox[0]`, the 64-byte XOR key `sx` uses for every Telink model.
    public static let xorKey: [UInt8] = [
        17, 148, 152, 72, 65, 65, 68, 22, 84, 88, 65, 121, 129, 68, 101, 22, 84, 22, 84, 152, 65, 69, 69, 22, 81, 101, 72, 70, 81, 101,
        70, 21, 143, 158, 94, 132, 177, 233, 132, 20, 25, 132, 228, 253, 249, 139, 73, 132, 232, 244, 152, 75, 152, 67, 152, 228, 241, 33,
        49, 69, 228, 97, 84, 30,
    ]

    /// Largest image whose block numbers fit the packets' 16-bit field.
    public static let maxImageSize = 65_535 * 16

    /// `sx(file.slice(8), 0)`, plus checks the original does not make: the file header, the Telink "KNLT"
    /// signature at offset 8, the image size field at 0x18, and the image's trailing CRC-32. A file that
    /// fails any of them is never flashed.
    public static func decode(_ file: [UInt8]) throws -> [UInt8] {
        guard file.count > 8 + 0x20, Array(file[0..<8]) == fileMagic else { throw DecodeError.notFirmware }
        var image = [UInt8](repeating: 0, count: file.count - 8)
        for i in image.indices { image[i] = file[8 + i] ^ xorKey[i % 64] }
        guard image.count <= maxImageSize else { throw DecodeError.tooLarge }
        guard Array(image[8..<12]) == Array("KNLT".utf8) else { throw DecodeError.badSignature }
        guard le32(image, 0x18) == UInt32(image.count) else { throw DecodeError.badSize }
        guard telinkCRC32(image[0..<(image.count - 4)]) == le32(image, image.count - 4) else { throw DecodeError.badChecksum }
        return image
    }

    static func le32(_ b: [UInt8], _ at: Int) -> UInt32 {
        UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24
    }

    private static let crc32Table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    /// CRC-32 (reflected, initial 0xFFFFFFFF) without the final inversion, as Telink images store it.
    public static func telinkCRC32<S: Sequence>(_ bytes: S) -> UInt32 where S.Element == UInt8 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes { c = crc32Table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c
    }

    /// `Y`: CRC-16 with the reflected polynomial 0xA001 and initial value 0xFFFF (CRC-16/MODBUS).
    public static func crc16<S: Sequence>(_ bytes: S) -> UInt16 where S.Element == UInt8 {
        var t: UInt16 = 0xFFFF
        for q in bytes {
            t ^= UInt16(q)
            for _ in 0..<8 { t = t & 1 != 0 ? (t >> 1) ^ 0xA001 : t >> 1 }
        }
        return t
    }

    // MARK: The original's K0 helper

    /// `K0(hexString)` exactly as the configurator evaluates it. It passes the hex text to JavaScript's
    /// `Number()`, which reads it as a decimal literal: "1234" becomes 1234, "1E84" becomes 1×10⁸⁴ and any
    /// other hex letter gives NaN (both bytes "00"). The end commands carry these bytes, so the port
    /// reproduces them instead of the intended values.
    public static func jsK0(_ text: String) -> (high: UInt8, low: UInt8) {
        guard !text.isEmpty, let a = jsNumber(text) else { return (0, 0) }
        // `a.toString(16)` then `parseInt(t, 16)`: integers come back unchanged, fractions are cut off,
        // and ±Infinity becomes NaN (low = NaN & 255 = 0, and NaN <= 255 is false, so high = 0).
        guard a.isFinite else { return (0, 0) }
        let n = a.rounded(.towardZero)
        let i = toInt32(n)
        let low = UInt8(truncatingIfNeeded: i)
        if n <= 255 { return (0, low) }
        return (UInt8(truncatingIfNeeded: i >> 8), low)
    }

    /// JavaScript `Number(string)` for the texts K0 can receive; nil stands for NaN.
    static func jsNumber(_ s: String) -> Double? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return 0 }
        switch t {
        case "Infinity", "+Infinity": return .infinity
        case "-Infinity": return -.infinity
        default: break
        }
        guard t.range(of: #"^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil else { return nil }
        // A well-formed literal that overflows is ±Infinity in JavaScript.
        return Double(t) ?? (t.hasPrefix("-") ? -.infinity : .infinity)
    }

    /// ECMAScript ToInt32.
    static func toInt32(_ x: Double) -> Int32 {
        guard x.isFinite else { return 0 }
        let m = fmod(x.rounded(.towardZero), 4_294_967_296)
        return Int32(bitPattern: UInt32(m < 0 ? m + 4_294_967_296 : m))
    }

    static func hex(_ n: Int) -> String { String(n, radix: 16, uppercase: true) }

    // MARK: Packets

    /// Every report-5 buffer of one update, each as `V3` builds it: the JS array without its leading
    /// report ID, written into 63 zeroed bytes.
    public struct Plan: Sendable {
        public let kind: Kind
        /// `Ax.value.length`: the image's 16-byte lines.
        public let lines: Int
        /// `wx` (keyboard) or `ux` (receiver).
        public let start: [UInt8]
        public let data: [[UInt8]]
        /// `lx` or `Ix`.
        public let end: [UInt8]

        public var all: [[UInt8]] { [start] + data + [end] }

        /// The percentage `Bx` / `Rx` report after `sent` data packets.
        public func progress(afterSending sent: Int) -> Int {
            guard lines > 0 else { return 100 }
            let v = kind == .keyboard ? Double(sent) / Double(lines) * 100 : Double(sent) / (Double(lines) / 3) * 100
            return min(100, Int(v.rounded(.down)))
        }
    }

    static func v3Buffer(_ q: [UInt8]) -> [UInt8] {
        precondition(q.count - 1 <= 63, "report-5 buffer overflow")
        var out = [UInt8](repeating: 0, count: 63)
        for (i, b) in q.dropFirst().enumerated() { out[i] = b }
        return out
    }

    static func padded(_ q: [UInt8], to n: Int) -> [UInt8] {
        q.count >= n ? q : q + [UInt8](repeating: 0xFF, count: n - q.count)
    }

    /// The 20-byte block records both packers build: block number, 16 data bytes (the last block padded
    /// with 0xFF), CRC-16 little-endian.
    static func blocks(_ image: [UInt8]) -> [[UInt8]] {
        stride(from: 0, to: image.count, by: 16).map { v in
            var p: [UInt8] = [UInt8((v / 16) & 0xFF), UInt8(((v / 16) >> 8) & 0xFF)]
            p += image[v..<min(v + 16, image.count)]
            if v + 16 >= image.count { p = padded(p, to: 18) }
            let c = crc16(p)
            return p + [UInt8(c & 0xFF), UInt8(c >> 8)]
        }
    }

    public static func plan(_ image: [UInt8], kind: Kind) -> Plan {
        precondition(!image.isEmpty && image.count <= maxImageSize)
        let lines = (image.count + 15) / 16
        let count = jsK0(hex(lines - 1)), complement = jsK0(hex(65_535 - lines + 2))
        let records = blocks(image)
        switch kind {
        case .keyboard:
            let start = v3Buffer(padded([0x05, 0x0B, 0x01, 0x09, 0x05, 0x04, 0x52, 0x28, 0x00, 0x01, 0xFF], to: 33))
            let head: [UInt8] = [5, 29, 1, 27, 23, 4, 82, 40, 0]
            let data = records.map { v3Buffer(head + $0 + [0, 0, 0, 0]) }
            let end = v3Buffer(padded([0x05, 0x0F, 0x01, 0x0D, 0x09, 0x04, 0x52, 0x28, 0x00, 0x02, 0xFF,
                                       count.low, count.high, complement.low, complement.high, 0xFF], to: 29))
            return Plan(kind: kind, lines: lines, start: start, data: data, end: end)
        case .receiver:
            let start = v3Buffer(padded([0x05, 0x02, 0x02, 0x00, 0x01, 0xFF], to: 64))
            var data: [[UInt8]] = []
            var pending: [UInt8] = []
            for (i, r) in records.enumerated() {
                pending += r
                if pending.count >= 60 || i == records.count - 1 {
                    let used = UInt8(pending.count)
                    data.append(v3Buffer([5, 2, used, 0] + padded(pending, to: 60).prefix(60)))
                    pending = []
                }
            }
            let end = v3Buffer(padded([0x05, 0x02, 0x06, 0x00, 0x02, 0xFF,
                                       count.low, count.high, complement.low, complement.high], to: 64))
            return Plan(kind: kind, lines: lines, start: start, data: data, end: end)
        }
    }

    // MARK: Report sizes

    public enum FitError: Error, Equatable { case noReport, wouldTruncate }

    /// Sizes a 63-byte `V3` buffer to the device's declared report length. Bytes are dropped only when
    /// they are zero padding; anything else is refused rather than sent cut short.
    public static func fit(_ buffer: [UInt8], reportLength: Int) throws -> [UInt8] {
        guard reportLength > 0 else { throw FitError.noReport }
        if buffer.count <= reportLength { return buffer + [UInt8](repeating: 0, count: reportLength - buffer.count) }
        guard buffer[reportLength...].allSatisfy({ $0 == 0 }) else { throw FitError.wouldTruncate }
        return Array(buffer[..<reportLength])
    }

    /// Length in bytes of output report `reportID` in a HID report descriptor (nil if it has none).
    public static func outputReportLength(descriptor: [UInt8], reportID: UInt8) -> Int? {
        var size = 0, count = 0, id: UInt8 = 0
        var stack: [(Int, Int, UInt8)] = []
        var bits: [UInt8: Int] = [:]
        var i = 0
        while i < descriptor.count {
            let prefix = descriptor[i]
            if prefix == 0xFE {  // long item: bDataSize, bLongItemTag, data
                guard i + 1 < descriptor.count else { break }
                i += 3 + Int(descriptor[i + 1])
                continue
            }
            let n = [0, 1, 2, 4][Int(prefix & 3)]
            guard i + n < descriptor.count else { break }
            var value = 0
            for k in 0..<n { value |= Int(descriptor[i + 1 + k]) << (8 * k) }
            switch prefix & 0xFC {
            case 0x74: size = value                       // Report Size
            case 0x94: count = value                      // Report Count
            case 0x84: id = UInt8(truncatingIfNeeded: value)  // Report ID
            case 0xA4: stack.append((size, count, id))    // Push
            case 0xB4: if let s = stack.popLast() { (size, count, id) = s }  // Pop
            case 0x90: bits[id, default: 0] += size * count  // Output
            default: break
            }
            i += 1 + n
        }
        return bits[reportID].map { ($0 + 7) / 8 }
    }
}
