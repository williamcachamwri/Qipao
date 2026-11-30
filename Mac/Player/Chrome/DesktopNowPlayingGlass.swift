import SwiftUI
import TelegramDesignSystem

// MARK: - Native macOS 26+ Liquid Glass Container Wrapper

/// Groups neighboring Liquid Glass controls inside `GlassEffectContainer` on macOS 26+
/// for single-pass Metal refraction and organic proximity morphing, passing through cleanly on macOS 15.
struct PlayerLiquidGlassGroup<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder let content: () -> Content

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

// MARK: - Now Playing Dark-Stage Liquid Glass Modifiers (100% Source-Compatible)

struct DesktopNowPlayingGlassCapsule: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var tint: Color? = nil
    var isInteractive: Bool = true

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let base: Glass = .clear
            let tinted = tint.map { base.tint($0) } ?? base
            let resolved = isInteractive ? tinted.interactive() : tinted
            content
                .onHover { hovering in
                    withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80)) {
                        isHovered = hovering
                    }
                }
                .background(
                    .white.opacity(isHovered ? 0.13 : 0.03),
                    in: .capsule
                )
                .scaleEffect(isHovered && isInteractive && !reduceMotion ? 1.025 : 1.0)
                .glassEffect(resolved, in: .capsule)
        } else {
            fallbackCapsule(content)
        }
        #else
        fallbackCapsule(content)
        #endif
    }

    private func fallbackCapsule(_ content: Content) -> some View {
        content
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.80)) {
                    isHovered = hovering
                }
            }
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial.opacity(0.45))
                    if let tint {
                        Capsule().fill(tint.opacity(0.24))
                    }
                    Capsule().fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(isHovered ? 0.22 : 0.14),
                                .white.opacity(isHovered ? 0.08 : 0.03),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isHovered ? 0.48 : 0.34),
                                .white.opacity(0.12),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
            .scaleEffect(isHovered && isInteractive && !reduceMotion ? 1.025 : 1.0)
    }
}

struct DesktopNowPlayingCircularGlass: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var tint: Color? = nil
    var isInteractive: Bool = true

    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let base: Glass = .clear
            let tinted = tint.map { base.tint($0) } ?? base
            let resolved = isInteractive ? tinted.interactive() : tinted
            content
                .contentShape(.circle)
                .onHover { hovering in
                    withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78)) {
                        isHovered = hovering
                    }
                }
                .background(
                    .white.opacity(isHovered ? 0.14 : 0.03),
                    in: .circle
                )
                .scaleEffect(isHovered && isInteractive && !reduceMotion ? 1.04 : 1.0)
                .glassEffect(resolved, in: .circle)
        } else {
            fallbackCircle(content)
        }
        #else
        fallbackCircle(content)
        #endif
    }

    private func fallbackCircle(_ content: Content) -> some View {
        content
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78)) {
                    isHovered = hovering
                }
            }
            .background {
                ZStack {
                    Circle().fill(.ultraThinMaterial.opacity(0.45))
                    if let tint {
                        Circle().fill(tint.opacity(0.24))
                    }
                    Circle().fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(isHovered ? 0.22 : 0.14),
                                .white.opacity(0.03),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isHovered ? 0.48 : 0.34),
                                .white.opacity(0.12),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
            .scaleEffect(isHovered && isInteractive && !reduceMotion ? 1.04 : 1.0)
            .contentShape(.circle)
    }
}

// MARK: - Tactile Liquid Glass Button Styles (Coda × Apple Music macOS 26 Tahoe)

/// Circular Liquid Glass icon button style used across the Bottom Mini-Player, Inspector headers,
/// Now Playing controls, Lightbox gallery, and Studio sheets.
struct PlayerGlassCircleButtonStyle: ButtonStyle {
    var size: CGFloat = 34
    var tint: Color? = nil
    var isSelected: Bool = false
    var overDarkBackdrop: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        PlayerGlassCircleButtonBody(
            configuration: configuration,
            size: size,
            tint: tint,
            isSelected: isSelected,
            overDarkBackdrop: overDarkBackdrop
        )
    }
}

