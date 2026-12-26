@testable import EndorfyCore
import XCTest

final class ProtocolTests: XCTestCase {
    func testReadPacketFraming() {
        let chunk = ThockProtocol.plan(total: 64, page: 0, link: .wired)[0]
        let pkt = ThockProtocol.readPacket(cmd: .readFunc, chunk: chunk, link: .wired)
        XCTAssertEqual(pkt.count, 63)
        XCTAssertEqual(Array(pkt.prefix(7)), [0x00, 0x00, 0x05, 56, 0x00, 0x00, 0x00])
        XCTAssertTrue(pkt.dropFirst(7).allSatisfy { $0 == 0 })
    }

    func testChunkPlanWiredPage1() {
        let plan = ThockProtocol.plan(total: 384, page: 1, link: .wired)
        XCTAssertEqual(plan.count, 7)
        XCTAssertEqual(plan.first?.offset, 384)
        XCTAssertEqual(plan.last?.offset, 384 + 6 * 56)
        XCTAssertEqual(plan.last?.length, 384 - 6 * 56)
        XCTAssertEqual(plan.map(\.length).reduce(0, +), 384)
    }

    func testChunkPlanDongle() {
        let plan = ThockProtocol.plan(total: 64, page: 0, link: .dongle)
        XCTAssertEqual(plan.map(\.length), [24, 24, 16])
        XCTAssertEqual(ThockProtocol.readPacket(cmd: .readFunc, chunk: plan[0], link: .dongle).count, 31)
    }

    func testFixedPackets() {
        XCTAssertEqual(Array(ThockProtocol.fixedPacket(.begin, link: .wired).prefix(7)), [0, 0, 0x01, 24, 0, 0, 0])
        XCTAssertEqual(Array(ThockProtocol.fixedPacket(.battery, link: .wired).prefix(7)), [0, 0, 0x1A, 6, 0, 0, 0])
        XCTAssertEqual(Array(ThockProtocol.fixedPacket(.firmwareVersion, link: .wired).prefix(7)), [0, 0, 0xB3, 0, 0, 0, 0])
    }

    func testReplyValidationMatchesDevice() {
        // Battery reply captured from the K90 over cable (report ID stripped).
        let battery: [UInt8] = [0x00, 0x00, 0x1A, 0x06, 0x00, 0x00, 0x00, 0x5B, 0x01]
        XCTAssertTrue(ThockProtocol.isValidReply(battery, cmd: 0x1A))
        XCTAssertEqual(battery[7], 91)
        // Version and Fn-layer replies over cable carry FF in byte 6; `Te` ignores that byte.
        let version: [UInt8] = [0x00, 0x00, 0xB3, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00]
        XCTAssertTrue(ThockProtocol.isValidReply(version, cmd: 0xB3))
        XCTAssertEqual(ThockProtocol.versionString(version), "V0.0.0.0")
        let fnChunk: [UInt8] = [0x00, 0x00, 0x26, 0x38, 0x00, 0x00, 0xFF] + [UInt8](repeating: 0, count: 56)
        XCTAssertTrue(ThockProtocol.isValidReply(fnChunk, cmd: 0x26))
        XCTAssertEqual(ThockProtocol.payload(of: fnChunk).count, 56)
        XCTAssertFalse(ThockProtocol.isValidReply(battery, cmd: 0x1B))
        XCTAssertFalse(ThockProtocol.isValidReply([0x00, 0x00, 0x1A, 0x06, 0x00, 0x00], cmd: 0x1A))
    }

    func testPayloadExtraction() {
        let reply: [UInt8] = [0, 0, 0x05, 3, 0, 0, 0, 0xAA, 0xBB, 0xCC, 0xDD]
        XCTAssertEqual(ThockProtocol.payload(of: reply), [0xAA, 0xBB, 0xCC])
    }

    func testVersionString() {
        XCTAssertEqual(ThockProtocol.versionString([0, 0, 0xB3, 0, 0, 0, 0, 0x16, 0x01]), "V0.1.1.6")
        XCTAssertEqual(ThockProtocol.versionString([0, 0, 0x29, 0, 0, 0, 0, 0x03, 0x01]), "V0.1.0.3")
    }

    func testWritePacketCarriesSlice() {
        let data = (0..<64).map { UInt8($0) }
        let plan = ThockProtocol.plan(total: 64, page: 0, link: .wired)
        let second = ThockProtocol.writePacket(cmd: .writeFunc, chunk: plan[1], data: data, link: .wired)
        XCTAssertEqual(Array(second.prefix(7)), [0, 0, 0x06, 8, 56, 0, 0])
        XCTAssertEqual(Array(second[7..<15]), Array(data[56..<64]))
    }

    func testFirmwareCommandsAreNotAllowed() {
        XCTAssertFalse(ThockProtocol.allowedCommands.contains(0xEE))
        XCTAssertFalse(ThockProtocol.allowedCommands.contains(0x1C))
        XCTAssertFalse(ThockProtocol.allowedCommands.contains(0x30))
    }
}

