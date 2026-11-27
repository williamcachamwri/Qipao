import AppKit
import Foundation
import WebKit

/// Drives Qishui / Douyin QR Scan Login using an offscreen `WKWebView` bootstrapped with official `sdk-glue.js`
/// (`_SdkGlueInit` `aid: 386088, pageId: 24554, paths: ['/passport']`) on origin `https://api.qishui.com/`,
/// eliminating `error_code: 4031` while rendering 100% native SwiftUI + CoreImage vector QR UI.
@MainActor
public final class QishuiPassportQRController: NSObject, ObservableObject, WKNavigationDelegate {
    @Published public private(set) var step: QishuiQRLoginStep = .idle
    @Published public private(set) var qrImage: NSImage?

    public var onAuthenticated: (@MainActor () async -> Void)?

    private let cookieJar: QishuiCookieJar
    private let identity: QishuiDeviceIdentity
    private var hiddenWebView: WKWebView?
    private var isGlueReady = false
    private var pollTask: Task<Void, Never>?
    private var activeToken: String?

    public init(
        cookieJar: QishuiCookieJar = .shared,
        identity: QishuiDeviceIdentity = .current()
    ) {
        self.cookieJar = cookieJar
        self.identity = identity
        super.init()
    }

    public func startQRSession() {
        pollTask?.cancel()
        step = .generating
        ensureWebViewLoaded()
        pollTask = Task { [weak self] in
            guard let self else { return }
            await self.waitUntilGlueReady()
            guard !Task.isCancelled else { return }
            await self.requestFreshQRCode()
        }
    }

    public func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// Harvests cookies from a user-visible interactive `WKWebView` fallback sheet when login completes.
    public func harvestCookies(from dataStore: WKWebsiteDataStore) async -> Bool {
        let all = await dataStore.httpCookieStore.allCookies()
        cookieJar.mergeHTTPCookies(all, persistChanges: true)
        if cookieJar.hasAuthenticatedSession {
            step = .confirming
            await onAuthenticated?()
            return true
        }
        return false
    }

    private func ensureWebViewLoaded() {
        guard hiddenWebView == nil else { return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 16, height: 16), configuration: config)
        wv.navigationDelegate = self
        wv.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36 \(QishuiConstants.userAgent)"
        self.hiddenWebView = wv

