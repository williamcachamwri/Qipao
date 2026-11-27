import AppKit
import QishuiCore
import SwiftUI
import TelegramDesignSystem
import WebKit

/// Modern redesigned macOS QR Code Login screen combining Doni's Liquid Glass visual language
/// with live Qishui Music (`汽水音乐`) / Douyin (`抖音`) QR scanning, Web Login sheet, and instant Session Cookie import.
struct DesktopLoginView: View {
    @ObservedObject var session: QishuiSession
    @ObservedObject private var qr: QishuiPassportQRController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showsCookieSheet = false
    @State private var showsWebLoginSheet = false
    @State private var cookieInput = ""

    init(session: QishuiSession) {
        self.session = session
        self.qr = session.qrController
    }

    var body: some View {
        ZStack {
            backdrop

            loginCard
                .frame(
                    width: QishuiLoginMetrics.cardWidth,
                    height: QishuiLoginMetrics.cardHeight
                )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $showsCookieSheet) {
            DesktopCookieImportSheet(
                session: session,
                cookieInput: $cookieInput
            )
        }
        .sheet(isPresented: $showsWebLoginSheet) {
            DesktopWebPassportSheet(session: session)
        }
    }

    private var backdrop: some View {
        ZStack {
            QishuiBrandTokens.loginCanvas
                .ignoresSafeArea()

            RadialGradient(
                colors: [
                    MusicTint.accent.opacity(0.14),
                    QishuiBrandTokens.sodaMint.opacity(0.06),
                    .clear
                ],
                center: .topLeading,
                startRadius: 40,
                endRadius: 620
            )
            .ignoresSafeArea()

            RadialGradient(
                colors: [
                    QishuiBrandTokens.sodaMint.opacity(0.10),
                    .clear
                ],
                center: .bottomTrailing,
                startRadius: 60,
                endRadius: 560
            )
            .ignoresSafeArea()
        }
    }

