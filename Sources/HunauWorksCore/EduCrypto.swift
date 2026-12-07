import CommonCrypto
import Foundation
import Security

/// Zero-dependency cryptographic utilities for HUNAU SSO (Trusfort CIMS RSA-1024 PKCS#1 v1.5)
/// and fallback 强智 portal credential encoding.
/// Uses Apple `Security` (`SecKey`) and `CommonCrypto` (`CCCrypt`) exclusively.
public enum EduCrypto {
    // MARK: - CIMS RSA-1024 PKCS#1 v1.5 (SPKI / PKCS#1 DER)

    /// Encrypts `"\(password)|\(token)"` using CIMS `othertype` RSA public key (Base64 X.509 SPKI DER)
    /// with PKCS#1 v1.5 padding and returns the Base64-encoded ciphertext.
    public static func encryptCIMSPassword(
        password: String,
        token: String,
        publicKeyBase64: String
    ) throws -> String {
        let plaintext = "\(password)|\(token)"
        return try rsaEncryptPKCS1Base64(plaintext: plaintext, publicKeyBase64: publicKeyBase64)
    }

    /// Encrypts UTF-8 `plaintext` with RSA PKCS#1 v1.5 using a Base64-encoded DER (SPKI or PKCS#1) public key
    /// and returns Base64-encoded ciphertext.
    public static func rsaEncryptPKCS1Base64(
        plaintext: String,
        publicKeyBase64: String
    ) throws -> String {
        let publicKey = try createRSAPublicKey(fromBase64DER: publicKeyBase64)
        let encrypted = try rsaEncryptPKCS1(plaintext: Data(plaintext.utf8), publicKey: publicKey)
        return encrypted.base64EncodedString()
    }

    /// Creates an RSA public `SecKey` from Base64-encoded X.509 SPKI DER or PKCS#1 RSAPublicKey DER
    /// (optional PEM header/footer lines and whitespace/newlines are stripped automatically).
    public static func createRSAPublicKey(fromBase64DER rawPublicKey: String) throws -> SecKey {
        let cleaned = stripPEMAndWhitespace(rawPublicKey)
        guard !cleaned.isEmpty, let derData = Data(base64Encoded: cleaned) else {
            throw EduSyncError.cryptoError("无法解码 RSA 公钥 Base64 数据。")
        }

        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]

        var cfError: Unmanaged<CFError>?
        if let key = SecKeyCreateWithData(derData as CFData, attributes as CFDictionary, &cfError) {
            return key
        }

        // Fallback: unwrap X.509 SubjectPublicKeyInfo wrapper to inner PKCS#1 RSAPublicKey bytes if needed.
        if let pkcs1Data = unwrapSPKIToPKCS1RSAPublicKey(derData) {
            var retryError: Unmanaged<CFError>?
            if let key = SecKeyCreateWithData(pkcs1Data as CFData, attributes as CFDictionary, &retryError) {
                return key
            }
            let detail = retryError?.takeRetainedValue().localizedDescription ?? "无效的 PKCS#1 公钥"
            throw EduSyncError.cryptoError(detail)
        }

