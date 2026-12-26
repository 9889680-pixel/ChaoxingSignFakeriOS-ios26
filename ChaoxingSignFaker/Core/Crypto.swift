import Foundation
import Security
import CommonCrypto
import CryptoKit

enum CryptoBox {
    /// 学习通传输加密固定密钥（AES-128-CBC，key 与 iv 相同）
    static let transferKey = "u2oh6Vu^HWe4_AES"
    static let publicKeyBase64 = "MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC79d8Ot0hCbxxSISC6x8SCwTBspFSzlLKHJUYqoFNu1TSRaw4hEYkOnvEaL1VyoxV6HXcDrzwYvaFZaZaPQPFnfCHZy5dQwxcmifgSHqS+oKXw40Ys4cVIqnU5d90S7EWSRdBglX489jlqVaNcQSkDx2TYmC+DbAq9FV/BU09ISQIDAQAB"

    // MARK: - AES

    static func aesEncrypt(_ text: String, key: String = transferKey) throws -> String {
        let data = try aesCrypt(Data(text.utf8), key: key, encrypt: true)
        return data.base64EncodedString()
    }

    static func aesDecrypt(_ base64: String, key: String = transferKey) throws -> String {
        guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else {
            throw APIError("加密数据解析失败")
        }
        let decrypted = try aesCrypt(data, key: key, encrypt: false)
        guard let text = String(data: decrypted, encoding: .utf8) else {
            throw APIError("数据解密失败")
        }
        return text
    }

    private static func aesCrypt(_ data: Data, key: String, encrypt: Bool) throws -> Data {
        let keyData = Data(key.utf8)
        guard keyData.count == 16 || keyData.count == 32 else {
            throw APIError("AES key 长度错误")
        }
        let bufferSize = data.count + kCCBlockSizeAES128
        var out = Data(count: bufferSize)
        var outCount = 0
        let status = out.withUnsafeMutableBytes { outPtr -> CCCryptorStatus in
            data.withUnsafeBytes { inPtr -> CCCryptorStatus in
                keyData.withUnsafeBytes { keyPtr -> CCCryptorStatus in
                    CCCrypt(
                        CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyPtr.baseAddress,
                        keyData.count,
                        keyPtr.baseAddress,
                        inPtr.baseAddress,
                        data.count,
                        outPtr.baseAddress,
                        bufferSize,
                        &outCount
                    )
                }
            }
        }
        guard status == kCCSuccess else {
            throw APIError(encrypt ? "AES 加密失败" : "AES 解密失败")
        }
        return out.prefix(outCount)
    }

    // MARK: - Hash

    static func md5(_ text: String) -> String {
        Insecure.MD5.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 对齐上游的随机 deviceCode：SHA256(uuid1 + uuid2) 的字节重复一次后 Base64
    static func randomDeviceCode() -> String {
        let s1 = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let s2 = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let digest = Array(SHA256.hash(data: Data((s1 + s2).utf8)))
        let doubled = Data(digest + digest)
        return doubled.base64EncodedString()
    }

    // MARK: - RSA（仅用于设备信息的客户端解码）

    static func base64Decode(_ s: String) -> Data? {
        Data(base64Encoded: s, options: .ignoreUnknownCharacters)
    }

    /// 解析内置 1024 位 RSA 公钥的 modulus 与 publicExponent
    static func rsaPublicKeyParts() -> (modulus: Data, exponent: UInt32)? {
        guard let der = Data(base64Encoded: publicKeyBase64) else { return nil }
        let bytes = [UInt8](der)
        guard bytes.count > 133 else { return nil }
        var idx = -1
        for i in 0..<(bytes.count - 3) where bytes[i] == 0x02 && bytes[i + 1] == 0x81 && bytes[i + 2] == 0x81 && bytes[i + 3] == 0x00 {
            idx = i + 4
            break
        }
        guard idx >= 0, idx + 128 <= bytes.count else { return nil }
        return (Data(bytes[idx..<(idx + 128)]), 65537)
    }

    /// 对明文分块做 RSA PKCS#1 v1.5 公钥加密（学习通设备信息提交用）
    static func rsaEncrypt(_ plain: Data) throws -> Data {
        guard let der = base64Decode(publicKeyBase64) else { throw APIError("公钥解析失败") }
        // X.509 SubjectPublicKeyInfo 头部 22 字节，去掉后是 PKCS#1 RSAPublicKey
        let pkcs1 = der.count > 24 ? der.subdata(in: 22..<der.count) : der
        let attrs: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic]
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, nil) else {
            throw APIError("公钥创建失败")
        }
        var output = Data()
        var offset = 0
        while offset < plain.count {
            let end = min(offset + 117, plain.count)
            let chunk = plain.subdata(in: offset..<end)
            guard let encrypted = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, chunk as CFData, nil) as Data? else {
                throw APIError("RSA 加密失败")
            }
            output.append(encrypted)
            offset = end
        }
        return output
    }

    /// 解析登录返回的 clientId：服务端用私钥签名，客户端用公钥还原出 { cid, sc }
    static func decryptClientId(_ clientId: String) -> (cid: String, sc: String)? {
        guard let encrypted = Data(base64Encoded: clientId, options: .ignoreUnknownCharacters),
              let key = rsaPublicKeyParts(), key.modulus.count > 0 else { return nil }
        let blockSize = key.modulus.count
        guard encrypted.count >= blockSize else { return nil }
        let modulus = BigNumber(key.modulus)
        var output = Data()
        var offset = 0
        while offset < encrypted.count {
            let end = min(offset + blockSize, encrypted.count)
            let block = BigNumber(encrypted.subdata(in: offset..<end))
            guard let decrypted = block.modPow(exponent: key.exponent, modulus: modulus) else { return nil }
            let blockBytes = decrypted.data(count: blockSize)
            guard blockBytes.count > 2, blockBytes[0] == 0x00, blockBytes[1] == 0x01 else { return nil }
            let rest = blockBytes.dropFirst(2)
            guard let sep = rest.firstIndex(of: 0x00) else { return nil }
            let start = blockBytes.index(after: sep)
            if start < blockBytes.count {
                output.append(blockBytes.subdata(in: start..<blockBytes.count))
            }
            offset = end
        }
        guard let obj = try? JSONSerialization.jsonObject(with: output) as? [String: Any] else { return nil }
        let cid = jstr(obj["cid"])
        let sc = jstr(obj["sc"])
        guard !cid.isEmpty, !sc.isEmpty else { return nil }
        return (cid, sc)
    }
}

