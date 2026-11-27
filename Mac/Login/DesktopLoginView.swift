import AppKit
import QishuiCore
import SwiftUI
import TelegramDesignSystem

/// Minimalist, native Apple HIG macOS QR Login container.
///
/// When unauthenticated, the window itself sizes cleanly to this single compact `376×416` translucent macOS
/// container (`thickMaterial`), adapting naturally to Light and Dark Mode, and smoothly expands to the full
/// music workspace upon QR confirmation.
struct DesktopLoginView: View {
    @ObservedObject var session: QishuiSession
    @ObservedObject private var qr: QishuiPassportQRController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive

    @State private var isHoveringRefresh = false

    init(session: QishuiSession) {
        self.session = session
        self.qr = session.qrController
    }

    var body: some View {
        VStack(spacing: 0) {
            headerSection
                .padding(.top, 14)

            Spacer(minLength: 16)

            qrPedestal

            Spacer(minLength: 16)

            refreshControl
        }
        .padding(.horizontal, QishuiLoginMetrics.cardPadding)
        .padding(.bottom, 24)
        .frame(
            width: QishuiLoginMetrics.windowWidth,
            height: QishuiLoginMetrics.windowHeight
        )
        .opacity(appearsActive ? 1.0 : 0.88)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background {
            DesktopLoginWindowConfiguration()
                .allowsHitTesting(false)
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(spacing: 10) {
            DoniLogo(side: 44)
                .shadow(color: .black.opacity(0.10), radius: 8, y: 3)

            VStack(spacing: 4) {
                Text("Qishui Music")
                    .font(.system(size: 19, weight: .semibold))
                    .kerning(-0.3)
                    .foregroundStyle(.primary)

                Text(subtitleText)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(height: 32, alignment: .top)
            }
        }
    }

    private var subtitleText: String {
        if let err = session.lastError, !err.isEmpty {
            return err
        }
        switch qr.step {
        case .idle, .generating:
            return "Đang khởi tạo mã đăng nhập…"
        case .readyToScan:
            return "Mở 汽水音乐 hoặc 抖音 và quét mã QR"
        case .scannedWaitingConfirmation:
            return "Đã quét — xác nhận đăng nhập trên điện thoại"
        case .needSecondVerify:
            return "Hoàn tất xác minh bảo mật trên trình duyệt"
        case .confirming:
            return "Đang đồng bộ thư viện của bạn…"
        case .expired:
            return "Mã QR đã hết hạn, nhấn để tạo mã mới"
        case .failed:
            return "Không thể tải mã QR lúc này"
        }
    }

    // MARK: - Optical QR Pedestal

    private var qrPedestal: some View {
        ZStack {
            RoundedRectangle(cornerRadius: QishuiLoginMetrics.qrCornerRadius, style: .continuous)
                .fill(.white)
                .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
                .overlay {
                    RoundedRectangle(cornerRadius: QishuiLoginMetrics.qrCornerRadius, style: .continuous)
                        .strokeBorder(.black.opacity(0.06), lineWidth: 0.5)
                }

            if let image = qr.qrImage {
                Image(nsImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(
                        width: QishuiLoginMetrics.qrImageSide,
                        height: QishuiLoginMetrics.qrImageSide
                    )
                    .blur(radius: shouldVeilQR ? 6 : 0)
                    .opacity(shouldVeilQR ? 0.16 : 1)
            } else if case .failed = qr.step {
                EmptyView()
            } else {
                ProgressView()
                    .controlSize(.regular)
                    .environment(\.colorScheme, .light)
            }

            stateOverlay
        }
        .frame(
            width: QishuiLoginMetrics.qrBoxSide,
            height: QishuiLoginMetrics.qrBoxSide
        )
        .animation(reduceMotion ? nil : QishuiLoginMetrics.stateSpring, value: qr.step)
    }

    private var shouldVeilQR: Bool {
        switch qr.step {
        case .scannedWaitingConfirmation, .needSecondVerify, .confirming, .expired, .failed:
            return true
        case .idle, .generating, .readyToScan:
            return false
        }
    }

    @ViewBuilder private var stateOverlay: some View {
        switch qr.step {
        case let .scannedWaitingConfirmation(_, nickname):
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.black.opacity(0.86))

                Text(nickname ?? "Đã quét mã")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.9))
                    .lineLimit(1)

                Text("Xác nhận trên điện thoại")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.black.opacity(0.56))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 18)

        case .needSecondVerify:
            VStack(spacing: 10) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.black.opacity(0.82))

                Text("Yêu cầu xác minh bảo mật")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.88))
                    .multilineTextAlignment(.center)

                Button("Mở trình duyệt") {
                    qr.openSecondVerifyInBrowser()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .environment(\.colorScheme, .light)
            }
            .padding(.horizontal, 18)

        case .confirming:
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.regular)
                    .environment(\.colorScheme, .light)

                Text("Đang đăng nhập…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.black.opacity(0.72))
            }

        case .expired:
            VStack(spacing: 10) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.black.opacity(0.72))

                Button("Tạo mã mới") {
                    qr.startQRSession()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .environment(\.colorScheme, .light)
            }

        case let .failed(reason):
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(.black.opacity(0.72))

                Text(reason)
                    .font(.system(size: 11))
                    .foregroundStyle(.black.opacity(0.66))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 16)

                Button("Thử lại") {
                    qr.startQRSession()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .environment(\.colorScheme, .light)
            }

        case .idle, .generating, .readyToScan:
            EmptyView()
        }
    }

    // MARK: - Refresh Control

    private var refreshControl: some View {
        Button {
            qr.startQRSession()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                Text("Làm mới mã")
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(isHoveringRefresh ? .primary : .secondary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("r", modifiers: [.command])
        .disabled(session.isBusy || qr.step == .generating || qr.step == .confirming)
        .onHover { isHoveringRefresh = $0 }
        .help("Làm mới mã QR (⌘R)")
    }
}

// MARK: - Compact Login Window Sizing & Restoration

/// Sizes the host `NSWindow` tightly around the `376×416` QR container while logged out,
/// and smoothly restores the `1272×680` resizable workspace geometry when sign-in completes.
private struct DesktopLoginWindowConfiguration: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> DesktopMainWindowProbe {
        let probe = DesktopMainWindowProbe()
        probe.windowDidChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return probe
    }

    func updateNSView(_ nsView: DesktopMainWindowProbe, context: Context) {
        context.coordinator.attach(to: nsView.window)
    }

    static func dismantleNSView(_ nsView: DesktopMainWindowProbe, coordinator: Coordinator) {
        nsView.windowDidChange = nil
        coordinator.restoreWorkspaceGeometry()
    }

    @MainActor
    final class Coordinator {
        private weak var installedWindow: NSWindow?
        private var savedWorkspaceSize: NSSize?

        func attach(to window: NSWindow?) {
            guard let window, installedWindow !== window else { return }
            installedWindow = window

            if window.frame.width > 640 {
                savedWorkspaceSize = window.contentRect(forFrameRect: window.frame).size
            }

            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            if !window.styleMask.contains(.fullScreen) {
                window.styleMask.remove(.resizable)
            }

            let targetContentSize = NSSize(
                width: QishuiLoginMetrics.windowWidth,
                height: QishuiLoginMetrics.windowHeight
            )
            window.contentMinSize = targetContentSize
            window.contentMaxSize = targetContentSize

            let currentFrame = window.frame
            let targetFrameSize = window.frameRect(
                forContentRect: NSRect(origin: .zero, size: targetContentSize)
            ).size
            let screenFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
            let originX = (screenFrame?.midX ?? currentFrame.midX) - targetFrameSize.width / 2
            let originY = (screenFrame?.midY ?? currentFrame.midY) - targetFrameSize.height / 2
            let nextFrame = NSRect(origin: NSPoint(x: round(originX), y: round(originY)), size: targetFrameSize)

            if currentFrame.size != targetFrameSize {
                window.setFrame(nextFrame, display: true, animate: false)
            }
        }

        func restoreWorkspaceGeometry() {
            guard let window = installedWindow else { return }
            installedWindow = nil

            window.styleMask.insert(.resizable)
            window.isMovableByWindowBackground = false
            window.contentMaxSize = NSSize(
                width: CGFloat.greatestFiniteMagnitude,
                height: CGFloat.greatestFiniteMagnitude
            )
            window.contentMinSize = NSSize(
                width: DesktopMainWindowMetrics.minimumContentWidth,
                height: DesktopMainWindowMetrics.minimumContentHeight
            )

            guard !window.styleMask.contains(.fullScreen) else { return }
            let targetContent = savedWorkspaceSize ?? NSSize(width: 1_272, height: 680)
            let targetFrameSize = window.frameRect(
                forContentRect: NSRect(origin: .zero, size: targetContent)
            ).size
            let current = window.frame
            let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
            var originX = current.midX - targetFrameSize.width / 2
            var originY = current.midY - targetFrameSize.height / 2
            if let screen {
                originX = min(max(originX, screen.minX), max(screen.minX, screen.maxX - targetFrameSize.width))
                originY = min(max(originY, screen.minY), max(screen.minY, screen.maxY - targetFrameSize.height))
            }
            let expanded = NSRect(
                origin: NSPoint(x: round(originX), y: round(originY)),
                size: targetFrameSize
            )
            window.setFrame(expanded, display: true, animate: true)
        }
    }
}