    @ViewBuilder private var loginCard: some View {
        let inner = HStack(spacing: QishuiLoginMetrics.columnSpacing) {
            leftBrandColumn
                .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(.white.opacity(0.08))
                .frame(width: 1, height: QishuiLoginMetrics.cardHeight - 92)

            rightQRColumn
                .frame(width: 268)
        }
        .padding(QishuiLoginMetrics.cardPadding)

        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) {
                inner
                    .background(QishuiBrandTokens.loginCard.opacity(0.72))
                    .glassEffect(
                        .regular,
                        in: .rect(cornerRadius: QishuiLoginMetrics.cardCornerRadius)
                    )
            }
            .shadow(color: .black.opacity(0.45), radius: 34, y: 18)
        } else {
            inner
                .background(
                    QishuiBrandTokens.loginCard.opacity(0.92),
                    in: .rect(cornerRadius: QishuiLoginMetrics.cardCornerRadius, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: QishuiLoginMetrics.cardCornerRadius,
                        style: .continuous
                    )
                    .strokeBorder(.white.opacity(0.11), lineWidth: 0.8)
                }
                .shadow(color: .black.opacity(0.45), radius: 34, y: 18)
        }
    }

    // MARK: - Left Architectural Column

    private var leftBrandColumn: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 14) {
                DoniLogo(side: 54)
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 5)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Qishui Music")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)

                    Text("汽水音乐 · Native macOS Client")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.56))
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Quét mã QR để đăng nhập")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Đồng bộ trực tiếp thư viện yêu thích, danh sách phát cá nhân, đài phát thanh hàng ngày, lời karaoke từng chữ và nhạc Lossless FLAC từ tài khoản Qishui / Douyin của bạn.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.white.opacity(0.68))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 12) {
                stepRow(
                    number: "1",
                    title: "Mở ứng dụng 汽水音乐 hoặc 抖音 trên điện thoại",
                    subtitle: "Vào mục Tìm kiếm hoặc Hồ sơ góc trên bên phải"
                )
                stepRow(
                    number: "2",
                    title: "Chạm biểu tượng Quét mã (扫一扫)",
                    subtitle: "Hướng camera vào khung mã QR bên phải và xác nhận"
                )
            }
            .padding(.top, 4)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button {
                    showsWebLoginSheet = true
                } label: {
                    Label("Đăng nhập Web / SMS", systemImage: "safari")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button {
                    showsCookieSheet = true
                } label: {
                    Label("Nhập Cookie Phiên", systemImage: "key.horizontal")
                        .font(.system(size: 12.5, weight: .semibold))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if let err = session.lastError, !err.isEmpty {
                Text(err)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(MusicTint.accent)
                    .lineLimit(2)
            }
        }
    }

    private func stepRow(number: String, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Text(number)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(.white.opacity(0.12), in: .circle)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.52))
            }
        }
    }

    // MARK: - Right QR Code Column

    private var rightQRColumn: some View {
        VStack(spacing: 16) {
            statusPill

            ZStack {
                RoundedRectangle(cornerRadius: QishuiLoginMetrics.qrCornerRadius, style: .continuous)
                    .fill(.white)
                    .frame(
                        width: QishuiLoginMetrics.qrBoxSide,
                        height: QishuiLoginMetrics.qrBoxSide
                    )
                    .shadow(color: .black.opacity(0.32), radius: 18, y: 8)

                if let image = qr.qrImage {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(
                            width: QishuiLoginMetrics.qrImageSide,
                            height: QishuiLoginMetrics.qrImageSide
                        )
                        .blur(radius: shouldDimQR ? 5 : 0)
                        .opacity(shouldDimQR ? 0.25 : 1)
                } else {
                    ProgressView()
                        .controlSize(.regular)
                        .tint(.black)
                }

                qrStateOverlay
            }
            .frame(
                width: QishuiLoginMetrics.qrBoxSide,
                height: QishuiLoginMetrics.qrBoxSide
            )
            .animation(reduceMotion ? nil : QishuiLoginMetrics.stateSpring, value: qr.step)

            HStack(spacing: 8) {
                Button {
                    qr.startQRSession()
                } label: {
                    Label("Làm mới mã QR", systemImage: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .buttonStyle(.plain)
                .disabled(session.isBusy || qr.step == .generating)
            }

            Text("Hỗ trợ cả ứng dụng 汽水音乐 và 抖音")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
        }
    }

    private var shouldDimQR: Bool {
        switch qr.step {
        case .scannedWaitingConfirmation, .needSecondVerify, .confirming, .expired, .failed:
            return true
        case .idle, .generating, .readyToScan:
            return false
        }
    }

    private var statusPill: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 7, height: 7)

            Text(statusTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        }
        .padding(.horizontal, 13)
        .frame(height: QishuiLoginMetrics.statusPillHeight)
        .background(.white.opacity(0.08), in: .capsule)
        .overlay {
            Capsule().strokeBorder(.white.opacity(0.10), lineWidth: 0.5)
        }
    }

    private var statusDotColor: Color {
        switch qr.step {
        case .readyToScan:
            return QishuiBrandTokens.sodaMint
        case .scannedWaitingConfirmation, .needSecondVerify, .confirming:
            return QishuiBrandTokens.vipGold
        case .expired, .failed:
            return MusicTint.accent
        case .idle, .generating:
            return .white.opacity(0.45)
        }
    }

    private var statusTitle: String {
        switch qr.step {
        case .idle, .generating:
            return "Đang tạo mã QR bảo mật…"
        case .readyToScan:
            return "Sẵn sàng quét trên điện thoại"
        case .scannedWaitingConfirmation:
            return "Đã quét — Xác nhận trên điện thoại"
        case .needSecondVerify:
            return "Cần xác minh bảo mật (MFA)"
        case .confirming:
            return "Đang đồng bộ tài khoản…"
        case .expired:
            return "Mã QR đã hết hạn"
        case .failed:
            return "Tạm dừng cấp mã QR"
        }
    }

    @ViewBuilder private var qrStateOverlay: some View {
        switch qr.step {
        case let .scannedWaitingConfirmation(_, nickname):
            VStack(spacing: 10) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(QishuiBrandTokens.sodaMint)

                Text(nickname ?? "Đã quét thành công")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(.black)
                    .lineLimit(1)

                Text("Chạm “Xác nhận đăng nhập” trên điện thoại")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.black.opacity(0.72))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
        case .needSecondVerify:
            VStack(spacing: 10) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(MusicTint.accent)

                Text("Hoàn tất xác minh trên trình duyệt")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)

                Button("Mở cửa sổ xác minh") {
                    qr.openSecondVerifyInBrowser()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(MusicTint.accent)
            }
        case .confirming:
            VStack(spacing: 10) {
                ProgressView()
                    .tint(.black)
                Text("Đang mở thư viện…")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.black)
            }
        case .expired:
            VStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.8))
                Button("Tạo mã mới") {
                    qr.startQRSession()
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
            }
        case let .failed(reason):
            VStack(spacing: 10) {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.78))
                Text(reason)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.black.opacity(0.78))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 14)
                HStack(spacing: 6) {
                    Button("Thử lại") {
                        qr.startQRSession()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(MusicTint.accent)

                    Button("Mở Web") {
                        showsWebLoginSheet = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        case .idle, .generating, .readyToScan:
            EmptyView()
        }
    }
}