        let html = """
        <!doctype html>
        <html>
        <head>
          <meta charset="utf-8">
          <script src="\(QishuiConstants.sdkGlueScriptURL)" crossorigin="anonymous"></script>
          <script>
            window.__qishuiGlueReady = false;
            function bootGlue() {
              try {
                if (typeof window._SdkGlueInit === 'function') {
                  window._SdkGlueInit({
                    self: { aid: \(QishuiConstants.appIDNumeric), pageId: \(QishuiConstants.passportPageID) },
                    bdms: {
                      aid: \(QishuiConstants.appIDNumeric),
                      paths: ['/passport', '/luna']
                    }
                  });
                }
              } catch (e) {}
              window.__qishuiGlueReady = true;
            }
            window.addEventListener('load', function() { setTimeout(bootGlue, 180); });
            setTimeout(bootGlue, 900);
          </script>
        </head>
        <body></body>
        </html>
        """
        wv.loadHTMLString(html, baseURL: QishuiConstants.apiOrigin)
    }

    public nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            self?.isGlueReady = true
        }
    }

    private func waitUntilGlueReady() async {
        for _ in 0..<25 {
            if Task.isCancelled { return }
            if isGlueReady { return }
            if let ready = try? await hiddenWebView?.evaluateJavaScript("Boolean(window.__qishuiGlueReady)") as? Bool,
               ready {
                isGlueReady = true
                return
            }
            try? await Task.sleep(for: .milliseconds(160))
        }
        isGlueReady = true
    }

    private func commonPassportQuery() -> String {
        let did = identity.deviceID
        let iid = identity.installID
        return [
            "aid=\(QishuiConstants.appID)",
            "account_sdk_source=web",
            "sdk_version=2.1.10-tiktok",
            "passport_jssdk_version=3.4.10",
            "passport_jssdk_type=normal",
            "is_from_iesaccountsaas=1",
            "is_new_login=1",
            "need_logo=false",
            "need_short_url=false",
            "service=https%3A%2F%2Fapi.qishui.com",
            "next=https%3A%2F%2Fapi.qishui.com",
            "device_platform=PC",
            "version_code=\(QishuiConstants.versionName)",
            "device_id=\(did)",
            "install_id=\(iid)",
            "did=\(did)",
            "iid=\(iid)"
        ].joined(separator: "&")
    }

    private func requestFreshQRCode() async {
        guard let wv = hiddenWebView else { return }
        let query = commonPassportQuery()
        let js = """
        const r = await fetch('https://api.qishui.com/passport/web/get_qrcode/?\(query)', {
          method: 'GET',
          credentials: 'include',
          headers: { 'Accept': 'application/json' }
        });
        return await r.text();
        """

        do {
            let rawObj = try await wv.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page)
            guard let jsonText = rawObj as? String,
                  let data = jsonText.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                step = .failed("Không đọc được phản hồi mã QR từ Qishui.")
                return
            }

            let inner = parsed["data"] as? [String: Any]
            let token = (inner?["token"] as? String) ?? ""
            guard !token.isEmpty else {
                let desc = (inner?["description"] as? String)
                    ?? (parsed["message"] as? String)
                    ?? "Qishui tạm từ chối cấp mã QR — vui lòng thử Đăng nhập Web hoặc Dán phiên."
                step = .failed(desc)
                return
            }

            activeToken = token
            let scanURL = buildOfficialScanURL(token: token)
            qrImage = QishuiQRCodeRenderer.makeImage(from: scanURL, pixelSide: 512)
            step = .readyToScan(scanURL: scanURL, token: token)
            await pollLoop(token: token)
        } catch {
            step = .failed(error.localizedDescription)
        }
    }

    private func buildOfficialScanURL(token: String) -> String {
        var comps = URLComponents(string: "https://bff-pc.qishui.com/light/invoke/scan_login")!
        comps.queryItems = [
            URLQueryItem(name: "token", value: token),
            URLQueryItem(name: "os", value: "Mac"),
            URLQueryItem(name: "computer_name", value: identity.hostName)
        ]
        return (comps.percentEncodedQuery != nil ? comps.string : nil)?
            .replacingOccurrences(of: "+", with: "%20")
            ?? "https://bff-pc.qishui.com/light/invoke/scan_login?token=\(token)&os=Mac"
    }

    private func pollLoop(token: String) async {
        guard let wv = hiddenWebView else { return }
        let baseQuery = commonPassportQuery()
        let encodedToken = token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? token

        while !Task.isCancelled, activeToken == token {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, activeToken == token else { return }

            let js = """
            const r = await fetch('https://api.qishui.com/passport/web/check_qrconnect/?\(baseQuery)&token=\(encodedToken)', {
              method: 'GET',
              credentials: 'include',
              headers: { 'Accept': 'application/json' }
            });
            return await r.text();
            """

            guard let rawObj = try? await wv.callAsyncJavaScript(js, arguments: [:], in: nil, contentWorld: .page),
                  let jsonText = rawObj as? String,
                  let data = jsonText.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let inner = parsed["data"] as? [String: Any] else {
                continue
            }

            let status = (inner["status"] as? String ?? "").lowercased()
            switch status {
            case "new", "":
                continue
            case "scanned":
                let avatarStr = inner["avatar_url"] as? String
                let nick = (inner["screen_name"] as? String) ?? (inner["nickname"] as? String)
                step = .scannedWaitingConfirmation(
                    avatarURL: avatarStr.flatMap(URL.init(string:)),
                    nickname: nick
                )
            case "confirmed":
                step = .confirming
                if let redirectURL = inner["redirect_url"] as? String, !redirectURL.isEmpty {
                    let followJS = """
                    try { await fetch(\(Self.jsQuoted(redirectURL)), { credentials: 'include' }); } catch (e) {}
                    return true;
                    """
                    _ = try? await wv.callAsyncJavaScript(followJS, arguments: [:], in: nil, contentWorld: .page)
                }
                let ok = await harvestCookies(from: wv.configuration.websiteDataStore)
                if !ok {
                    step = .failed("Đã xác nhận trên điện thoại nhưng chưa nhận được cookie phiên.")
                }
                return
            case "expired", "cancel", "cancelled":
                step = .expired
                return
            default:
                if let errCode = inner["error_code"] as? Int, errCode != 0 {
                    let desc = (inner["description"] as? String) ?? "Mã lỗi \(errCode)"
                    step = .failed(desc)
                    return
                }
            }
        }
    }

    private static func jsQuoted(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return "'\(escaped)'"
    }
}
