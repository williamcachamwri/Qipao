import Foundation
import QipaoNativeBridge

/// Thin Swift 6 facade over the typed C++17 `QipaoMetaSecBridge` (`MetaSecVTable`, `X-Helios`, `X-Medusa`, and `X-SS-STUB`).
public final class MetaSecSigner: @unchecked Sendable {
    public static let shared = MetaSecSigner()

    private init() {}

    /// Computes the uppercase 32-character hexadecimal MD5 digest of a POST body (`X-SS-STUB`) directly in C++.
    public static func ssStub(for body: Data) -> String {
        var hexBuf = [CChar](repeating: 0, count: 33)
        let ok = body.withUnsafeBytes { rawBuf in
            qipao_metasec_ss_stub(rawBuf.baseAddress, rawBuf.count, &hexBuf, hexBuf.count)
        }
        guard ok else { return "" }
        return String(cString: hexBuf)
    }

    /// Ensures the C++ MetaSec SDK bridge is initialized and bound to `deviceID`.
    @discardableResult
    public func ensureInitialized(deviceID: String) -> Bool {
        deviceID.withCString { didPtr in
            qipao_metasec_init(nil, didPtr)
        }
    }

    /// Generates `X-Helios` and `X-Medusa` HTTP signature headers for `url` via `QipaoMetaSecBridge`.
    public func signHeaders(for url: URL, existingHeaders: [String: String], deviceID: String) -> [String: String] {
        guard ensureInitialized(deviceID: deviceID) else {
            return [:]
        }

        let crlfInput = existingHeaders
            .flatMap { [$0.key, $0.value] }
            .joined(separator: "\r\n")

        var outBuffer = [CChar](repeating: 0, count: 16_384)
        let written = url.absoluteString.withCString { urlPtr in
            crlfInput.withCString { hdrPtr in
                qipao_metasec_sign_http(urlPtr, hdrPtr, &outBuffer, outBuffer.count)
            }
        }
        guard written > 0 else { return [:] }

        let raw = String(
            decoding: outBuffer.prefix(Int(written)).map { UInt8(bitPattern: $0) },
            as: UTF8.self
        )
        let lines = raw
            .components(separatedBy: "\r\n")
            .filter { !$0.isEmpty }

        var signed: [String: String] = [:]
        var idx = 0
        while idx + 1 < lines.count {
            let key = lines[idx]
            let val = lines[idx + 1]
            if key.lowercased().hasPrefix("x-") {
                signed[key] = val
            }
            idx += 2
        }
        return signed
    }
}
