import Foundation
import Testing
@testable import QipaoCore

@Suite("Zero-Prompt Hardware-Bound AES-GCM Credential Vault")
struct QipaoVaultStoreTests {
    @Test("Seals, authenticates, enforces 0600 permissions, and deletes without interactive Keychain prompts")
    func vaultRoundTripAndPermissions() throws {
        let testAccount = "unit-test-vault-\(UUID().uuidString)"
        defer { _ = QipaoKeychainStore.delete(account: testAccount) }

        let secret = Data(#"{"sessionid":"qipao_secret_token_987654321"}"#.utf8)
        #expect(QipaoKeychainStore.writeData(secret, account: testAccount))

        let fileURL = QipaoKeychainStore.sealedFileURL(for: testAccount)
        let onDiskCiphertext = try Data(contentsOf: fileURL)
        // 验证磁盘密文绝不包含原始会话令牌明文字串
        #expect(onDiskCiphertext.range(of: Data("qipao_secret_token".utf8)) == nil)

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        #expect((perms & 0o777) == 0o600)

        let restored = QipaoKeychainStore.readData(account: testAccount)
        #expect(restored == secret)

        #expect(QipaoKeychainStore.delete(account: testAccount))
        #expect(QipaoKeychainStore.readData(account: testAccount) == nil)
    }
}
