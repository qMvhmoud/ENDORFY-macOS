import Foundation

/// Wire protocol of the ENDORFY Thock V2 configuration interface (usage page 0xFF1C, report ID 4).
/// See docs/PROTOCOL.md for the full description and where each rule came from.
public enum ThockProtocol {
    public static let vendorID = 0x3738
    public static let usagePage = 0xFF1C
    public static let usage = 0x92
    public static let reportID: UInt8 = 4

    public enum Command: UInt8 {
        case begin = 0x01
        case end = 0x02
        case readBasic = 0x03
        case readFunc = 0x05
        case writeFunc = 0x06
        case readDefaultMatrix = 0x07
        case readMatrix = 0x08
        case writeMatrix = 0x09
        case readKeyColors = 0x0A
        case writeKeyColors = 0x0B
        case factoryReset = 0x0D
        case writeMacros = 0x15
        case battery = 0x1A
        case readDefaultLight = 0x1B
        case readFnMatrix = 0x26
        case writeFnMatrix = 0x27
        case receiverVersion = 0x29
        case online = 0xAA
        case firmwareVersion = 0xB3
    }

    /// The commands this app may ever send. Firmware-update commands are deliberately absent.
    public static let allowedCommands: Set<UInt8> = Set([
        Command.begin, .end, .readBasic, .readFunc, .writeFunc, .readDefaultMatrix, .readMatrix,
        .writeMatrix, .readKeyColors, .writeKeyColors, .factoryReset, .writeMacros, .battery,
        .readDefaultLight, .readFnMatrix, .writeFnMatrix, .receiverVersion, .online, .firmwareVersion,
    ].map(\.rawValue))

    public enum Link: Int, Codable, Sendable {
        case wired = 1
        case dongle = 2

        /// Bytes of table data carried by one packet.
        public var chunk: Int { self == .wired ? 56 : 24 }
        /// Report payload length without the report ID.
        public var packetLength: Int { self == .wired ? 63 : 31 }
    }

    /// Fixed-command bodies, from the configurator's `$7` table.
    public static func fixedBody(_ cmd: Command) -> [UInt8] {
        switch cmd {
        case .begin: return [0x01, 24, 0, 0, 0]
        case .end: return [0x02, 24, 0, 0, 0]
        case .factoryReset: return [0x0D, 24, 0, 0, 0]
        case .battery: return [0x1A, 6, 0, 0, 0]
        default: return [cmd.rawValue, 0, 0, 0, 0]
        }
    }

    /// Builds one output report payload (without the report ID), zero padded.
    public static func packet(_ body: [UInt8], link: Link) -> [UInt8] {
        precondition(body.count >= 3 && allowedCommands.contains(body[2]), "command not allowed")
        var out = [UInt8](repeating: 0, count: link.packetLength)
        for (i, b) in body.prefix(link.packetLength).enumerated() { out[i] = b }
        return out
    }

    public static func fixedPacket(_ cmd: Command, link: Link) -> [UInt8] {
        packet([0, 0] + fixedBody(cmd), link: link)
    }

    /// A reply is accepted when it is at least 7 bytes and echoes the command in byte 2 (validator `Te`).
    /// The configurator's callers also pass byte0/byte1/byte6 options, but `Te` never reads them; the K90
    /// firmware sets byte 6 to FF in its 0x26 and 0xB3 replies, so checking it would reject real data.
    public static func isValidReply(_ data: [UInt8], cmd: UInt8) -> Bool {
        data.count >= 7 && data[2] == cmd
    }

    public static func payload(of data: [UInt8]) -> [UInt8] {
        guard data.count >= 7 else { return [] }
        let len = Int(data[3])
        return Array(data[7..<min(data.count, 7 + len)])
    }

    public struct Chunk: Equatable, Sendable {
        public let offset: Int
        public let length: Int
        public let range: Range<Int>
    }

    /// Splits a table transfer into packets (`_9`): offset = i*chunk + page*total.
    public static func plan(total: Int, page: Int, link: Link) -> [Chunk] {
        guard total > 0 else { return [] }
        let size = link.chunk
        let count = (total + size - 1) / size
        return (0..<count).map { i in
            let start = i * size
            let len = min(size, total - start)
            return Chunk(offset: start + page * total, length: len, range: start..<(start + len))
        }
    }

    public static func readPacket(cmd: Command, chunk: Chunk, link: Link) -> [UInt8] {
        packet([0, 0, cmd.rawValue, UInt8(chunk.length), UInt8(chunk.offset & 0xFF), UInt8((chunk.offset >> 8) & 0xFF), 0], link: link)
    }

    public static func writePacket(cmd: Command, chunk: Chunk, data: [UInt8], link: Link) -> [UInt8] {
        let slice = Array(data[chunk.range])
        return packet([0, 0, cmd.rawValue, UInt8(chunk.length), UInt8(chunk.offset & 0xFF), UInt8((chunk.offset >> 8) & 0xFF), 0] + slice, link: link)
    }

    /// "V" + hex(hi) + hex(lo) with every digit separated by dots: 0x01,0x16 → "V0.1.1.6".
    public static func versionString(_ data: [UInt8]) -> String {
        guard data.count > 8 else { return "" }
        let digits = String(format: "%02x%02x", data[8], data[7])
        return "V" + digits.map(String.init).joined(separator: ".")
    }
}

/// Field offsets of the 64-byte functional area (command 05/06).
public enum FuncField {
    public static let profile = 0
    public static let lightMode = 1
    public static let brightness = 2
    public static let speed = 3
    public static let direction = 4
    public static let multicolor = 5
    public static let red = 6
    public static let green = 7
    public static let blue = 8
    public static let preset = 18
    public static let swapWASD = 19
    public static let sixKeyRollover = 20
    public static let winLock = 21
    public static let pollingRate = 22
    public static let macMode = 27
    public static let key1ToF1 = 28
    public static let altRToArrow = 29
    public static let keyYToPrint = 30
}

public enum Hex {
    public static func strings(_ bytes: [UInt8]) -> [String] { bytes.map { String(format: "%02X", $0) } }
    public static func bytes(_ strings: [String]) -> [UInt8] { strings.map { UInt8($0, radix: 16) ?? 0 } }
    public static func byte(_ s: String) -> UInt8 { UInt8(s, radix: 16) ?? 0 }
}