private struct PlayerGlassCircleButtonBody: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let size: CGFloat
    let tint: Color?
    let isSelected: Bool
    let overDarkBackdrop: Bool

    private var effectiveTint: Color? {
        if let tint { return tint }
        return isSelected ? MusicTint.accent : nil
    }

    private var scale: CGFloat {
        guard !reduceMotion, isEnabled else { return 1.0 }
        if configuration.isPressed { return 0.92 }
        if isHovered { return 1.05 }
        return 1.0
    }

    var body: some View {
        styledContent
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.42)
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.74),
                value: configuration.isPressed
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.78),
                value: isHovered
            )
            .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var styledContent: some View {
        if isSelected {
            let fill = overDarkBackdrop ? Color.white.opacity(0.92) : MusicTint.accent
            let fg = overDarkBackdrop ? Color(rgb: 0x0D0E11) : MusicTint.onAccent
            configuration.label
                .foregroundStyle(fg)
                .frame(width: size, height: size)
                .background(fill, in: .circle)
                .contentShape(.circle)
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                let base: Glass = overDarkBackdrop ? .clear : .regular
                let tinted = effectiveTint.map { base.tint($0.opacity(0.12)) } ?? base
                configuration.label
                    .foregroundStyle(overDarkBackdrop ? AnyShapeStyle(Color.white.opacity(0.88)) : AnyShapeStyle(.primary))
                    .frame(width: size, height: size)
                    .background(
                        (overDarkBackdrop ? Color.white : Color.primary).opacity(
                            configuration.isPressed ? 0.14 : (isHovered ? 0.08 : 0.0)
                        ),
                        in: .circle
                    )
                    .contentShape(.circle)
                    .glassEffect(tinted.interactive(), in: .circle)
            } else {
                fallbackCircle
            }
            #else
            fallbackCircle
            #endif
        }
    }

    private var fallbackCircle: some View {
        let isDark = overDarkBackdrop || colorScheme == .dark
        return configuration.label
            .frame(width: size, height: size)
            .background {
                ZStack {
                    Circle().fill(.ultraThinMaterial)
                    if let effectiveTint {
                        Circle().fill(effectiveTint.opacity(isSelected ? 0.22 : 0.12))
                    } else {
                        Circle().fill(
                            isDark
                                ? Color.white.opacity(isHovered ? 0.12 : 0.06)
                                : Color.black.opacity(isHovered ? 0.07 : 0.035)
                        )
                    }
                    Circle().fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(isDark ? (isHovered ? 0.20 : 0.12) : (isHovered ? 0.55 : 0.38)),
                                .white.opacity(0.02),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
            }
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                (effectiveTint ?? .white).opacity(isDark ? 0.34 : 0.62),
                                .white.opacity(isDark ? 0.08 : 0.20),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(
                color: .black.opacity(isHovered ? 0.14 : 0.06),
                radius: isHovered ? 6 : 3,
                y: isHovered ? 2 : 1
            )
            .contentShape(.circle)
    }
}

/// Capsule Liquid Glass pill button style supporting standard subtle glass, active selection tint,
/// and prominent primary action fills (e.g. Copy Invite, Save Poster, Submit Report).
struct PlayerGlassCapsuleButtonStyle: ButtonStyle {
    var tint: Color? = nil
    var isProminent: Bool = false
    var isSelected: Bool = false
    var overDarkBackdrop: Bool = false
    var horizontalPadding: CGFloat = 12
    var verticalPadding: CGFloat = 6

    func makeBody(configuration: Configuration) -> some View {
        PlayerGlassCapsuleButtonBody(
            configuration: configuration,
            tint: tint,
            isProminent: isProminent,
            isSelected: isSelected,
            overDarkBackdrop: overDarkBackdrop,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }
}

private struct PlayerGlassCapsuleButtonBody: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let tint: Color?
    let isProminent: Bool
    let isSelected: Bool
    let overDarkBackdrop: Bool
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat

    private var resolvedAccent: Color {
        tint ?? MusicTint.accent
    }

