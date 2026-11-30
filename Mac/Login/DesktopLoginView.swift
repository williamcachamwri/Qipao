import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Minimalist macOS QR Login container (`396×468`) upgraded with concentric Liquid Glass framing,
/// optical-white scannable QR plinth, and tactile spring micro-interactions.
struct DesktopLoginView: View {
    @ObservedObject var session: QipaoSession
    @ObservedObject private var qr: QipaoPassportQRController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorScheme) private var colorScheme

    @State private var refreshSpinCount = 0

    init(session: QipaoSession) {
        self.session = session
        self.qr = session.qrController
    }

    private var shortLanguageCode: String {
        switch AppLocalization.shared.language {
        case .zhHans: "简"
        case .zhHant: "繁"
        case .en: "EN"
        }
    }

    var body: some View {
        @Bindable var appLoc = AppLocalization.shared

        ZStack {
            studioBackdrop

            VStack(spacing: 0) {
                topUtilityBar(language: $appLoc.language)

                Spacer(minLength: 12)

                editorialHeader

                Spacer(minLength: 18)

                opticalQRStage

                Spacer(minLength: 20)

                editorialFooter

                Spacer(minLength: 12)
            }
            .padding(.bottom, 20)
            .frame(
                width: QipaoLoginMetrics.windowWidth,
                height: QipaoLoginMetrics.windowHeight
            )
        }
        .environment(\.locale, appLoc.language.locale)
        .opacity(appearsActive ? 1.0 : 0.90)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background {
            DesktopLoginWindowConfiguration()
                .allowsHitTesting(false)
        }
    }

    // MARK: - Ambient Studio Canvas

    private var studioBackdrop: some View {
        ZStack {
            (colorScheme == .dark
                ? Color(red: 0.062, green: 0.065, blue: 0.078)
                : Color(red: 0.955, green: 0.958, blue: 0.968))

            RadialGradient(
                colors: [
                    MusicTint.accent.opacity(colorScheme == .dark ? 0.11 : 0.07),
                    Color.clear
                ],
                center: .top,
                startRadius: 12,
                endRadius: 290
            )
        }
        .ignoresSafeArea()
    }

    // MARK: - Top Utility Bar (Traffic Lights Left · Liquid Glass Language Capsule Right)

    private func topUtilityBar(language: Binding<AppLanguage>) -> some View {
        HStack {
            Spacer(minLength: 76)

            Menu {
                ForEach(AppLanguage.allCases) { lang in
                    Button {
                        language.wrappedValue = lang
                    } label: {
                        HStack {
                            Text(lang.nativeTitle)
                            if language.wrappedValue == lang {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4.5) {
                    Image(systemName: "globe")
                        .font(.system(size: 11, weight: .medium))
                    Text(shortLanguageCode)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .contentShape(.capsule)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .surfaceLiquidGlass(in: Capsule(), interactive: true, shadowRadius: 4, shadowY: 2)
            .help(tr("界面语言"))
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .frame(height: 36)
    }

    // MARK: - Editorial Header

    private var editorialHeader: some View {
        VStack(spacing: 7) {
            Text("气泡音")
                .font(.system(size: 24, weight: .semibold))
                .kerning(-0.6)
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text(subtitleText)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 310)
                .frame(minHeight: 32, alignment: .top)
                .contentTransition(reduceMotion ? .identity : .opacity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: subtitleText)
        }
        .padding(.horizontal, QipaoLoginMetrics.cardPadding)
    }

    private var subtitleText: String {
        if let err = session.lastError, !err.isEmpty {
            return tr(err)
        }
        switch qr.step {
        case .idle, .generating:
            return tr("正在获取登录二维码…")
        case .readyToScan:
            return tr("使用汽水音乐或抖音扫码登录")
        case .scannedWaitingConfirmation:
            return tr("已扫码，请在手机上确认登录")
        case .needSecondVerify:
            return tr("请在浏览器中完成账号安全验证")
        case .confirming:
            return tr("正在同步个人音乐资料库…")
        case .expired:
            return tr("二维码已过期，点击重新获取")
        case .failed:
            return tr("二维码加载失败，请重试")
        }
    }

    // MARK: - Concentric Liquid Glass + Optical QR Plinth

    private var opticalQRStage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: QipaoLoginMetrics.qrCornerRadius, style: .continuous)
                .fill(.white)
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.30 : 0.08),
                    radius: 18,
                    y: 7
                )
                .overlay {
                    RoundedRectangle(cornerRadius: QipaoLoginMetrics.qrCornerRadius, style: .continuous)
                        .strokeBorder(.black.opacity(0.065), lineWidth: 0.5)
                }

            if let image = qr.qrImage {
                Image(nsImage: image)
                    .interpolation(.high)
                    .resizable()
                    .scaledToFit()
                    .frame(
                        width: QipaoLoginMetrics.qrImageSide,
                        height: QipaoLoginMetrics.qrImageSide
                    )
                    .blur(radius: shouldVeilQR ? 7 : 0)
                    .opacity(shouldVeilQR ? 0.14 : 1)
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
            width: QipaoLoginMetrics.qrBoxSide,
            height: QipaoLoginMetrics.qrBoxSide
        )
        .padding(8)
        .surfaceLiquidGlass(
            in: RoundedRectangle(cornerRadius: QipaoLoginMetrics.qrCornerRadius + 8, style: .continuous),
            shadowRadius: 16,
            shadowY: 8
        )
        .animation(reduceMotion ? nil : QipaoLoginMetrics.stateSpring, value: qr.step)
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
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(QipaoBrandTokens.sodaMint)
                    .symbolEffect(.bounce, options: .speed(1.2), value: qr.step)

                Text(nickname ?? tr("扫码成功"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.92))
                    .lineLimit(1)

                Text(tr("请在手机上点击确认登录"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.black.opacity(0.55))
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 18)

        case .needSecondVerify:
            VStack(spacing: 12) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 25, weight: .medium))
                    .foregroundStyle(.black.opacity(0.84))

                Text(tr("需要完成安全验证"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.black.opacity(0.88))
                    .multilineTextAlignment(.center)

                qrPlinthActionPill(title: tr("打开浏览器验证"), symbol: "safari") {
                    qr.openSecondVerifyInBrowser()
                }
            }
            .padding(.horizontal, 18)

        case .confirming:
            VStack(spacing: 9) {
                ProgressView()
                    .controlSize(.regular)
                    .environment(\.colorScheme, .light)

                Text(tr("正在登录…"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.black.opacity(0.74))
            }

        case .expired:
            VStack(spacing: 12) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.black.opacity(0.72))

                Text(tr("二维码已过期"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.black.opacity(0.66))

                qrPlinthActionPill(title: tr("刷新二维码"), symbol: "arrow.clockwise") {
                    refreshSpinCount += 1
                    qr.startQRSession()
                }
            }

        case let .failed(reason):
            VStack(spacing: 11) {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(.black.opacity(0.74))

                Text(tr(reason))
                    .font(.system(size: 11))
                    .foregroundStyle(.black.opacity(0.64))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, 16)

                qrPlinthActionPill(title: tr("重试"), symbol: "arrow.clockwise") {
                    refreshSpinCount += 1
                    qr.startQRSession()
                }
            }

        case .idle, .generating, .readyToScan:
            EmptyView()
        }
    }

    private func qrPlinthActionPill(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(
            SurfaceGlassPillButtonStyle(
                prominent: true,
                tint: MusicTint.accent,
                horizontalPadding: 14,
                verticalPadding: 5.5,
                minHeight: 28
            )
        )
    }

    // MARK: - Liquid Glass Refresh Action

    private var editorialFooter: some View {
        Button {
            refreshSpinCount += 1
            qr.startQRSession()
        } label: {
            HStack(spacing: 5.5) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.rotate, options: .speed(1.3), value: refreshSpinCount)
                Text(tr("刷新二维码"))
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(
            SurfaceGlassPillButtonStyle(
                horizontalPadding: 15,
                verticalPadding: 5.5,
                minHeight: 29
            )
        )
        .keyboardShortcut("r", modifiers: [.command])
        .disabled(session.isBusy || qr.step == .generating || qr.step == .confirming)
        .help(tr("刷新二维码（⌘R）"))
        .padding(.horizontal, QipaoLoginMetrics.cardPadding)
    }
}

