import CommonCrypto
import CryptoKit
import Foundation

/// A stored configuration (one entry of the IndexedDB `profiles` array). fileID 0 is "Onboard Config 1".
public struct DeviceProfile: Codable, Equatable, Identifiable, Sendable {
    public var fileID: Int
    public var name: String
    public var createConfigFile: Bool?
    public var funcInformationInfo: [String]
    public var keyColorInformation: [String]
    public var basicDeviceInfo: [String]
    public var macMatrixInformation: [String]
    public var fn1MatrixInformation: [String]
    public var fn2MatrixInformation: [String]
    public var macroInfo: [Macro]

    public var id: Int { fileID }

    public init(fileID: Int, name: String, funcInformationInfo: [String], keyColorInformation: [String],
                basicDeviceInfo: [String], macMatrixInformation: [String], fn1MatrixInformation: [String],
                fn2MatrixInformation: [String], macroInfo: [Macro]) {
        self.fileID = fileID
        self.name = name
        self.funcInformationInfo = funcInformationInfo
        self.keyColorInformation = keyColorInformation
        self.basicDeviceInfo = basicDeviceInfo
        self.macMatrixInformation = macMatrixInformation
        self.fn1MatrixInformation = fn1MatrixInformation
        self.fn2MatrixInformation = fn2MatrixInformation
        self.macroInfo = macroInfo
    }
}

/// Body of an exported `.ENDORFY` file.
public struct ExportedConfig: Codable, Equatable, Sendable {
    public var id: String
    public var deviceType: Int
    public var funcInformationInfo: [String]
    public var keyColorInformation: [String]
    public var basicDeviceInfo: [String]
    public var macMatrixInformation: [String]
    public var fn1MatrixInformation: [String]
    public var fn2MatrixInformation: [String]
    public var macroInfo: [Macro]

    public init(id: String, deviceType: Int, profile: DeviceProfile) {
        self.id = id
        self.deviceType = deviceType
        funcInformationInfo = profile.funcInformationInfo
        keyColorInformation = profile.keyColorInformation
        basicDeviceInfo = profile.basicDeviceInfo
        macMatrixInformation = profile.macMatrixInformation
        fn1MatrixInformation = profile.fn1MatrixInformation
        fn2MatrixInformation = profile.fn2MatrixInformation
        macroInfo = profile.macroInfo
    }

    enum CodingKeys: String, CodingKey {
        case id, deviceType, funcInformationInfo, keyColorInformation, basicDeviceInfo, macMatrixInformation,
             fn1MatrixInformation, fn2MatrixInformation, macroInfo
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // The web app writes the id from `ids.join("")`, which may arrive as a string or a number.
        if let s = try? c.decode(String.self, forKey: .id) { id = s } else { id = String(try c.decode(Int64.self, forKey: .id)) }
        deviceType = try c.decode(Int.self, forKey: .deviceType)
        funcInformationInfo = try c.decode([String].self, forKey: .funcInformationInfo)
        keyColorInformation = try c.decode([String].self, forKey: .keyColorInformation)
        basicDeviceInfo = try c.decode([String].self, forKey: .basicDeviceInfo)
        macMatrixInformation = try c.decode([String].self, forKey: .macMatrixInformation)
        fn1MatrixInformation = try c.decode([String].self, forKey: .fn1MatrixInformation)
        fn2MatrixInformation = try c.decode([String].self, forKey: .fn2MatrixInformation)
        macroInfo = (try? c.decode([Macro].self, forKey: .macroInfo)) ?? []
    }
}

/// CryptoJS-compatible `AES.encrypt(text, passphrase)`: OpenSSL "Salted__" format, EVP_BytesToKey (MD5),
/// AES-256-CBC with PKCS#7 padding, base64 text.
public enum CryptoJSAES {
    public static let configPassphrase = "ENDORFYWebHub"

    public enum Failure: Error { case badInput, cryptFailed }

    static func evpBytesToKey(password: Data, salt: Data, keyLength: Int = 32, ivLength: Int = 16) -> (Data, Data) {
        var derived = Data()
        var block = Data()
        while derived.count < keyLength + ivLength {
            block = Data(Insecure.MD5.hash(data: block + password + salt))
            derived += block
        }
        return (derived.prefix(keyLength), derived.subdata(in: keyLength..<(keyLength + ivLength)))
    }

    static func crypt(_ op: CCOperation, data: Data, key: Data, iv: Data) throws -> Data {
        var out = Data(count: data.count + kCCBlockSizeAES128)
        var moved = 0
        let outCapacity = out.count
        let status = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { inPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(op, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                keyPtr.baseAddress, key.count, ivPtr.baseAddress,
                                inPtr.baseAddress, data.count, outPtr.baseAddress, outCapacity, &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { throw Failure.cryptFailed }
        return out.prefix(moved)
    }

    public static func encrypt(_ plaintext: String, passphrase: String = configPassphrase, salt: Data? = nil) throws -> String {
        var saltBytes = salt ?? Data((0..<8).map { _ in UInt8.random(in: 0...255) })
        if saltBytes.count != 8 { saltBytes = saltBytes.prefix(8) }
        let (key, iv) = evpBytesToKey(password: Data(passphrase.utf8), salt: saltBytes)
        let ct = try crypt(CCOperation(kCCEncrypt), data: Data(plaintext.utf8), key: key, iv: iv)
        return (Data("Salted__".utf8) + saltBytes + ct).base64EncodedString()
    }

    public static func decrypt(_ base64: String, passphrase: String = configPassphrase) throws -> String {
        let cleaned = base64.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let raw = Data(base64Encoded: cleaned), raw.count > 16, raw.prefix(8) == Data("Salted__".utf8) else { throw Failure.badInput }
        let salt = raw.subdata(in: 8..<16)
        let (key, iv) = evpBytesToKey(password: Data(passphrase.utf8), salt: salt)
        let pt = try crypt(CCOperation(kCCDecrypt), data: raw.subdata(in: 16..<raw.count), key: key, iv: iv)
        guard let s = String(data: pt, encoding: .utf8) else { throw Failure.badInput }
        return s
    }
}

public enum ConfigFileCodec {
    public static let fileExtension = "ENDORFY"

    /// File bytes as the web app writes them: the CryptoJS base64 string as plain text.
    public static func export(_ config: ExportedConfig) throws -> Data {
        let json = try JSONEncoder().encode(config)
        let text = try CryptoJSAES.encrypt(String(decoding: json, as: UTF8.self))
        return Data(text.utf8)
    }

    public static func `import`(_ data: Data) throws -> ExportedConfig {
        let text = String(decoding: data, as: UTF8.self)
        let json = try CryptoJSAES.decrypt(text)
        return try JSONDecoder().decode(ExportedConfig.self, from: Data(json.utf8))
    }
}