    private var scale: CGFloat {
        guard !reduceMotion, isEnabled else { return 1.0 }
        if configuration.isPressed { return 0.95 }
        if isHovered { return 1.025 }
        return 1.0
    }

    var body: some View {
        styledCapsule
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.76),
                value: configuration.isPressed
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.80),
                value: isHovered
            )
            .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var styledCapsule: some View {
        if isProminent || isSelected {
            let fill = overDarkBackdrop ? Color.white.opacity(0.92) : MusicTint.accent
            let fg = overDarkBackdrop ? Color(rgb: 0x0D0E11) : MusicTint.onAccent
            configuration.label
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(fg)
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .background(fill, in: .capsule)
                .contentShape(.capsule)
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                let base: Glass = overDarkBackdrop ? .clear : .regular
                let configured = tint.map { base.tint($0.opacity(0.14)) } ?? base
                configuration.label
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(overDarkBackdrop ? AnyShapeStyle(Color.white.opacity(0.90)) : AnyShapeStyle(.primary))
                    .padding(.horizontal, horizontalPadding)
                    .padding(.vertical, verticalPadding)
                    .background(
                        (overDarkBackdrop ? Color.white : Color.primary).opacity(isHovered ? 0.08 : 0.0),
                        in: .capsule
                    )
                    .contentShape(.capsule)
                    .glassEffect(configured.interactive(), in: .capsule)
            } else {
                fallbackCapsule
            }
            #else
            fallbackCapsule
            #endif
        }
    }

    private var fallbackCapsule: some View {
        let isDark = overDarkBackdrop || colorScheme == .dark
        return configuration.label
            .foregroundStyle(isProminent ? Color.white : (isSelected ? resolvedAccent : Color.primary))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background {
                ZStack {
                    if isProminent {
                        Capsule().fill(
                            LinearGradient(
                                colors: [
                                    resolvedAccent.opacity(isHovered ? 1.0 : 0.94),
                                    resolvedAccent.opacity(0.82),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else {
                        Capsule().fill(.ultraThinMaterial)
                        if isSelected {
                            Capsule().fill(resolvedAccent.opacity(0.18))
                        } else if let tint {
                            Capsule().fill(tint.opacity(0.12))
                        }
                        Capsule().fill(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isDark ? (isHovered ? 0.18 : 0.10) : (isHovered ? 0.55 : 0.36)),
                                    .white.opacity(0.02),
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
                                .white.opacity(isProminent ? 0.42 : (isDark ? 0.28 : 0.58)),
                                (isSelected ? resolvedAccent : .white).opacity(isDark ? 0.10 : 0.20),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            }
            .shadow(
                color: (isProminent ? resolvedAccent : .black).opacity(isHovered ? 0.22 : 0.10),
                radius: isHovered ? 8 : 4,
                y: isHovered ? 3 : 1.5
            )
            .contentShape(.capsule)
    }
}

/// Rounded-rectangle Liquid Glass tile button style for Audio Studio presets, Scene Mode grids,
/// Sing level chips, and Lyric Poster line pills.
struct PlayerGlassRoundedTileButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 10
    var tint: Color? = nil
    var isSelected: Bool = false
    var overDarkBackdrop: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        PlayerGlassRoundedTileBody(
            configuration: configuration,
            cornerRadius: cornerRadius,
            tint: tint,
            isSelected: isSelected,
            overDarkBackdrop: overDarkBackdrop
        )
    }
}

private struct PlayerGlassRoundedTileBody: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let cornerRadius: CGFloat
    let tint: Color?
    let isSelected: Bool
    let overDarkBackdrop: Bool

    private var resolvedAccent: Color {
        tint ?? MusicTint.accent
    }

    private var scale: CGFloat {
        guard !reduceMotion, isEnabled else { return 1.0 }
        if configuration.isPressed { return 0.97 }
        if isHovered { return 1.016 }
        return 1.0
    }

    var body: some View {
        styledTile
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.78),
                value: configuration.isPressed
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.82),
                value: isHovered
            )
            .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var styledTile: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let base: Glass = overDarkBackdrop ? .clear : .regular
            let configured = isSelected
                ? base.tint(resolvedAccent.opacity(0.32)).interactive()
                : base.interactive()
            configuration.label
                .background(
                    isSelected
                        ? resolvedAccent.opacity(0.16)
                        : Color.primary.opacity(isHovered ? 0.06 : 0.02),
                    in: .rect(cornerRadius: cornerRadius, style: .continuous)
                )
                .contentShape(.rect(cornerRadius: cornerRadius, style: .continuous))
                .glassEffect(configured, in: .rect(cornerRadius: cornerRadius))
        } else {
            fallbackTile
        }
        #else
        fallbackTile
        #endif
    }

    private var fallbackTile: some View {
        let isDark = overDarkBackdrop || colorScheme == .dark
        return configuration.label
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(.ultraThinMaterial)
                    if isSelected {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(resolvedAccent.opacity(0.18))
                    } else {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(Color.primary.opacity(isHovered ? 0.075 : 0.04))
                    }
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    .white.opacity(isDark ? (isHovered ? 0.14 : 0.07) : (isHovered ? 0.48 : 0.28)),
                                    .clear,
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        isSelected
                            ? resolvedAccent.opacity(0.52)
                            : .white.opacity(isDark ? (isHovered ? 0.26 : 0.14) : 0.45),
                        lineWidth: 0.75
                    )
            }
            .shadow(
                color: .black.opacity(isHovered ? 0.10 : 0.04),
                radius: isHovered ? 6 : 2,
                y: isHovered ? 2 : 1
            )
            .contentShape(.rect(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// Spring-loaded tactile transport button style with luminous hover halo (used inside Liquid Glass bars
/// and Now Playing transport decks so we never double-stack heavy glass on top of glass).
struct PlayerSpringTransportButtonStyle: ButtonStyle {
    var haloSize: CGFloat = 38
    var overDarkBackdrop: Bool = false
    var isPrimaryPlay: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        PlayerSpringTransportButtonBody(
            configuration: configuration,
            haloSize: haloSize,
            overDarkBackdrop: overDarkBackdrop,
            isPrimaryPlay: isPrimaryPlay
        )
    }
}

private struct PlayerSpringTransportButtonBody: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let haloSize: CGFloat
    let overDarkBackdrop: Bool
    let isPrimaryPlay: Bool

    private var scale: CGFloat {
        guard !reduceMotion, isEnabled else { return 1.0 }
        if configuration.isPressed { return 0.89 }
        if isHovered { return 1.07 }
        return 1.0
    }

    var body: some View {
        configuration.label
            .frame(width: haloSize, height: haloSize)
            .contentShape(.circle)
            .scaleEffect(scale)
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1.0) : 0.36)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.76),
                value: configuration.isPressed
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.80),
                value: isHovered
            )
            .onHover { isHovered = $0 }
    }
}

/// Lightweight spring-responsive interactive style for inline rows, metadata slots, avatars,
/// and micro-links where tactile press/hover spring feedback replaces flat `.plain` buttons.
struct PlayerSpringInteractiveButtonStyle: ButtonStyle {
    var pressScale: CGFloat = 0.97
    var hoverScale: CGFloat = 1.015

    func makeBody(configuration: Configuration) -> some View {
        PlayerSpringInteractiveBody(
            configuration: configuration,
            pressScale: pressScale,
            hoverScale: hoverScale
        )
    }
}

private struct PlayerSpringInteractiveBody: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let pressScale: CGFloat
    let hoverScale: CGFloat

    private var scale: CGFloat {
        guard !reduceMotion, isEnabled else { return 1.0 }
        if configuration.isPressed { return pressScale }
        if isHovered { return hoverScale }
        return 1.0
    }

    var body: some View {
        configuration.label
            .scaleEffect(scale)
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1.0) : 0.45)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78),
                value: configuration.isPressed
            )
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.82),
                value: isHovered
            )
            .onHover { isHovered = $0 }
    }
}