// MARK: - Cookie Session Import Sheet

private struct DesktopCookieImportSheet: View {
    @ObservedObject var session: QishuiSession
    @Binding var cookieInput: String
    @Environment(\.dismiss) private var dismiss
    @State private var isVerifying = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Nhập Cookie Phiên Qishui")
                        .font(.system(size: 17, weight: .bold))
                    Text("Dán chuỗi Cookie (`sessionid=...; sid_tt=...` hoặc JSON) từ trình duyệt hoặc ứng dụng Qishui.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            TextEditor(text: $cookieInput)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 130)
                .padding(6)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                }

            if let err = session.lastError, !err.isEmpty {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(MusicTint.accent)
            }

            HStack {
                Button("Dán từ Clipboard") {
                    if let str = NSPasteboard.general.string(forType: .string) {
                        cookieInput = str
                    }
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Huỷ") { dismiss() }

                Button {
                    isVerifying = true
                    Task {
                        let ok = await session.signInWithCookieString(cookieInput)
                        isVerifying = false
                        if ok { dismiss() }
                    }
                } label: {
                    if isVerifying {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Đăng nhập")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .disabled(cookieInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isVerifying)
            }
        }
        .padding(24)
        .frame(width: 500)
    }
}

// MARK: - Interactive Web Passport Login Fallback Sheet

private struct DesktopWebPassportSheet: View {
    @ObservedObject var session: QishuiSession
    @Environment(\.dismiss) private var dismiss
    @State private var isChecking = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Đăng nhập qua cổng Web Qishui / Douyin")
                        .font(.system(size: 15, weight: .bold))
                    Text("Sau khi hoàn tất quét QR hoặc nhận mã SMS bên dưới, nhấn “Hoàn tất đồng bộ”.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Đóng") { dismiss() }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            QishuiInteractiveWebView(session: session) {
                dismiss()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            HStack {
                Spacer()
                Button {
                    isChecking = true
                    Task {
                        let ok = await session.qrController.harvestCookies(from: .default())
                        isChecking = false
                        if ok { dismiss() }
                    }
                } label: {
                    if isChecking {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Hoàn tất đồng bộ phiên")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 860, height: 600)
    }
}

private struct QishuiInteractiveWebView: NSViewRepresentable {
    let session: QishuiSession
    let onDetectedAuth: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session, onDetectedAuth: onDetectedAuth)
    }

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.customUserAgent =
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        wv.load(URLRequest(url: URL(string: "https://music.douyin.com/qishui/share/track?track_id=7076692864675088418")!))
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let session: QishuiSession
        let onDetectedAuth: () -> Void

        init(session: QishuiSession, onDetectedAuth: @escaping () -> Void) {
            self.session = session
            self.onDetectedAuth = onDetectedAuth
        }

        nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                let ok = await session.qrController.harvestCookies(
                    from: webView.configuration.websiteDataStore
                )
                if ok {
                    onDetectedAuth()
                }
            }
        }
    }
}