        let detail = cfError?.takeRetainedValue().localizedDescription ?? "无效的 RSA 公钥格式"
        throw EduSyncError.cryptoError(detail)
    }

    /// Builds an ASN.1 DER PKCS#1 `RSAPublicKey` (`SEQUENCE { INTEGER n, INTEGER e }`) from raw big-endian bytes.
    public static func encodeRSAPublicKeyDER(modulus: Data, exponent: Data) -> Data {
        let nBytes = derInteger(modulus)
        let eBytes = derInteger(exponent)
        var body = Data()
        body.append(nBytes)
        body.append(eBytes)
        return derSequence(body)
    }

    /// Creates an RSA public `SecKey` from raw big-endian modulus and exponent bytes.
    public static func createRSAPublicKey(modulus: Data, exponent: Data) throws -> SecKey {
        guard !modulus.isEmpty, !exponent.isEmpty else {
            throw EduSyncError.cryptoError("RSA 模数或指数为空。")
        }
        let der = encodeRSAPublicKeyDER(modulus: modulus, exponent: exponent)
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass: kSecAttrKeyClassPublic
        ]
        var cfError: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(der as CFData, attributes as CFDictionary, &cfError) else {
            let detail = cfError?.takeRetainedValue().localizedDescription ?? "无法构建 RSA 公钥"
            throw EduSyncError.cryptoError(detail)
        }
        return key
    }

    /// Encrypts raw bytes with RSA PKCS#1 v1.5 (`SecKeyAlgorithm.rsaEncryptionPKCS1`).
    public static func rsaEncryptPKCS1(plaintext: Data, publicKey: SecKey) throws -> Data {
        let algorithm: SecKeyAlgorithm = .rsaEncryptionPKCS1
        guard SecKeyIsAlgorithmSupported(publicKey, .encrypt, algorithm) else {
            throw EduSyncError.cryptoError("当前公钥不支持 RSA PKCS#1 v1.5 加密。")
        }
        let maxPlaintextLength = SecKeyGetBlockSize(publicKey) - 11
        guard plaintext.count <= maxPlaintextLength else {
            throw EduSyncError.cryptoError("待加密内容长度超出 RSA 密钥上限（\(maxPlaintextLength) 字节）。")
        }

        var cfError: Unmanaged<CFError>?
        guard let cipher = SecKeyCreateEncryptedData(
            publicKey,
            algorithm,
            plaintext as CFData,
            &cfError
        ) as Data? else {
            let detail = cfError?.takeRetainedValue().localizedDescription ?? "RSA 加密失败"
            throw EduSyncError.cryptoError(detail)
        }
        return cipher
    }

    // MARK: - AES-CBC PKCS#7 (CommonCrypto)

    /// Encrypts data using AES-128/192/256-CBC with PKCS#7 padding.
    public static func aesCBCEncrypt(plaintext: Data, key: Data, iv: Data) throws -> Data {
        try aesCBCCrypt(operation: CCOperation(kCCEncrypt), input: plaintext, key: key, iv: iv)
    }

    /// Decrypts data using AES-128/192/256-CBC with PKCS#7 padding.
    public static func aesCBCDecrypt(ciphertext: Data, key: Data, iv: Data) throws -> Data {
        try aesCBCCrypt(operation: CCOperation(kCCDecrypt), input: ciphertext, key: key, iv: iv)
    }

    private static func aesCBCCrypt(
        operation: CCOperation,
        input: Data,
        key: Data,
        iv: Data
    ) throws -> Data {
        guard key.count == kCCKeySizeAES128 || key.count == kCCKeySizeAES192 || key.count == kCCKeySizeAES256 else {
            throw EduSyncError.cryptoError("无效的 AES 密钥长度（\(key.count) 字节）。")
        }
        guard iv.count == kCCBlockSizeAES128 else {
            throw EduSyncError.cryptoError("无效的 AES-CBC IV 长度（应为 16 字节）。")
        }

        let outCapacity = input.count + kCCBlockSizeAES128
        var outBytes = Data(count: outCapacity)
        var outLength: Int = 0

        let status: CCCryptorStatus = outBytes.withUnsafeMutableBytes { outPtr in
            input.withUnsafeBytes { inPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(
                            operation,
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress,
                            key.count,
                            ivPtr.baseAddress,
                            inPtr.baseAddress,
                            input.count,
                            outPtr.baseAddress,
                            outCapacity,
                            &outLength
                        )
                    }
                }
            }
        }

        guard status == kCCSuccess else {
            throw EduSyncError.cryptoError("AES-CBC 加解密失败（status=\(status)）。")
        }
        outBytes.count = outLength
        return outBytes
    }

    // MARK: - 强智 Direct Portal Encoders (Fallback)

    /// 强智 `/jsxsd/xk/LoginToXk` credential encoding per `/jsxsd/js/conwork.js`:
    /// `encoded = base64(account) + "%%%" + base64(password)`
    public static func encodeQiangzhiJsxsdCredentials(account: String, password: String) -> String {
        let encAccount = Data(account.utf8).base64EncodedString()
        let encPassword = Data(password.utf8).base64EncodedString()
        return "\(encAccount)%%%\(encPassword)"
    }

    /// 强智 `/Logon.do?method=logon&flag=sess` `scode#sxh` 20-character interleaving encoder.
    public static func encodeQiangzhiSessInterleaved(
        account: String,
        password: String,
        scode: String,
        sxh: String
    ) -> String {
        let codeChars = Array("\(account)%%%\(password)")
        let sxhChars = Array(sxh)
        var remainingScode = ArraySlice(Array(scode))
        var result = ""
        result.reserveCapacity(codeChars.count + scode.count)

        for i in 0..<codeChars.count {
            if i < 20 {
                result.append(codeChars[i])
                let takeCount = i < sxhChars.count ? (Int(String(sxhChars[i])) ?? 0) : 0
                if takeCount > 0 && !remainingScode.isEmpty {
                    let actualTake = min(takeCount, remainingScode.count)
                    result.append(contentsOf: remainingScode.prefix(actualTake))
                    remainingScode = remainingScode.dropFirst(actualTake)
                }
            } else {
                result.append(contentsOf: codeChars[i...])
                break
            }
        }
        return result
    }

    // MARK: - ASN.1 DER Helpers

    private static func stripPEMAndWhitespace(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----BEGIN RSA PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END RSA PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
    }

    private static func derLength(_ length: Int) -> Data {
        if length < 0x80 {
            return Data([UInt8(length)])
        }
        var len = length
        var bytes: [UInt8] = []
        while len > 0 {
            bytes.insert(UInt8(len & 0xFF), at: 0)
            len >>= 8
        }
        var out = Data([UInt8(0x80 | bytes.count)])
        out.append(contentsOf: bytes)
        return out
    }

    private static func derInteger(_ raw: Data) -> Data {
        var bytes = [UInt8](raw)
        while bytes.count > 1 && bytes.first == 0x00 {
            bytes.removeFirst()
        }
        if let first = bytes.first, (first & 0x80) != 0 {
            bytes.insert(0x00, at: 0)
        }
        var out = Data([0x02])
        out.append(derLength(bytes.count))
        out.append(contentsOf: bytes)
        return out
    }

    private static func derSequence(_ body: Data) -> Data {
        var out = Data([0x30])
        out.append(derLength(body.count))
        out.append(body)
        return out
    }

    /// Parses an X.509 SubjectPublicKeyInfo DER envelope and returns the inner `BIT STRING` payload
    /// (PKCS#1 `RSAPublicKey`) if structurally valid.
    private static func unwrapSPKIToPKCS1RSAPublicKey(_ spki: Data) -> Data? {
        let bytes = [UInt8](spki)
        var idx = 0

        func readTagAndLength() -> (tag: UInt8, length: Int)? {
            guard idx < bytes.count else { return nil }
            let tag = bytes[idx]
            idx += 1
            guard idx < bytes.count else { return nil }
            let firstLen = bytes[idx]
            idx += 1
            if (firstLen & 0x80) == 0 {
                return (tag, Int(firstLen))
            }
            let count = Int(firstLen & 0x7F)
            guard count > 0 && count <= 4 && idx + count <= bytes.count else { return nil }
            var length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[idx])
                idx += 1
            }
            return (tag, length)
        }

        // Outer SEQUENCE
        guard let outer = readTagAndLength(), outer.tag == 0x30, idx + outer.length <= bytes.count else {
            return nil
        }
        // AlgorithmIdentifier SEQUENCE (skip)
        guard let algId = readTagAndLength(), algId.tag == 0x30, idx + algId.length <= bytes.count else {
            return nil
        }
        idx += algId.length
        // BIT STRING containing PKCS#1 RSAPublicKey
        guard let bitString = readTagAndLength(), bitString.tag == 0x03,
              bitString.length > 1, idx + bitString.length <= bytes.count else {
            return nil
        }
        // First byte of BIT STRING is unused bits count (must be 0)
        guard bytes[idx] == 0x00 else { return nil }
        let start = idx + 1
        let end = idx + bitString.length
        return Data(bytes[start..<end])
    }
}
