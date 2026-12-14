import Foundation
import CryptoKit
import CommonCrypto
import Security

enum Crypto {
    static func md5Hex(_ value: String) -> String {
        Insecure.MD5.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ value: String) -> String {
        sha256Hex(Data(value.utf8))
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func randomHex(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func randomBase64(byteCount: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        _ = SecRandomCopyBytes(kSecRandomDefault, byteCount, &bytes)
        return Data(bytes).base64EncodedString()
    }

    static func aesEncryptCBC(_ plaintext: String, key: String) throws -> String {
        let data = Data(plaintext.utf8)
        let keyData = Data(key.utf8)
        var output = Data(count: data.count + kCCBlockSizeAES128)
        var outputLength = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            data.withUnsafeBytes { dataBytes in
                keyData.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress,
                        keyData.count,
                        keyBytes.baseAddress,
                        dataBytes.baseAddress,
                        data.count,
                        outputBytes.baseAddress,
                        outputBytes.count,
                        &outputLength
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw AppError.generic("加密失败") }
        output.removeSubrange(outputLength..<output.count)
        return output.base64EncodedString()
    }

    static func aesDecryptCBC(_ base64: String, key: String) throws -> String {
        guard let data = Data(base64Encoded: base64) else { throw AppError.generic("解密失败") }
        let keyData = Data(key.utf8)
        var output = Data(count: data.count + kCCBlockSizeAES128)
        var outputLength = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            data.withUnsafeBytes { dataBytes in
                keyData.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress,
                        keyData.count,
                        keyBytes.baseAddress,
                        dataBytes.baseAddress,
                        data.count,
                        outputBytes.baseAddress,
                        outputBytes.count,
                        &outputLength
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw AppError.generic("解密失败") }
        output.removeSubrange(outputLength..<output.count)
        guard let string = String(data: output, encoding: .utf8) else {
            throw AppError.generic("解密失败")
        }
        return string
    }

    static func aesECBEncrypt(_ plaintext: String, key: String) throws -> String {
        let data = Data(plaintext.utf8)
        let keyData = Data(key.utf8)
        var output = Data(count: data.count + kCCBlockSizeAES128)
        var outputLength = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            data.withUnsafeBytes { dataBytes in
                keyData.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(kCCEncrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        keyBytes.baseAddress,
                        keyData.count,
                        nil,
                        dataBytes.baseAddress,
                        data.count,
                        outputBytes.baseAddress,
                        outputBytes.count,
                        &outputLength
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw AppError.generic("加密失败") }
        output.removeSubrange(outputLength..<output.count)
        return output.base64EncodedString()
    }

    static func desDecryptECB(_ hex: String, key: String) throws -> String {
        guard let data = Data(hexString: hex) else { throw AppError.generic("解密失败") }
        let keyData = Data(key.utf8)
        var output = Data(count: data.count + kCCBlockSizeDES)
        var outputLength = 0
        let status = output.withUnsafeMutableBytes { outputBytes in
            data.withUnsafeBytes { dataBytes in
                keyData.withUnsafeBytes { keyBytes in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmDES),
                        CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        keyBytes.baseAddress,
                        keyData.count,
                        nil,
                        dataBytes.baseAddress,
                        data.count,
                        outputBytes.baseAddress,
                        outputBytes.count,
                        &outputLength
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw AppError.generic("解密失败") }
        output.removeSubrange(outputLength..<output.count)
        guard let string = String(data: output, encoding: .utf8) else {
            throw AppError.generic("解密失败")
        }
        return string
    }

    static func rsaEncryptPKCS1(_ plaintext: Data, publicKeyBase64: String) throws -> Data {
        guard let keyData = Data(base64Encoded: publicKeyBase64),
              let pkcs1 = pkcs1PublicKey(fromSPKI: keyData) else {
            throw AppError.generic("设备信息公钥无效")
        }
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
            kSecAttrKeySizeInBits as String: 1024
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(
            pkcs1 as CFData,
            attributes as CFDictionary,
            &error
        ) else {
            throw AppError.generic("设备信息公钥无效")
        }
        var output = Data()
        let blockSize = 117
        var offset = 0
        while offset < plaintext.count {
            let size = min(blockSize, plaintext.count - offset)
            let block = plaintext.subdata(in: offset..<(offset + size))
            guard let encrypted = SecKeyCreateEncryptedData(
                key,
                .rsaEncryptionPKCS1,
                block as CFData,
                &error
            ) else {
                throw AppError.generic("设备信息加密失败")
            }
            output.append(encrypted as Data)
            offset += size
        }
        return output
    }

    private static func pkcs1PublicKey(fromSPKI data: Data) -> Data? {
        var reader = DERReader(data: data)
        guard let root = reader.readTLV(tag: 0x30) else { return nil }
        var inner = DERReader(data: root)
        guard let algorithm = inner.readTLV(tag: 0x30) else { return nil }
        _ = algorithm
        guard let bitString = inner.readTLV(tag: 0x03), let first = bitString.first, first == 0 else {
            return nil
        }
        return Data(bitString.dropFirst())
    }
}

private struct DERReader {
    let data: Data
    private var offset = 0

    init(data: Data) {
        self.data = data
    }

    mutating func readTLV(tag expected: UInt8) -> Data? {
        guard offset + 2 <= data.count, data[offset] == expected else { return nil }
        offset += 1
        let firstLength = Int(data[offset])
        offset += 1
        var length = firstLength
        if firstLength & 0x80 != 0 {
            let byteCount = firstLength & 0x7f
            guard byteCount > 0, byteCount <= 4, offset + byteCount <= data.count else { return nil }
            length = 0
            for _ in 0..<byteCount {
                length = (length << 8) | Int(data[offset])
                offset += 1
            }
        }
        guard offset + length <= data.count else { return nil }
        let content = data.subdata(in: offset..<(offset + length))
        offset += length
        return content
    }
}

extension Data {
    init?(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleaned.count % 2 == 0 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self = Data(bytes)
    }
}
