import CryptoKit
import Foundation
import QishuiNativeBridge

/// Thread-safe wrapper around `libMetaSecML.dylib` generating `X-Helios`, `X-Medusa`, and `X-SS-STUB` headers.
public final class MetaSecSigner: @unchecked Sendable {
    public static let shared = MetaSecSigner()

    private let lock = NSLock()
    private var initialized = false

    private init() {}

    /// Computes the uppercase hexadecimal MD5 digest of a POST body (`X-SS-STUB`).
    public static func ssStub(for body: Data) -> String {
        Insecure.MD5.hash(data: body)
            .map { String(format: "%02X", $0) }
            .joined()
    }

    /// Ensures `libMetaSecML.dylib` is loaded and bound for the given `deviceID`.
    @discardableResult
    public func ensureInitialized(deviceID: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if initialized { return true }

        for candidate in Self.candidateDylibPaths() where FileManager.default.fileExists(atPath: candidate) {
            let ok = candidate.withCString { pathPtr in
                deviceID.withCString { didPtr in
                    qishui_metasec_init(pathPtr, didPtr)
                }
            }
            if ok {
                initialized = true
                return true
            }
        }
        return false
    }

    /// Generates `X-Helios` and `X-Medusa` HTTP anti-abuse signature headers for `url`.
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
                qishui_metasec_sign_http(urlPtr, hdrPtr, &outBuffer, outBuffer.count)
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

    private static func candidateDylibPaths() -> [String] {
        var paths: [String] = []
        if let env = ProcessInfo.processInfo.environment["QISHUI_METASEC_DYLIB_PATH"], !env.isEmpty {
            paths.append(env)
        }
        if let privateFrameworks = Bundle.main.privateFrameworksPath {
            paths.append((privateFrameworks as NSString).appendingPathComponent("libMetaSecML.dylib"))
        }
        let execDir = (Bundle.main.executablePath as NSString?)?.deletingLastPathComponent
        if let execDir {
            paths.append((execDir as NSString).appendingPathComponent("../Frameworks/libMetaSecML.dylib"))
        }
        // Source-relative lookup when running inside `swift test` in Packages/QishuiCore
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Crypto
            .deletingLastPathComponent() // QishuiCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // QishuiCore package
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // Repo root (/Users/wica/QishuiMac)
            .appendingPathComponent("Frameworks/libMetaSecML.dylib")
        paths.append(sourceURL.path)
        return paths
    }
}
