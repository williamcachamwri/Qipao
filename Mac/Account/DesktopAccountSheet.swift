import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopAccountMark: View {
    @EnvironmentObject private var session: QipaoSession
    let size: CGFloat

    var body: some View {
        Group {
            if let photo = session.accountPhoto {
                Image(qipao: photo)
                    .resizable()
                    .scaledToFill()
                    .clipShape(Circle())
            } else if let url = session.profile?.bestAvatarURL {
                DesktopArtworkView(url: url, side: size, cornerRadius: size / 2)
                    .clipShape(Circle())
            } else {
                ZStack {
                    Circle().fill(MusicTint.accent.gradient)
                    Text(session.profile?.displayName.first.map { String($0).uppercased() } ?? tr("汽"))
                        .font(.system(size: max(11, size * 0.45), weight: .bold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct DesktopAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @State private var confirmsLogout = false
    @State private var isClaimingFreeVIP = false

    var body: some View {
        let _ = AppLocalization.shared.language

        VStack(spacing: 16) {
            // Coda-style Account Identity Header
            HStack(spacing: 13) {
                ZStack(alignment: .bottomTrailing) {
                    DesktopAccountMark(size: 54)
                        .overlay {
                            Circle()
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                        }
                        .shadow(color: .black.opacity(0.14), radius: 8, y: 3)

                    Circle()
                        .fill(Color(red: 0.298, green: 0.788, blue: 0.122))
                        .frame(width: 11, height: 11)
                        .overlay {
                            Circle()
                                .strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 2)
                        }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(session.profile?.displayName ?? tr("未登录"))
                            .font(.system(size: 15.5, weight: .semibold))
                            .lineLimit(1)

                        if session.vipTier != .none {
                            QipaoProfileVIPBadge(tier: session.vipTier, size: .small)
                        }
                    }

                    if let douyinID = session.profile?.douyinID, !douyinID.isEmpty {
                        Text(tr("抖音号：\(douyinID)"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(tr("汽水音乐云端已连接"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    dismiss()
                    model.ui.openProfile()
                } label: {
                    HStack(spacing: 4) {
                        Text(tr("主页"))
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)
                    }
                }
                .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 11, verticalPadding: 5, minHeight: 28))
                .help(tr("打开个人主页"))
            }

            // Stats Strip
            HStack(spacing: 22) {
                statPill(title: "关注", value: session.stats?.countFollowing ?? 0)
                statPill(title: "粉丝", value: session.stats?.countFollower ?? 0)
                statPill(title: "获赞", value: session.stats?.allCommentsLikedDetail?.count ?? 0)
                Spacer()
            }
            .padding(.horizontal, 2)

            vipStatusCard

            // Cloud & Local Counts Card
            VStack(spacing: 8) {
                countRow("我喜欢的音乐", systemImage: "heart.fill", tint: MusicTint.accent, value: DesktopPanes.favorites(model).count)
                countRow("收藏的视频", systemImage: "play.tv.fill", tint: .primary.opacity(0.75), value: catalog.savedVideoTracks(library: library).count)
                countRow("AI 创作歌曲", systemImage: "sparkles", tint: .primary.opacity(0.75), value: catalog.aiCreations.count)
                countRow("创建的歌单", systemImage: "music.note.list", tint: .primary.opacity(0.75), value: catalog.cloudPlaylists.count)
                countRow("已下载歌曲", systemImage: "arrow.down.circle.fill", tint: .primary.opacity(0.75), value: library.downloadedCount)
            }
            .padding(13)
            .surfaceLiquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            // Footer Actions
            SurfaceGlassContainer(spacing: 12) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Text(tr("完成"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 16, verticalPadding: 6, minHeight: 30))
                    .keyboardShortcut(.cancelAction)

                    Spacer()

                    Button(role: .destructive) {
                        confirmsLogout = true
                    } label: {
                        Label(tr("退出登录"), systemImage: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(MusicTint.accent)
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(tint: MusicTint.accent.opacity(0.24), horizontalPadding: 14, verticalPadding: 6, minHeight: 30))
                }
            }
        }
        .padding(20)
        .frame(width: 376)
        .task {
            if catalog.freeVIPStatus == nil {
                await catalog.refreshVIPBenefits()
            }
        }
        .confirmationDialog(
            tr("确定要退出汽水音乐登录吗？"),
            isPresented: $confirmsLogout,
            titleVisibility: .visible
        ) {
            Button(tr("退出登录"), role: .destructive) {
                dismiss()
                let appModel = model
                Task { await appModel.signOut() }
            }
            Button(tr("取消"), role: .cancel) {}
        } message: {
            Text(tr("当前账号的登录凭证、音频缓存与封面缓存将被清理。"))
        }
    }

    @ViewBuilder
    private var vipStatusCard: some View {
        let vip = catalog.freeVIPStatus
        let isActiveVIP = session.vipTier != .none || vip?.isVIP == true

        HStack(alignment: .center, spacing: 10) {
            Image(systemName: isActiveVIP ? "crown.fill" : "sparkles")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(QipaoBrandTokens.vipGold)
                .symbolEffect(.bounce, options: .speed(1.2), value: isClaimingFreeVIP)
                .frame(width: 32, height: 32)
                .background(QipaoBrandTokens.vipGold.opacity(0.14), in: .circle)

            VStack(alignment: .leading, spacing: 2) {
                Text(isActiveVIP ? tr("汽水 VIP 会员已开通") : tr("汽水会员权益"))
                    .font(.system(size: 12.5, weight: .semibold))

                if let exp = vip?.formattedExpiryDate {
                    let quotaSuffix: String = {
                        let total = vip?.totalDownloadQuota ?? 0
                        guard total > 0 else { return "" }
                        let rem = vip?.remainingDownloadQuota ?? 0
                        return " · \(tr("剩余下载")) \(rem)"
                    }()
                    Text(tr("有效期至 \(exp)") + quotaSuffix)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let days = vip?.totalRedeemDays, days > 0 {
                    Text(tr("累计已领取 \(days) 天免费畅听会员"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(tr("可尝试领取汽水每日免费 VIP 畅听权益"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 6)

            Button {
                guard !isClaimingFreeVIP else { return }
                isClaimingFreeVIP = true
                Task {
                    await catalog.claimFreeDailyVIP(session: session)
                    if !reduceMotion {
                        try? await Task.sleep(for: .milliseconds(180))
                    }
                    isClaimingFreeVIP = false
                }
            } label: {
                HStack(spacing: 4) {
                    if isClaimingFreeVIP {
                        ProgressView().controlSize(.mini)
                    }
                    Text(tr(isClaimingFreeVIP ? "领取中…" : "领取免费 VIP"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
            }
            .buttonStyle(
                SurfaceGlassPillButtonStyle(
                    prominent: true,
                    tint: MusicTint.accent,
                    horizontalPadding: 11,
                    verticalPadding: 5,
                    minHeight: 27
                )
            )
            .disabled(isClaimingFreeVIP)
        }
        .padding(12)
        .surfaceLiquidGlass(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func statPill(title: String, value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value.formatted())
                .font(.system(size: 14, weight: .bold).monospacedDigit())
            Text(tr(title))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
    }

    private func countRow(_ label: String, systemImage: String, tint: Color, value: Int) -> some View {
        HStack(spacing: 9) {
            Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 16)

            Text(tr(label))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            Spacer()

            Text(value.formatted())
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
    }
}

// MARK: - Shared Surface Liquid Glass Primitives (`macOS 26.0+` Native + `macOS 15.0` Optical Specular Fallback)

/// Groups neighboring Liquid Glass controls inside `GlassEffectContainer` on macOS 26.0+.
struct SurfaceGlassContainer<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

/// Applies native `.glassEffect` on macOS 26.0+ with a faithful Coda / Apple Music `.ultraThinMaterial` + specular rim fallback on macOS 15.0.
struct SurfaceLiquidGlassModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color? = nil
    var interactive: Bool = false
    var prominent: Bool = false
    var shadowRadius: CGFloat = 10
    var shadowY: CGFloat = 4

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), !reduceTransparency {
            if prominent {
                let effectiveTint = tint ?? MusicTint.accent
                if interactive {
                    content
                        .foregroundStyle(.white)
                        .glassEffect(.regular.tint(effectiveTint).interactive(), in: shape)
                } else {
                    content
                        .foregroundStyle(.white)
                        .glassEffect(.regular.tint(effectiveTint), in: shape)
                }
            } else if let tint {
                if interactive {
                    content.glassEffect(.regular.tint(tint.opacity(0.16)).interactive(), in: shape)
                } else {
                    content.glassEffect(.regular.tint(tint.opacity(0.16)), in: shape)
                }
            } else {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: shape)
                } else {
                    content.glassEffect(.regular, in: shape)
                }
            }
        } else {
            fallbackBody(content)
        }
        #else
        fallbackBody(content)
        #endif
    }

    @ViewBuilder
    private func fallbackBody(_ content: Content) -> some View {
        let isDark = colorScheme == .dark
        let topRim = isDark ? Color.white.opacity(0.28) : Color.white.opacity(0.62)
        let bottomRim = isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.08)

        content
            .foregroundStyle(prominent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            .background {
                ZStack {
                    if reduceTransparency {
                        shape.fill(Color(nsColor: .controlBackgroundColor))
                    } else {
                        shape.fill(.ultraThinMaterial)
                    }

                    if prominent {
                        shape.fill((tint ?? MusicTint.accent).opacity(0.88))
                    } else if let tint {
                        shape.fill(tint)
                    } else {
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDark ? 0.10 : 0.24),
                                    Color.white.opacity(isDark ? 0.02 : 0.05)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [topRim, bottomRim],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
                .allowsHitTesting(false)
            }
            .shadow(
                color: .black.opacity(shadowRadius > 0 ? (isDark ? 0.22 : 0.08) : 0),
                radius: shadowRadius,
                y: shadowY
            )
    }
}

extension View {
    func surfaceLiquidGlass<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false,
        prominent: Bool = false,
        shadowRadius: CGFloat = 10,
        shadowY: CGFloat = 4
    ) -> some View {
        modifier(
            SurfaceLiquidGlassModifier(
                shape: shape,
                tint: tint,
                interactive: interactive,
                prominent: prominent,
                shadowRadius: shadowRadius,
                shadowY: shadowY
            )
        )
    }

    /// Uses macOS 26.0+ `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)` with a Liquid Glass pill fallback on macOS 15.0.
    @ViewBuilder
    func surfaceNativeGlassButton(prominent: Bool = false, tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if prominent {
                if let tint {
                    self.buttonStyle(.glassProminent).tint(tint)
                } else {
                    self.buttonStyle(.glassProminent).tint(MusicTint.accent)
                }
            } else {
                if let tint {
                    self.buttonStyle(.glass).tint(tint)
                } else {
                    self.buttonStyle(.glass)
                }
            }
        } else {
            self.buttonStyle(SurfaceGlassPillButtonStyle(prominent: prominent, tint: tint))
        }
        #else
        self.buttonStyle(SurfaceGlassPillButtonStyle(prominent: prominent, tint: tint))
        #endif
    }
}

/// Tactile Capsule Liquid Glass ButtonStyle for actions, toolbar triggers, and secondary controls.
struct SurfaceGlassPillButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var tint: Color? = nil
    var horizontalPadding: CGFloat = 13
    var verticalPadding: CGFloat = 6.5
    var minHeight: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        SurfaceGlassPillButtonBody(
            configuration: configuration,
            prominent: prominent,
            tint: tint,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding,
            minHeight: minHeight
        )
    }
}

private struct SurfaceGlassPillButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let prominent: Bool
    let tint: Color?
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let minHeight: CGFloat

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    var body: some View {
        let scale: CGFloat = {
            guard !reduceMotion, isEnabled else { return 1.0 }
            if configuration.isPressed { return 0.96 }
            return isHovered ? 1.02 : 1.0
        }()

        let baseLabel = configuration.label
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minHeight: minHeight)
            .contentShape(.capsule)

        Group {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *), !reduceTransparency {
                if prominent {
                    baseLabel
                        .foregroundStyle(.white)
                        .background(
                            (tint ?? MusicTint.accent).opacity(isHovered ? 0.16 : 0.0),
                            in: .capsule
                        )
                        .glassEffect(.regular.tint(tint ?? MusicTint.accent).interactive(), in: .capsule)
                } else if let tint {
                    baseLabel
                        .background(Color.primary.opacity(isHovered ? 0.05 : 0.0), in: .capsule)
                        .glassEffect(.regular.tint(tint.opacity(0.16)).interactive(), in: .capsule)
                } else {
                    baseLabel
                        .background(Color.primary.opacity(isHovered ? 0.06 : 0.0), in: .capsule)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
            } else {
                fallbackCapsule(baseLabel)
            }
            #else
            fallbackCapsule(baseLabel)
            #endif
        }
        .opacity(isEnabled ? 1.0 : 0.48)
        .scaleEffect(scale)
        .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.12), value: configuration.isPressed)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.0), value: isHovered)
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private func fallbackCapsule<Content: View>(_ content: Content) -> some View {
        let isDark = colorScheme == .dark
        content
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .background {
                ZStack {
                    if reduceTransparency {
                        Capsule().fill(Color(nsColor: .controlBackgroundColor))
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                    }

                    if prominent {
                        Capsule().fill((tint ?? MusicTint.accent).opacity(isHovered ? 0.96 : 0.88))
                    } else if let tint {
                        Capsule().fill(tint)
                    } else {
                        Capsule().fill(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isHovered ? (isDark ? 0.16 : 0.34) : (isDark ? 0.09 : 0.20)),
                                    Color.white.opacity(isDark ? 0.02 : 0.05)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(prominent ? 0.42 : (isDark ? 0.30 : 0.62)),
                                Color.white.opacity(isDark ? 0.07 : 0.14)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(
                color: (prominent ? (tint ?? MusicTint.accent) : .black).opacity(isHovered ? 0.22 : 0.10),
                radius: isHovered ? 10 : 5,
                y: isHovered ? 4 : 2
            )
    }
}

/// Circular Liquid Glass ButtonStyle matching Coda v0.1.4 action circles (`32–44pt`) and utility icon buttons.
struct SurfaceGlassCircleButtonStyle: ButtonStyle {
    var size: CGFloat = 34
    var tint: Color? = nil
    var prominent: Bool = false
    var onDarkBackdrop: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        SurfaceGlassCircleButtonBody(
            configuration: configuration,
            size: size,
            tint: tint,
            prominent: prominent,
            onDarkBackdrop: onDarkBackdrop
        )
    }
}

private struct SurfaceGlassCircleButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let size: CGFloat
    let tint: Color?
    let prominent: Bool
    let onDarkBackdrop: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    var body: some View {
        let scale: CGFloat = {
            guard !reduceMotion, isEnabled else { return 1.0 }
            if configuration.isPressed { return 0.92 }
            return isHovered ? 1.05 : 1.0
        }()

        let core = configuration.label
            .frame(width: size, height: size)
            .contentShape(.circle)

        Group {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *), !reduceTransparency {
                if prominent {
                    core
                        .foregroundStyle(.white)
                        .glassEffect(.regular.tint(tint ?? MusicTint.accent).interactive(), in: .circle)
                } else if onDarkBackdrop {
                    core
                        .background(.white.opacity(isHovered ? 0.14 : 0.04), in: .circle)
                        .glassEffect(.clear.interactive(), in: .circle)
                } else if let tint {
                    core
                        .background(Color.primary.opacity(isHovered ? 0.06 : 0.0), in: .circle)
                        .glassEffect(.regular.tint(tint.opacity(0.16)).interactive(), in: .circle)
                } else {
                    core
                        .background(Color.primary.opacity(isHovered ? 0.06 : 0.0), in: .circle)
                        .glassEffect(.regular.interactive(), in: .circle)
                }
            } else {
                fallbackCircle(core)
            }
            #else
            fallbackCircle(core)
            #endif
        }
        .opacity(isEnabled ? 1.0 : 0.42)
        .scaleEffect(scale)
        .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.14), value: configuration.isPressed)
        .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.0), value: isHovered)
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private func fallbackCircle<Content: View>(_ content: Content) -> some View {
        let isDark = colorScheme == .dark || onDarkBackdrop
        content
            .background {
                ZStack {
                    if reduceTransparency {
                        Circle().fill(Color(nsColor: .controlBackgroundColor))
                    } else {
                        Circle().fill(.ultraThinMaterial)
                    }
                    if prominent {
                        Circle().fill((tint ?? MusicTint.accent).opacity(isHovered ? 0.96 : 0.88))
                    } else if let tint {
                        Circle().fill(tint)
                    } else {
                        Circle().fill(Color.white.opacity(isHovered ? (isDark ? 0.18 : 0.36) : (isDark ? 0.08 : 0.18)))
                    }
                }
            }
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.32 : 0.62),
                                Color.white.opacity(isDark ? 0.08 : 0.16)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(color: .black.opacity(isHovered ? 0.18 : 0.08), radius: isHovered ? 8 : 4, y: 2)
    }
}

