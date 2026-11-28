import Foundation
import Testing
@testable import QipaoCore

@Suite("Qipao Passport Pure-HTTP QR Login Protocol")
struct QipaoPassportQRProtocolTests {
    @Test("Persisted Passport device_id (16 digits) and install_id (15 digits) start with 1-8")
    func deviceIdentityShape() {
        let id = QipaoDeviceIdentity.current()
        #expect(QipaoDeviceIdentity.isValidNumericID(id.passportDeviceID, length: 16))
        #expect(QipaoDeviceIdentity.isValidNumericID(id.passportInstallID, length: 15))
    }

    @Test("msToken is 120 characters base64url ending in == and MD5 x-ss-stub is uppercase hex")
    func tokenAndStubShape() {
        let token = QipaoPassportQRController.randomMsToken()
        #expect(token.count == 120)
        #expect(token.hasSuffix("=="))

        let stub = QipaoPassportQRController.md5HexUpper(Data("aid=386088".utf8))
        #expect(stub.count == 32)
        #expect(stub == stub.uppercased())
    }

    @Test("officialScanURL preserves server qrcode_index_url verbatim and rejects missing token")
    func scanURLPreservation() throws {
        let verbatim =
            "https://bff-pc.qishui.com/ucenter_web/app/sdk-next?device_platform=PC&qr_source_aid=386088&token=abc123_hl&uc_sdk=scan-auth"
        let resolved = try QipaoPassportQRController.officialScanURL(verbatim)
        #expect(resolved == verbatim)
        #expect(throws: URLError.self) {
            _ = try QipaoPassportQRController.officialScanURL("https://bff-pc.qishui.com/ucenter_web/app/sdk-next?qr_source_aid=386088")
        }
    }

    @Test("Second-verify target validator blocks userinfo SSRF and non-HTTPS hosts")
    func secondVerifyTargetWhitelist() {
        #expect(QipaoSecondVerifyBridge.validatedVerifyTarget("https://api.qishui.com/luna/pc/me?aid=386088") != nil)
        #expect(QipaoSecondVerifyBridge.validatedVerifyTarget("https://auth.zijieapi.com/passport/web/check_qrconnect/") != nil)
        #expect(QipaoSecondVerifyBridge.validatedVerifyTarget("https://api.qishui.com:443@evil.example/") == nil)
        #expect(QipaoSecondVerifyBridge.validatedVerifyTarget("https://@api.qishui.com/luna/pc/me") == nil)
        #expect(QipaoSecondVerifyBridge.validatedVerifyTarget("http://api.qishui.com/luna/pc/me") == nil)
    }

    @Test("Live Qipao get_qrcode issues readyToScan QR image with zero version-too-low error")
    @MainActor
    func liveQRCodeCreation() async throws {
        if ProcessInfo.processInfo.environment["CI"] == "true" { return }
        let jar = QipaoCookieJar(loadPersisted: false)
        let controller = QipaoPassportQRController(cookieJar: jar)
        controller.startQRSession()
        defer { controller.stopPolling() }

        for _ in 0..<40 {
            if case .readyToScan = controller.step { break }
            if case .failed = controller.step { break }
            try await Task.sleep(for: .milliseconds(200))
        }

        switch controller.step {
        case let .readyToScan(scanURL, token):
            #expect(!token.isEmpty)
            #expect(scanURL.contains("ucenter_web/app/sdk-next"))
            #expect(scanURL.contains("token="))
            #expect(controller.qrImage != nil)
        case let .failed(reason):
            Issue.record("Live QR code creation failed with reason: \(reason)")
        default:
            Issue.record("Unexpected QR step: \(controller.step)")
        }
    }
}