/// 轻量 BigInteger，仅实现 32 位公钥指数下的模幂（用于解析 clientId）
struct BigNumber {
    /// 小端 32 位 limb
    var limbs: [UInt32]

    init(_ data: Data) {
        let bytes = [UInt8](data)
        var result: [UInt32] = []
        var i = bytes.count
        while i > 0 {
            var v: UInt32 = 0
            var shift: UInt32 = 0
            for j in 0..<4 {
                let idx = i - 1 - j
                if idx >= 0 {
                    v |= UInt32(bytes[idx]) << shift
                }
                shift += 8
            }
            result.append(v)
            i -= 4
        }
        while result.count > 1 && result.last == 0 { result.removeLast() }
        if result.isEmpty { result = [0] }
        self.limbs = result
    }

    init(limbs: [UInt32]) {
        var l = limbs
        while l.count > 1 && l.last == 0 { l.removeLast() }
        self.limbs = l.isEmpty ? [0] : l
    }

    func data(count: Int) -> Data {
        var out = [UInt8](repeating: 0, count: count)
        var pos = count - 1
        for limb in limbs {
            for b in 0..<4 {
                if pos >= 0 {
                    out[pos] = UInt8((limb >> (UInt32(b) * 8)) & 0xff)
                    pos -= 1
                }
            }
        }
        return Data(out)
    }

    static func compare(_ a: [UInt32], _ b: [UInt32]) -> Int {
        let n = max(a.count, b.count)
        var i = n - 1
        while i >= 0 {
            let av: UInt32 = i < a.count ? a[i] : 0
            let bv: UInt32 = i < b.count ? b[i] : 0
            if av != bv { return av < bv ? -1 : 1 }
            i -= 1
        }
        return 0
    }

    static func subtract(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        var res = a
        var borrow: Int64 = 0
        for i in 0..<a.count {
            let av = Int64(a[i])
            let bv = i < b.count ? Int64(b[i]) : 0
            var v = av - bv - borrow
            if v < 0 {
                v += 0x1_0000_0000
                borrow = 1
            } else {
                borrow = 0
            }
            res[i] = UInt32(v)
        }
        return res
    }

    static func addMod(_ a: [UInt32], _ b: [UInt32], mod: [UInt32]) -> [UInt32] {
        let n = mod.count
        var res = [UInt32](repeating: 0, count: n)
        var carry: UInt64 = 0
        for i in 0..<n {
            let av = i < a.count ? UInt64(a[i]) : 0
            let bv = i < b.count ? UInt64(b[i]) : 0
            let s = av + bv + carry
            res[i] = UInt32(s & 0xffff_ffff)
            carry = s >> 32
        }
        if carry > 0 || BigNumber.compare(res, mod) >= 0 {
            res = subtract(res, mod)
        }
        return res
    }

    static func multiplyMod(_ a: [UInt32], _ b: [UInt32], mod: [UInt32]) -> [UInt32] {
        var res = [UInt32](repeating: 0, count: mod.count)
        var i = b.count - 1
        while i >= 0 {
            let limb = b[i]
            var bit = 31
            while bit >= 0 {
                res = addMod(res, res, mod: mod)
                if (limb >> UInt32(bit)) & 1 == 1 {
                    res = addMod(res, a, mod: mod)
                }
                bit -= 1
            }
            i -= 1
        }
        return res
    }

    func modPow(exponent: UInt32, modulus: BigNumber) -> BigNumber? {
        var mod = modulus.limbs
        while mod.count > 1 && mod.last == 0 { mod.removeLast() }
        guard mod.count >= 1, !(mod.count == 1 && mod[0] == 0) else { return nil }
        if mod.count == 1 && mod[0] == 1 { return BigNumber(limbs: [0]) }
        let n = mod.count
        var base = limbs
        if base.count < n { base += [UInt32](repeating: 0, count: n - base.count) }
        while base.count > n { base.removeLast() }
        if BigNumber.compare(base, mod) >= 0 {
            base = BigNumber.subtract(base, mod)
        }
        var result = [UInt32](repeating: 0, count: n)
        result[0] = 1
        var bit = 31
        while bit >= 0 {
            result = BigNumber.multiplyMod(result, result, mod: mod)
            if (exponent >> UInt32(bit)) & 1 == 1 {
                result = BigNumber.multiplyMod(result, base, mod: mod)
            }
            bit -= 1
        }
        return BigNumber(limbs: result)
    }
}