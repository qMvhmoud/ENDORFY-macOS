import CryptoKit
import EndorfyCore
import Foundation
import XCTest

/// Expected values come from the original configurator's own functions (K0, Y, wx/Bx/lx, ux/Rx/Ix and V3's
/// buffer construction), extracted verbatim from DriveGather-dMTBMG75.js and run in Node.
final class FirmwareTests: XCTestCase {
    /// Report descriptors of the K90's configuration interface, wired (PID 196) and through the receiver (197).
    static let wiredDescriptor = "05010906a101850105071904297015002501750195788102c005010980a101850205011981298315002501950375018102950175058101c0050c0901a1018503150026ff1f19002aff1f751095018100c0061cff0992a101850419002aff00150026ff007508953f910019002aff008100c005010900a1018505150026ff00750895200901810209029102c005010902a10185060901a1000509190129051500250195057501810295017503810105010930093116008026ff7f75109502810609381581257f750895018106050c0a38021581257f750895018106c0c0"
    static let receiverDescriptor = "05010906a101850105071904297015002501750195788102c005010980a101850205011981298315002501950375018102950175058101c0050c0901a1018503150026ff1f19002aff1f751095018100c0061cff0992a101850419002aff00150026ff007508953f910019002aff008100c006efff0900a1018505150026ff00953f75080901810209029102c005010902a10185060901a1000509190129051500250195057501810295017503810105010930093116008026ff7f75109502810609381581257f750895018106050c0a38021581257f750895018106c0c0"

