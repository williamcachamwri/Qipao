import CryptoKit
import Foundation
import IOKit
import Security

/// Zero-prompt, hardware-bound `AES-256-GCM` credential vault for Qipao session cookies.
///
/// Replaces legacy file-based `login.keychain-db` (`SecItemAdd` / `SecItemCopyMatching`) ACLs — which
/// repeatedly prompt the user for their macOS login keychain password across Sparkle auto-updates whenever
/// the host Mac does not have an Apple root-trusted Developer ID certificate — with an authenticated
/// `AES.GCM` sealed file (`0700` directory, `0600` file mode) keyed via `HKDF-SHA256` to the Mac's
/// immutable `IOPlatformUUID`.
public enum QipaoKeychainStore {
    private static let legacyService = "local.qipao.auth"
    private static let hkdfSalt = Data("local.qipao.auth.hkdf.salt.v2".utf8)
    private static let vaultKey: SymmetricKey = deriveHardwareBoundKey()

    public static func readData(account: String) -> Data? {
        let url = sealedFileURL(for: account)
        if let sealedBytes = try? Data(contentsOf: url),
           let box = try? AES.GCM.SealedBox(combined: sealedBytes),
           let opened = try? AES.GCM.open(box, using: vaultKey, authenticating: Data(account.utf8)) {
            return opened
        }

        // Silent, strictly non-interactive (`UISkip`) one-time migration from legacy Keychain if unlocked & permitted
        if let migrated = readLegacyKeychainSilently(account: account) {
            _ = writeData(migrated, account: account)
            return migrated
        }
        return nil
    }

    @discardableResult
    public static func writeData(_ data: Data, account: String) -> Bool {
        let dir = vaultDirectoryURL
        do {
            try FileManager.default.createDirectory(
                at: dir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)

            let aad = Data(account.utf8)
            let sealed = try AES.GCM.seal(data, using: vaultKey, authenticating: aad)
            guard let combined = sealed.combined else { return false }

            let target = sealedFileURL(for: account)
            try combined.write(to: target, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
            return true
        } catch {
            return false
        }
    }

    @discardableResult
    public static func delete(account: String) -> Bool {
        let target = sealedFileURL(for: account)
        if FileManager.default.fileExists(atPath: target.path) {
            return (try? FileManager.default.removeItem(at: target)) != nil
        }
        return true
    }

    // MARK: - Internal Vault Plumbing

    public static var vaultDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("Qipao", isDirectory: true)
            .appendingPathComponent("Vault", isDirectory: true)
    }

    public static func sealedFileURL(for account: String) -> URL {
        let safe = account.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_" || scalar == "." {
                return Character(scalar)
            }
            return "_"
        }
        let name = String(safe).isEmpty ? "default" : String(safe)
        return vaultDirectoryURL.appendingPathComponent("\(name).seal", isDirectory: false)
    }

    private static func readLegacyKeychainSilently(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: legacyService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            // Guarantee Security.framework NEVER displays a modal password dialog!
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUISkip as String
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    private static func deriveHardwareBoundKey() -> SymmetricKey {
        let machineID = readHardwareUUID() ?? Host.current().localizedName ?? "local.qipao.fallback.machine"
        let ikm = SymmetricKey(data: Data("qipao.vault:\(machineID):\(NSUserName())".utf8))
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: ikm,
            salt: hkdfSalt,
            info: Data("local.qipao.auth.aes256gcm".utf8),
            outputByteCount: 32
        )
    }

    private static func readHardwareUUID() -> String? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        guard let cfProp = IORegistryEntryCreateCFProperty(
            service,
            "IOPlatformUUID" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? String else {
            return nil
        }
        let trimmed = cfProp.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