// MARK: - Compact Login Window Sizing & Restoration

/// Sizes the host `NSWindow` tightly around the `396×468` QR container while logged out,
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
        if !context.coordinator.hasInstalledWindow,
           let liveWindow = DesktopWindowLifetime.liveWindow(nsView.window) {
            context.coordinator.attach(to: liveWindow)
        }
    }

    static func dismantleNSView(_ nsView: DesktopMainWindowProbe, coordinator: Coordinator) {
        nsView.windowDidChange = nil
        coordinator.restoreWorkspaceGeometry()
    }

    @MainActor
    final class Coordinator {
        private weak var installedWindow: NSWindow?
        var hasInstalledWindow: Bool { installedWindow != nil }
        private var windowCloseObserver: NSObjectProtocol?
        private var savedWorkspaceSize: NSSize?

        func attach(to window: NSWindow?) {
            guard let window = DesktopWindowLifetime.liveWindow(window),
                  installedWindow !== window else { return }
            if let windowCloseObserver {
                NotificationCenter.default.removeObserver(windowCloseObserver)
            }
            installedWindow = window
            windowCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.detachWithoutRestoring()
                }
            }

            if window.frame.width > 640 {
                savedWorkspaceSize = window.contentRect(forFrameRect: window.frame).size
            }

            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            if !window.styleMask.contains(.fullScreen) {
                window.styleMask.remove(.resizable)
            }

            let targetContentSize = NSSize(
                width: QipaoLoginMetrics.windowWidth,
                height: QipaoLoginMetrics.windowHeight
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

        private func detachWithoutRestoring() {
            if let windowCloseObserver {
                NotificationCenter.default.removeObserver(windowCloseObserver)
            }
            windowCloseObserver = nil
            installedWindow = nil
        }

        func restoreWorkspaceGeometry() {
            if let windowCloseObserver {
                NotificationCenter.default.removeObserver(windowCloseObserver)
            }
            windowCloseObserver = nil
            guard let window = DesktopWindowLifetime.liveWindow(installedWindow) else {
                installedWindow = nil
                return
            }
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