/// Coda v0.1.4 Wide Primary Capsule ButtonStyle: high-contrast inverse solid/glass capsule (`▶ 播放` / `开始创作`).
struct SurfaceCodaPrimaryPlayButtonStyle: ButtonStyle {
    var minWidth: CGFloat = 128
    var height: CGFloat = 40
    var usesAccentFill: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        SurfaceCodaPrimaryPlayButtonBody(
            configuration: configuration,
            minWidth: minWidth,
            height: height,
            usesAccentFill: usesAccentFill
        )
    }
}

private struct SurfaceCodaPrimaryPlayButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let minWidth: CGFloat
    let height: CGFloat
    let usesAccentFill: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    var body: some View {
        let isDark = colorScheme == .dark
        let scale: CGFloat = {
            guard !reduceMotion, isEnabled else { return 1.0 }
            if configuration.isPressed { return 0.96 }
            return isHovered ? 1.025 : 1.0
        }()

        let fgColor: Color = usesAccentFill
            ? .white
            : (isDark ? Color(red: 0.06, green: 0.065, blue: 0.08) : .white)
        let bgFill: Color = usesAccentFill
            ? MusicTint.accent
            : (isDark ? Color.white : Color(red: 0.055, green: 0.06, blue: 0.075))

        let core = configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(fgColor)
            .padding(.horizontal, 22)
            .frame(minWidth: minWidth, minHeight: height)
            .contentShape(.capsule)

        Group {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *), usesAccentFill, !reduceTransparency {
                core
                    .glassEffect(.regular.tint(MusicTint.accent).interactive(), in: .capsule)
            } else {
                codaCapsule(core, bgFill: bgFill, isDark: isDark)
            }
            #else
            codaCapsule(core, bgFill: bgFill, isDark: isDark)
            #endif
        }
        .opacity(isEnabled ? 1.0 : 0.45)
        .scaleEffect(scale)
        .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.12), value: configuration.isPressed)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.0), value: isHovered)
        .onHover { isHovered = $0 }
    }

    private func codaCapsule<Content: View>(_ content: Content, bgFill: Color, isDark: Bool) -> some View {
        content
            .background {
                ZStack {
                    Capsule().fill(bgFill.opacity(isHovered ? 0.92 : 1.0))
                    Capsule().fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark && !usesAccentFill ? 0.0 : 0.20),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        Color.white.opacity(usesAccentFill ? 0.34 : (isDark ? 0.45 : 0.16)),
                        lineWidth: 0.75
                    )
            }
            .shadow(
                color: (usesAccentFill ? MusicTint.accent : .black).opacity(isHovered ? 0.26 : 0.14),
                radius: isHovered ? 14 : 8,
                y: isHovered ? 5 : 3
            )
    }
}