final class MacroTests: XCTestCase {
    let keys = [
        MacroKeyDef(code: "KeyA", key: "a", hidCode: "04", keyName: "A"),
        MacroKeyDef(code: "ShiftLeft", key: "Shift", hidCode: "02", keyName: "L-Shift"),
        MacroKeyDef(code: "Digit1", key: "1", hidCode: "1E", keyName: "1"),
    ]
    let mouse = [MacroMouseDef(button: 0, hidCode: "01", keyName: "Mouse-L", icon: nil)]

    /// Expected bytes produced by the configurator's own `_r` function for the same events.
    func testEventEncodingMatchesConfigurator() {
        let events = [
            MacroKeyEvent(id: 0, key: "A", type: "down", delay: 120),
            MacroKeyEvent(id: 1, key: "A", type: "up", delay: 300),
            MacroKeyEvent(id: 2, key: "L-Shift", type: "down", delay: 10),
            MacroKeyEvent(id: 3, key: "Mouse-L", type: "up", delay: 10),
        ]
        XCTAssertEqual(MacroCodec.encode(events, keys: keys, mouse: mouse),
                       ["78", "00", "8A", "04", "2C", "01", "0A", "04", "0A", "00", "89", "02", "0A", "00", "01", "01"])
    }

    /// Expected bytes produced by the configurator's own `s9` function.
    func testBlobMatchesConfigurator() {
        var m1 = Macro(id: 0, name: "M1"); m1.macroData = ["78", "00", "8A", "04", "2C", "01", "0A", "04"]
        let m2 = Macro(id: 1, name: "M2")
        var m3 = Macro(id: 2, name: "M3"); m3.macroData = ["0A", "00", "81", "01"]
        let expected = ["aa", "55", "4E", "00", "03", "00", "00", "00", "00", "00", "00", "00", "00", "00", "00", "00",
                        "16", "00", "22", "00", "26", "00", "02", "00", "00", "00", "78", "00", "8A", "04", "2C", "01",
                        "0A", "04", "00", "00", "00", "00", "01", "00", "00", "00", "0A", "00", "81", "01"]
        XCTAssertEqual(MacroCodec.blob([m1, m2, m3]), Hex.bytes(expected))
    }

    func testMacroKeyCode() {
        XCTAssertEqual(MacroCodec.keyCode(index: 0, mode: 3), "70 00 03")
        XCTAssertEqual(MacroCodec.keyCode(index: 15, mode: 0), "70 0F 00")
    }

    func testTextExpansionWrapsShift() {
        let ev = MacroCodec.expandText("A!", keys: keys, delay: 10, startID: 0)
        XCTAssertEqual(ev.map(\.key), ["L-Shift", "A", "A", "L-Shift", "L-Shift", "1", "1", "L-Shift"])
        XCTAssertEqual(ev.map(\.type), ["down", "down", "up", "up", "down", "down", "up", "up"])
    }
}

final class ConfigFileTests: XCTestCase {
    /// Produced by crypto-js 4: AES.encrypt('{"hello":"ENDORFY","n":[1,2,3]}', "ENDORFYWebHub").toString()
    func testDecryptsCryptoJSOutput() throws {
        let text = try CryptoJSAES.decrypt("U2FsdGVkX18DnfAW8y7pgXikJlreEzlnGfqSuzrzgNdbVvY+osdoq+o2S84GHWXe")
        XCTAssertEqual(text, #"{"hello":"ENDORFY","n":[1,2,3]}"#)
    }

    func testRoundTripWithFixedSalt() throws {
        let enc = try CryptoJSAES.encrypt("test", salt: Data([1, 2, 3, 4, 5, 6, 7, 8]))
        XCTAssertTrue(enc.hasPrefix("U2FsdGVkX18"))
        XCTAssertEqual(try CryptoJSAES.decrypt(enc), "test")
    }

    func testExportImportRoundTrip() throws {
        let p = DeviceProfile(fileID: 5, name: "x", funcInformationInfo: ["00", "01"], keyColorInformation: ["FF"],
                              basicDeviceInfo: ["20"], macMatrixInformation: ["20"], fn1MatrixInformation: ["00"],
                              fn2MatrixInformation: ["00"], macroInfo: Macro.defaults(count: 2))
        let cfg = ExportedConfig(id: "14136196197", deviceType: 1, profile: p)
        let back = try ConfigFileCodec.import(ConfigFileCodec.export(cfg))
        XCTAssertEqual(back, cfg)
    }

    func testImportAcceptsNumericID() throws {
        let json = #"{"id":14136196197,"deviceType":1,"funcInformationInfo":[],"keyColorInformation":[],"basicDeviceInfo":[],"macMatrixInformation":[],"fn1MatrixInformation":[],"fn2MatrixInformation":[]}"#
        let cfg = try JSONDecoder().decode(ExportedConfig.self, from: Data(json.utf8))
        XCTAssertEqual(cfg.id, "14136196197")
        XCTAssertEqual(cfg.macroInfo, [])
    }
}