    static func bytes(_ hex: String) -> [UInt8] {
        var out: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            out.append(UInt8(hex[i..<j], radix: 16)!)
            i = j
        }
        return out
    }

    /// The oracle's output format: one 63-byte buffer per line, lowercase hex.
    static func digest(_ plan: ThockFirmware.Plan) -> String {
        let text = plan.all.map { $0.map { String(format: "%02x", $0) }.joined() + "\n" }.joined()
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func synthetic(_ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: $0 * 7 + 3) } }

    func testK0MatchesJavaScript() {
        let cases: [(String, UInt8, UInt8)] = [
            ("1E84", 0x00, 0x00), ("E17C", 0x00, 0x00), ("1234", 0x04, 0xD2), ("FF", 0x00, 0x00), ("100", 0x00, 0x64),
            ("1E10", 0xE4, 0x00), ("5B4", 0x00, 0x00), ("1E5", 0x86, 0xA0), ("9E99", 0x00, 0x00), ("0", 0x00, 0x00),
            ("1E", 0x00, 0x00), ("2E3", 0x07, 0xD0), ("10E2", 0x03, 0xE8),
        ]
        for (text, high, low) in cases {
            let r = ThockFirmware.jsK0(text)
            XCTAssertEqual([r.high, r.low], [high, low], text)
        }
    }

    func testBlockCRCIsModbus() {
        XCTAssertEqual(ThockFirmware.crc16(Array("123456789".utf8)), 0x4B37)
    }

    func testKeyboardPlansMatchOriginal() {
        let expected: [Int: String] = [
            301: "19dd06bc8f37969a8ca8576157467a3a48f85d77eba826d20818ba50c522873b",
            74571: "40e87d4f8bd701f3ca036e86ac05668e9034105f6b42d566228cfbdb6d709cfc",
            74576: "a001e0e0400298271b06d12e00ea7bb91a901e4cb5f424c5821b099575269a6f",
            124996: "b922b7ee558b7a85fbfc35b1511bb52bd458f44468926bc0322e0a1f7698dba0",
            401408: "5f9f0e68f272ca665e51a428da9a0e0fdd195802708c685777c0a7498294f0a9",
            419447: "bfe926d396f4bd9b9ee33b62f611e93baeb0192283c5ea3b1ed2e998d2b2e806",
        ]
        for (n, hash) in expected {
            XCTAssertEqual(Self.digest(ThockFirmware.plan(Self.synthetic(n), kind: .keyboard)), hash, "keyboard \(n)")
        }
    }

    func testReceiverPlansMatchOriginal() {
        let expected: [Int: String] = [
            1: "baa96a3be5a5ed236fdbb2bb7d786a7c1696f3763194140e6c0e61dbc3108407",
            16: "34ceeb12ddc95017ee48e7972c599d00dc6cd9deec31dfb957dca9d5c411d516",
            33: "852adb93fcd68116de3657b639ecb4b79480c4411b97cc6e66d55faff4a367b6",
            48: "2b74f6390d66ead7420b7e0468d70c2bbbf9deee2378166d5c58edb94a393056",
            23236: "61ac12f728d375d18db899f2719b2746037f89ddf80837a113dba016a3a65e15",
            74571: "72b775510dee86fe2594ec6f940c9f7132abfe888ab94d5d5156dfb2f18d938c",
        ]
        for (n, hash) in expected {
            XCTAssertEqual(Self.digest(ThockFirmware.plan(Self.synthetic(n), kind: .receiver)), hash, "receiver \(n)")
        }
    }

    /// The official K90 files, when a path is given (they are not stored in the repository).
    func testOfficialK90FilesWhenPresent() throws {
        let env = ProcessInfo.processInfo.environment
        let files: [(String?, ThockFirmware.Kind, String)] = [
            (env["ENDORFY_FW_KEYBOARD"], .keyboard, "56c8a8358b63ef8148d81bfd947f9e7b8e08957575882b01ae88d29234886df1"),
            (env["ENDORFY_FW_RECEIVER"], .receiver, "460f87b2e11164aff301c7429a23e2a60bc609e765215371a3e96d3b040b476c"),
        ]
        var ran = false
        for case let (path?, kind, hash) in files {
            let image = try ThockFirmware.decode(Array(try Data(contentsOf: URL(fileURLWithPath: path))))
            XCTAssertEqual(Self.digest(ThockFirmware.plan(image, kind: kind)), hash, path)
            ran = true
        }
        if !ran { throw XCTSkip("set ENDORFY_FW_KEYBOARD / ENDORFY_FW_RECEIVER to the downloaded files") }
    }

    func testProgressMatchesOriginal() {
        let kb = ThockFirmware.plan(Self.synthetic(124996), kind: .keyboard)
        XCTAssertEqual(kb.lines, 7813)
        XCTAssertEqual(kb.data.count, 7813)
        XCTAssertEqual(kb.progress(afterSending: 78), 0)
        XCTAssertEqual(kb.progress(afterSending: 79), 1)
        XCTAssertEqual(kb.progress(afterSending: 7813), 100)
        let rx = ThockFirmware.plan(Self.synthetic(23236), kind: .receiver)
        XCTAssertEqual(rx.lines, 1453)
        XCTAssertEqual(rx.data.count, 485)
        XCTAssertEqual(rx.progress(afterSending: 485), 100)
    }

    /// A fake image laid out like a Telink binary, encoded the way the downloads are.
    static func encodedImage(size: Int = 4096) -> (file: [UInt8], image: [UInt8]) {
        var image = synthetic(size)
        image.replaceSubrange(8..<12, with: Array("KNLT".utf8))
        for k in 0..<4 { image[0x18 + k] = UInt8(truncatingIfNeeded: size >> (8 * k)) }
        let crc = ThockFirmware.telinkCRC32(image[0..<(size - 4)])
        for k in 0..<4 { image[size - 4 + k] = UInt8(truncatingIfNeeded: crc >> (8 * k)) }
        let body = image.enumerated().map { $0.element ^ ThockFirmware.xorKey[$0.offset % 64] }
        return (ThockFirmware.fileMagic + body, image)
    }

    func testDecodeAcceptsValidImage() throws {
        let (file, image) = Self.encodedImage()
        XCTAssertEqual(try ThockFirmware.decode(file), image)
    }

    func testDecodeRejectsDamagedFiles() {
        let (file, _) = Self.encodedImage()
        var badHeader = file; badHeader[0] = 0
        XCTAssertThrowsError(try ThockFirmware.decode(badHeader)) { XCTAssertEqual($0 as? ThockFirmware.DecodeError, .notFirmware) }
        var flipped = file; flipped[2000] ^= 1
        XCTAssertThrowsError(try ThockFirmware.decode(flipped)) { XCTAssertEqual($0 as? ThockFirmware.DecodeError, .badChecksum) }
        XCTAssertThrowsError(try ThockFirmware.decode(Array(file.dropLast(16)))) { XCTAssertEqual($0 as? ThockFirmware.DecodeError, .badSize) }
        var wrongKey = file; wrongKey[8 + 8] ^= 0xFF
        XCTAssertThrowsError(try ThockFirmware.decode(wrongKey)) { XCTAssertEqual($0 as? ThockFirmware.DecodeError, .badSignature) }
        XCTAssertThrowsError(try ThockFirmware.decode(Array("<html>not found</html>".utf8)))
    }

    func testReportLengthsFromDescriptors() {
        let wired = Self.bytes(Self.wiredDescriptor), receiver = Self.bytes(Self.receiverDescriptor)
        XCTAssertEqual(ThockFirmware.outputReportLength(descriptor: wired, reportID: 4), 63)
        XCTAssertEqual(ThockFirmware.outputReportLength(descriptor: wired, reportID: 5), 32)
        XCTAssertEqual(ThockFirmware.outputReportLength(descriptor: receiver, reportID: 4), 63)
        XCTAssertEqual(ThockFirmware.outputReportLength(descriptor: receiver, reportID: 5), 63)
        XCTAssertNil(ThockFirmware.outputReportLength(descriptor: wired, reportID: 9))
    }

    /// Every keyboard packet fits the wired 32-byte report with only zero padding dropped.
    func testPacketsFitDeviceReports() throws {
        let kb = ThockFirmware.plan(Self.synthetic(124996), kind: .keyboard)
        for p in kb.all { XCTAssertEqual(try ThockFirmware.fit(p, reportLength: 32), Array(p.prefix(32))) }
        let rx = ThockFirmware.plan(Self.synthetic(23236), kind: .receiver)
        for p in rx.all { XCTAssertEqual(try ThockFirmware.fit(p, reportLength: 63), p) }
        XCTAssertThrowsError(try ThockFirmware.fit(rx.start, reportLength: 32)) { XCTAssertEqual($0 as? ThockFirmware.FitError, .wouldTruncate) }
    }

    func testToolListMatchesConfigurator() {
        XCTAssertEqual(ThockFirmware.tools.count, 13)
        XCTAssertEqual(ThockFirmware.tools(forPID: 196, vendorID: 0x3738).map(\.labelKey), ["firmwareTools.tool7"])
        XCTAssertEqual(ThockFirmware.tools(forPID: 197, vendorID: 0x3738).first?.url.absoluteString,
                       "https://software.endorfy.com/thock-v2/firmware/K90-US/dongle_encrypt.bin")
        XCTAssertFalse(ThockFirmware.tools(forPID: 248, vendorID: 0x3738)[0].isSupported)
        XCTAssertTrue(ThockFirmware.tools(forPID: 196, vendorID: 0x1234).isEmpty)
    }
}