/// Liquid Glass Chip ButtonStyle for search suggestions, filter pills, `#hashtags`, and AI preset prompts.
struct SurfaceGlassChipButtonStyle: ButtonStyle {
    var isSelected: Bool = false
    var tint: Color = MusicTint.accent
    var horizontalPadding: CGFloat = 12
    var verticalPadding: CGFloat = 5.5

    func makeBody(configuration: Configuration) -> some View {
        SurfaceGlassChipButtonBody(
            configuration: configuration,
            isSelected: isSelected,
            tint: tint,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }
}

private struct SurfaceGlassChipButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isSelected: Bool
    let tint: Color
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovered = false

    var body: some View {
        let scale: CGFloat = {
            guard !reduceMotion, isEnabled else { return 1.0 }
            if configuration.isPressed { return 0.95 }
            return isHovered ? 1.03 : 1.0
        }()

        let core = configuration.label
            .foregroundStyle(isSelected ? Color.white : Color.primary.opacity(isHovered ? 0.98 : 0.86))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .contentShape(.capsule)

        Group {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *), !reduceTransparency {
                if isSelected {
                    core.glassEffect(.regular.tint(tint).interactive(), in: .capsule)
                } else {
                    core
                        .background(Color.primary.opacity(isHovered ? 0.055 : 0.0), in: .capsule)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
            } else {
                fallbackChip(core)
            }
            #else
            fallbackChip(core)
            #endif
        }
        .opacity(isEnabled ? 1.0 : 0.45)
        .scaleEffect(scale)
        .animation(reduceMotion ? nil : .spring(duration: 0.18, bounce: 0.10), value: configuration.isPressed)
        .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.0), value: isHovered)
        .onHover { isHovered = $0 }
    }

    private func fallbackChip<Content: View>(_ content: Content) -> some View {
        let isDark = colorScheme == .dark
        return content
            .background {
                ZStack {
                    if isSelected {
                        Capsule().fill(tint)
                    } else if reduceTransparency {
                        Capsule().fill(Color.primary.opacity(isHovered ? 0.10 : 0.06))
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                        Capsule().fill(Color.primary.opacity(isHovered ? 0.07 : 0.03))
                    }
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        isSelected
                            ? Color.white.opacity(0.32)
                            : Color.white.opacity(isDark ? 0.18 : 0.50),
                        lineWidth: 0.65
                    )
            }
            .shadow(
                color: (isSelected ? tint : .black).opacity(isSelected ? 0.22 : (isHovered ? 0.09 : 0.03)),
                radius: isHovered ? 6 : 3,
                y: 1.5
            )
    }
}

/// Interactive Liquid Glass Row / Card ButtonStyle for clickable list items, stat triggers, and settings rows.
struct SurfaceGlassRowButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 10
    var showsHoverSurface: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        SurfaceGlassRowButtonBody(
            configuration: configuration,
            cornerRadius: cornerRadius,
            showsHoverSurface: showsHoverSurface
        )
    }
}

private struct SurfaceGlassRowButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let cornerRadius: CGFloat
    let showsHoverSurface: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        let scale: CGFloat = {
            guard !reduceMotion, isEnabled else { return 1.0 }
            return configuration.isPressed ? 0.988 : 1.0
        }()

        configuration.label
            .background {
                if showsHoverSurface && (isHovered || configuration.isPressed) && isEnabled {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(Color.primary.opacity(configuration.isPressed ? 0.08 : 0.048))
                        .overlay {
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                        }
                }
            }
            .scaleEffect(scale)
            .animation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0.0), value: configuration.isPressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
            .onHover { isHovered = $0 }
    }
}
