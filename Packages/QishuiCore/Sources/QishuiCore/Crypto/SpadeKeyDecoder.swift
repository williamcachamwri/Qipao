import Foundation
import QishuiNativeBridge

/// Decoded Spade stream encryption key material from `encrypt_info.spade_a`.
public struct DecodedSpadeKey: Equatable, Sendable {
    /// Lowercase 32-character hexadecimal AES-128 key.
    public let hexKey: String
    /// Raw 16-byte AES-128 key ready for CommonCrypto CTR decryption.
    public let keyBytes: Data
    /// Encryption method tag encoded in the Spade envelope (typically `"1"`).
    public let methodID: String
}

/// Pure native Swift wrapper over Qishui's `DecodeSpadeV1` / `app_v2` algorithm.
public enum SpadeKeyDecoder {
    public static func decode(_ spadeBase64: String) -> DecodedSpadeKey? {
        let trimmed = spadeBase64.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var keyBuffer = [CChar](repeating: 0, count: 128)
        var methodBuffer = [CChar](repeating: 0, count: 32)
        let ok = trimmed.withCString { cStr in
            qishui_spade_decode(cStr, &keyBuffer, keyBuffer.count, &methodBuffer, methodBuffer.count)
        }
        guard ok else { return nil }

        let hexKey = String(decoding: keyBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            .lowercased()
        let methodID = String(decoding: methodBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)

        guard hexKey.count == 32, let keyData = Data(hexString: hexKey), keyData.count == 16 else {
            return nil
        }
        return DecodedSpadeKey(hexKey: hexKey, keyBytes: keyData, methodID: methodID)
    }
}

extension Data {
    init?(hexString: String) {
        let utf8 = Array(hexString.utf8)
        guard utf8.count.isMultiple(of: 2) else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(utf8.count / 2)
        var idx = 0
        while idx < utf8.count {
            guard let hi = Self.hexNibble(utf8[idx]),
                  let lo = Self.hexNibble(utf8[idx + 1]) else {
                return nil
            }
            bytes.append((hi << 4) | lo)
            idx += 2
        }
        self = Data(bytes)
    }

    private static func hexNibble(_ ascii: UInt8) -> UInt8? {
        switch ascii {
        case UInt8(ascii: "0")...UInt8(ascii: "9"):
            return ascii - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"):
            return ascii - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"):
            return ascii - UInt8(ascii: "A") + 10
        default:
            return nil
        }
    }
}
