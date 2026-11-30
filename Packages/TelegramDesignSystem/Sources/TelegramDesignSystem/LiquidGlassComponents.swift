import SwiftUI

// MARK: - Liquid Glass Geometry & Optical Tokens

/// Optical, layout, and scale tokens unifying Apple Music macOS 26 Tahoe Liquid Glass
/// with Coda v0.1.4 desktop proportions across Qipao (`气泡音`).
public enum QipaoGlassTokens {
    // MARK: Coda Action Row & Control Proportions
    public static let codaPlayMinWidth: CGFloat = 142
    public static let codaPlayHeight: CGFloat = 40
    public static let codaCircleSize: CGFloat = 38
    public static let codaBackCircleSize: CGFloat = 34
    public static let codaActionSpacing: CGFloat = 12
    public static let codaActionMaxWidth: CGFloat = 328

    // MARK: Pill & Chip Controls
    public static let pillMinHeight: CGFloat = 34
    public static let pillHorizontalPadding: CGFloat = 15
    public static let pillVerticalPadding: CGFloat = 7.5
    public static let chipMinHeight: CGFloat = 28
    public static let chipHorizontalPadding: CGFloat = 12
    public static let chipVerticalPadding: CGFloat = 5.5

    // MARK: Shared Row, Sidebar & Floating Chrome Radii
    public static let trackRowArtworkSide: CGFloat = 42
    public static let trackRowArtworkRadius: CGFloat = 8
    public static let trackRowHoverRadius: CGFloat = 10
    public static let sidebarPlaylistArtworkSide: CGFloat = 28
    public static let sidebarPlaylistArtworkRadius: CGFloat = 6.5
    public static let floatingSidebarInset: CGFloat = 8
    public static let floatingSidebarRadius: CGFloat = 20
    public static let floatingPlayerHeight: CGFloat = 64
    public static let floatingPlayerRadius: CGFloat = 26

    // MARK: Tactile Scale Factors
    public static let buttonHoverScale: CGFloat = 1.02
    public static let buttonPressedScale: CGFloat = 0.96
    public static let iconPressedScale: CGFloat = 0.94
    public static let chipHoverScale: CGFloat = 1.03
    public static let chipPressedScale: CGFloat = 0.95
    public static let cardHoverScale: CGFloat = 1.025
    public static let cardPressedScale: CGFloat = 0.985

    // MARK: Optical Fallback Specular Recipe (macOS 15.0)
    public static let lightFaceOpacity: Double = 0.10
    public static let darkFaceOpacity: Double = 0.14
    public static let lightSpecularTopOpacity: Double = 0.58
    public static let darkSpecularTopOpacity: Double = 0.28
    public static let specularBottomOpacity: Double = 0.06
    public static let lightDiagonalSheenTop: Double = 0.18
    public static let darkDiagonalSheenTop: Double = 0.07
    public static let diagonalSheenBottom: Double = 0.01
    public static let specularStrokeWidth: CGFloat = 0.85
}

// MARK: - Fluid Apple Music & Coda Spring Motion

/// Spring curves for interactive Liquid Glass controls, hover elevation, and route choreography.
/// Every helper respects `accessibilityReduceMotion`.
public enum QipaoGlassMotion {
    public static let pressSpring = Animation.spring(response: 0.24, dampingFraction: 0.74)
    public static let hoverSpring = Animation.spring(response: 0.26, dampingFraction: 0.80)
    public static let cardLiftSpring = Animation.spring(response: 0.32, dampingFraction: 0.78)
    public static let selectionPillSpring = Animation.spring(response: 0.34, dampingFraction: 0.82)
    public static let morphSpring = Animation.spring(response: 0.38, dampingFraction: 0.80)
    public static let gearSpinSpring = Animation.spring(response: 0.55, dampingFraction: 0.80)

    /// Returns `nil` when `reduceMotion` is enabled so state updates settle instantaneously without spatial bounce.
    public static func resolve(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// Computes tactile scale factor for pointer hover and active press states while respecting `reduceMotion`.
    public static func interactiveScale(
        isHovered: Bool,
        isPressed: Bool,
        hoverScale: CGFloat = QipaoGlassTokens.buttonHoverScale,
        pressedScale: CGFloat = QipaoGlassTokens.buttonPressedScale,
        reduceMotion: Bool
    ) -> CGFloat {
        guard !reduceMotion else { return 1.0 }
        if isPressed { return pressedScale }
        if isHovered { return hoverScale }
        return 1.0
    }
}

// MARK: - Liquid Glass Shape & Prominence Descriptors

public enum QipaoGlassShape: Sendable, Equatable {
    case capsule
    case circle
    case roundedRect(cornerRadius: CGFloat)
}

public enum QipaoGlassProminence: Sendable, Equatable {
    case regular
    case clear
    case prominent
    case tinted(Color)
}

// MARK: - Grouped Glass Container

/// Wraps neighboring Liquid Glass controls in `GlassEffectContainer` on macOS 26.0+
/// for single-pass optical blending and morphing, with zero-cost passthrough on macOS 15.0.
public struct QipaoGlassCluster<Content: View>: View {
    public let spacing: CGFloat
    private let content: Content

    public init(spacing: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    @ViewBuilder
    public var body: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content
            }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Core Liquid Glass Surface Modifier

public struct QipaoLiquidGlassSurfaceModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    public let shape: QipaoGlassShape
    public let prominence: QipaoGlassProminence
    public let tint: Color?
    public let interactive: Bool
    public let isHovered: Bool
    public let showsShadow: Bool

    public init(
        shape: QipaoGlassShape = .capsule,
        prominence: QipaoGlassProminence = .regular,
        tint: Color? = nil,
        interactive: Bool = false,
        isHovered: Bool = false,
        showsShadow: Bool = true
    ) {
        self.shape = shape
        self.prominence = prominence
        self.tint = tint
        self.interactive = interactive
        self.isHovered = isHovered
        self.showsShadow = showsShadow
    }

    private var resolvedTint: Color? {
        if let tint { return tint }
        if case let .tinted(custom) = prominence { return custom }
        if prominence == .prominent { return MusicTint.accent }
        return nil
    }

    @ViewBuilder
    public func body(content: Content) -> some View {
        if reduceTransparency {
            opaqueReducedTransparencySurface(content)
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                nativeTahoeGlassSurface(content)
            } else {
                fallbackMaterialGlassSurface(content)
            }
            #else
            fallbackMaterialGlassSurface(content)
            #endif
        }
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    @ViewBuilder
    private func nativeTahoeGlassSurface(_ content: Content) -> some View {
        let baseGlass: Glass = (prominence == .clear) ? .clear : .regular
        let nativeTintOpacity: Double = (prominence == .prominent) ? 0.92 : 0.16
        let tintedGlass: Glass = if let resolvedTint {
            baseGlass.tint(resolvedTint.opacity(nativeTintOpacity))
        } else {
            baseGlass
        }
        let configuredGlass: Glass = interactive ? tintedGlass.interactive() : tintedGlass
        let hoverGlowOpacity: Double = isHovered ? (colorScheme == .dark ? 0.09 : 0.14) : 0.0

        switch shape {
        case .capsule:
            content
                .background(Color.white.opacity(hoverGlowOpacity), in: .capsule)
                .glassEffect(configuredGlass, in: .capsule)
                .opacity(appearsActive ? 1.0 : 0.86)
        case .circle:
            content
                .background(Color.white.opacity(hoverGlowOpacity), in: .circle)
                .glassEffect(configuredGlass, in: .circle)
                .opacity(appearsActive ? 1.0 : 0.86)
        case let .roundedRect(cornerRadius):
            content
                .background(
                    Color.white.opacity(hoverGlowOpacity),
                    in: .rect(cornerRadius: cornerRadius, style: .continuous)
                )
                .glassEffect(configuredGlass, in: .rect(cornerRadius: cornerRadius))
                .opacity(appearsActive ? 1.0 : 0.86)
        }
    }
    #endif

    @ViewBuilder
    private func fallbackMaterialGlassSurface(_ content: Content) -> some View {
        let isDark = colorScheme == .dark
        let faceColor = isDark
            ? Color.black.opacity(QipaoGlassTokens.darkFaceOpacity)
            : Color.white.opacity(QipaoGlassTokens.lightFaceOpacity)
        let topSheen = isDark ? QipaoGlassTokens.darkDiagonalSheenTop : QipaoGlassTokens.lightDiagonalSheenTop
        let hoverBoost = isHovered ? (isDark ? 0.07 : 0.12) : 0.0
        let diagonalSheen = LinearGradient(
            colors: [
                Color.white.opacity(topSheen + hoverBoost),
                Color.white.opacity(QipaoGlassTokens.diagonalSheenBottom)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let rimTopOpacity = (isDark ? QipaoGlassTokens.darkSpecularTopOpacity : QipaoGlassTokens.lightSpecularTopOpacity)
            + (isHovered ? 0.12 : 0.0)
        let specularRim = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(min(0.85, rimTopOpacity)), location: 0.0),
                .init(color: Color.white.opacity(rimTopOpacity * 0.35), location: 0.48),
                .init(color: Color.white.opacity(QipaoGlassTokens.specularBottomOpacity), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let tintOpacity: Double = (prominence == .prominent) ? (isDark ? 0.82 : 0.88) : (isDark ? 0.22 : 0.16)
        let shadowOpacity: Double = showsShadow && appearsActive
            ? (isHovered ? (isDark ? 0.30 : 0.14) : (isDark ? 0.20 : 0.08))
            : 0.0
        let shadowRadius: CGFloat = isHovered ? 12 : 7
        let shadowY: CGFloat = isHovered ? 5 : 3

        switch shape {
        case .capsule:
            content
                .background {
                    ZStack {
                        if prominence != .clear {
                            Capsule().fill(.ultraThinMaterial)
                        }
                        Capsule().fill(faceColor)
                        if let resolvedTint {
                            Capsule().fill(resolvedTint.opacity(tintOpacity))
                        }
                        Capsule().fill(diagonalSheen)
                    }
                }
                .overlay {
                    Capsule()
                        .strokeBorder(specularRim, lineWidth: QipaoGlassTokens.specularStrokeWidth)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(shadowOpacity), radius: shadowRadius, y: shadowY)
                .opacity(appearsActive ? 1.0 : 0.88)

        case .circle:
            content
                .background {
                    ZStack {
                        if prominence != .clear {
                            Circle().fill(.ultraThinMaterial)
                        }
                        Circle().fill(faceColor)
                        if let resolvedTint {
                            Circle().fill(resolvedTint.opacity(tintOpacity))
                        }
                        Circle().fill(diagonalSheen)
                    }
                }
                .overlay {
                    Circle()
                        .strokeBorder(specularRim, lineWidth: QipaoGlassTokens.specularStrokeWidth)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(shadowOpacity), radius: shadowRadius, y: shadowY)
                .opacity(appearsActive ? 1.0 : 0.88)

        case let .roundedRect(cornerRadius):
            let rect = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background {
                    ZStack {
                        if prominence != .clear {
                            rect.fill(.ultraThinMaterial)
                        }
                        rect.fill(faceColor)
                        if let resolvedTint {
                            rect.fill(resolvedTint.opacity(tintOpacity))
                        }
                        rect.fill(diagonalSheen)
                    }
                }
                .overlay {
                    rect
                        .strokeBorder(specularRim, lineWidth: QipaoGlassTokens.specularStrokeWidth)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(shadowOpacity), radius: shadowRadius, y: shadowY)
                .opacity(appearsActive ? 1.0 : 0.88)
        }
    }

    @ViewBuilder
    private func opaqueReducedTransparencySurface(_ content: Content) -> some View {
        let isDark = colorScheme == .dark
        let baseFill = if let resolvedTint, prominence == .prominent {
            resolvedTint
        } else {
            isDark ? Color(rgb: 0x242529) : Color(rgb: 0xECECEE)
        }
        let border = Color.primary.opacity(isHovered ? 0.28 : 0.16)

        switch shape {
        case .capsule:
            content
                .background(baseFill, in: .capsule)
                .overlay { Capsule().strokeBorder(border, lineWidth: 1) }
        case .circle:
            content
                .background(baseFill, in: .circle)
                .overlay { Circle().strokeBorder(border, lineWidth: 1) }
        case let .roundedRect(cornerRadius):
            let rect = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background(baseFill, in: rect)
                .overlay { rect.strokeBorder(border, lineWidth: 1) }
        }
    }
}

public extension View {
    /// Applies Apple Music & Coda Liquid Glass material (`#available(macOS 26.0, *)` `.glassEffect`
    /// with specular `.ultraThinMaterial` fallback on macOS 15.0).
    func qipaoLiquidGlassSurface(
        shape: QipaoGlassShape = .capsule,
        prominence: QipaoGlassProminence = .regular,
        tint: Color? = nil,
        interactive: Bool = false,
        isHovered: Bool = false,
        showsShadow: Bool = true
    ) -> some View {
        modifier(
            QipaoLiquidGlassSurfaceModifier(
                shape: shape,
                prominence: prominence,
                tint: tint,
                interactive: interactive,
                isHovered: isHovered,
                showsShadow: showsShadow
            )
        )
    }

    /// Convenience overload for continuous rounded-rectangle Liquid Glass cards, bars, and panels.
    func qipaoLiquidGlassSurface(
        cornerRadius: CGFloat,
        prominence: QipaoGlassProminence = .regular,
        tint: Color? = nil,
        interactive: Bool = false,
        isHovered: Bool = false,
        showsShadow: Bool = true
    ) -> some View {
        qipaoLiquidGlassSurface(
            shape: .roundedRect(cornerRadius: cornerRadius),
            prominence: prominence,
            tint: tint,
            interactive: interactive,
            isHovered: isHovered,
            showsShadow: showsShadow
        )
    }
}

// MARK: - Liquid Glass Button Styles

/// Capsule Liquid Glass pill button style for secondary actions, toolbar pills, and sheet buttons.
public struct QipaoGlassPillButtonStyle: ButtonStyle {
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat
    public var minHeight: CGFloat
    public var tint: Color?
    public var isProminent: Bool

    public init(
        horizontalPadding: CGFloat = QipaoGlassTokens.pillHorizontalPadding,
        verticalPadding: CGFloat = QipaoGlassTokens.pillVerticalPadding,
        minHeight: CGFloat = QipaoGlassTokens.pillMinHeight,
        tint: Color? = nil,
        isProminent: Bool = false
    ) {
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.minHeight = minHeight
        self.tint = tint
        self.isProminent = isProminent
    }

    public func makeBody(configuration: Configuration) -> some View {
        QipaoGlassPillButtonBody(
            configuration: configuration,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding,
            minHeight: minHeight,
            tint: tint,
            isProminent: isProminent
        )
    }
}

private struct QipaoGlassPillButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let minHeight: CGFloat
    let tint: Color?
    let isProminent: Bool

    var body: some View {
        let scale = QipaoGlassMotion.interactiveScale(
            isHovered: isHovered && isEnabled,
            isPressed: configuration.isPressed && isEnabled,
            hoverScale: QipaoGlassTokens.buttonHoverScale,
            pressedScale: QipaoGlassTokens.buttonPressedScale,
            reduceMotion: reduceMotion
        )
        let prominence: QipaoGlassProminence = isProminent ? .prominent : (tint != nil ? .tinted(tint!) : .regular)

        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(isProminent ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minHeight: minHeight)
            .contentShape(.capsule)
            .qipaoLiquidGlassSurface(
                shape: .capsule,
                prominence: prominence,
                tint: tint,
                interactive: true,
                isHovered: isHovered && isEnabled
            )
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.hoverSpring, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Circular Liquid Glass icon button style matching Coda's `38pt` Follow, Collect, More (`...`),
/// Settings (`gearshape`), Back (`<`), and media overlay buttons.
public struct QipaoGlassCircleButtonStyle: ButtonStyle {
    public var size: CGFloat
    public var tint: Color?
    public var isSelected: Bool
    public var showsShadow: Bool

    public init(
        size: CGFloat = QipaoGlassTokens.codaCircleSize,
        tint: Color? = nil,
        isSelected: Bool = false,
        showsShadow: Bool = true
    ) {
        self.size = size
        self.tint = tint
        self.isSelected = isSelected
        self.showsShadow = showsShadow
    }

    public func makeBody(configuration: Configuration) -> some View {
        QipaoGlassCircleButtonBody(
            configuration: configuration,
            size: size,
            tint: tint,
            isSelected: isSelected,
            showsShadow: showsShadow
        )
    }
}

private struct QipaoGlassCircleButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let size: CGFloat
    let tint: Color?
    let isSelected: Bool
    let showsShadow: Bool

    var body: some View {
        let scale = QipaoGlassMotion.interactiveScale(
            isHovered: isHovered && isEnabled,
            isPressed: configuration.isPressed && isEnabled,
            hoverScale: QipaoGlassTokens.buttonHoverScale,
            pressedScale: QipaoGlassTokens.iconPressedScale,
            reduceMotion: reduceMotion
        )
        let activeTint = tint ?? (isSelected ? MusicTint.accent : nil)
        let prominence: QipaoGlassProminence = isSelected ? .tinted(activeTint ?? MusicTint.accent) : .regular

        configuration.label
            .foregroundStyle(isSelected ? AnyShapeStyle(activeTint ?? MusicTint.accent) : AnyShapeStyle(.primary))
            .frame(width: size, height: size)
            .contentShape(.circle)
            .qipaoLiquidGlassSurface(
                shape: .circle,
                prominence: prominence,
                tint: activeTint,
                interactive: true,
                isHovered: isHovered && isEnabled,
                showsShadow: showsShadow
            )
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.hoverSpring, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Coda's iconic wide high-contrast primary `▶ 播放` capsule button style:
/// inverse high-contrast fill (obsidian capsule with white text in light mode; luminous pearl capsule
/// with deep ink in dark mode, or crimson accent when `useAccentTint` is true), crowned with a crisp
/// specular Liquid Glass sheen and snappy `0.96` / `1.02` tactile spring.
public struct QipaoCodaPrimaryPlayButtonStyle: ButtonStyle {
    public var minWidth: CGFloat
    public var height: CGFloat
    public var horizontalPadding: CGFloat
    public var useAccentTint: Bool

    public init(
        minWidth: CGFloat = QipaoGlassTokens.codaPlayMinWidth,
        height: CGFloat = QipaoGlassTokens.codaPlayHeight,
        horizontalPadding: CGFloat = 24,
        useAccentTint: Bool = false
    ) {
        self.minWidth = minWidth
        self.height = height
        self.horizontalPadding = horizontalPadding
        self.useAccentTint = useAccentTint
    }

    public func makeBody(configuration: Configuration) -> some View {
        QipaoCodaPrimaryPlayButtonBody(
            configuration: configuration,
            minWidth: minWidth,
            height: height,
            horizontalPadding: horizontalPadding,
            useAccentTint: useAccentTint
        )
    }
}

private struct QipaoCodaPrimaryPlayButtonBody: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let minWidth: CGFloat
    let height: CGFloat
    let horizontalPadding: CGFloat
    let useAccentTint: Bool

    var body: some View {
        let isDark = colorScheme == .dark
        let baseFill: Color = if useAccentTint {
            MusicTint.accent
        } else {
            isDark ? Color(rgb: 0xF5F6F8) : Color(rgb: 0x0D0E11)
        }
        let foregroundInk: Color = if useAccentTint {
            .white
        } else {
            isDark ? Color(rgb: 0x0D0E11) : .white
        }
        let scale = QipaoGlassMotion.interactiveScale(
            isHovered: isHovered && isEnabled,
            isPressed: configuration.isPressed && isEnabled,
            hoverScale: QipaoGlassTokens.buttonHoverScale,
            pressedScale: QipaoGlassTokens.buttonPressedScale,
            reduceMotion: reduceMotion
        )
        let sheenTop = isHovered ? 0.28 : 0.18
        let rimOpacity = isDark ? 0.48 : 0.24

        let coreCapsule = configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(foregroundInk)
            .padding(.horizontal, horizontalPadding)
            .frame(minWidth: minWidth, minHeight: height)
            .background {
                ZStack {
                    Capsule().fill(baseFill)
                    Capsule().fill(
                        LinearGradient(
                            colors: [Color.white.opacity(sheenTop), Color.white.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(rimOpacity), Color.white.opacity(0.05)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
            }
            .contentShape(.capsule)

        Group {
            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                coreCapsule
                    .glassEffect(.regular.tint(baseFill).interactive(), in: .capsule)
            } else {
                coreCapsule
            }
            #else
            coreCapsule
            #endif
        }
        .shadow(
            color: (useAccentTint ? MusicTint.accent : Color.black).opacity(
                appearsActive ? (isHovered ? 0.26 : 0.16) : 0.06
            ),
            radius: isHovered ? 14 : 9,
            y: isHovered ? 6 : 4
        )
        .scaleEffect(scale)
        .opacity(isEnabled ? (appearsActive ? 1.0 : 0.88) : 0.45)
        .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: reduceMotion), value: configuration.isPressed)
        .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.hoverSpring, reduceMotion: reduceMotion), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

/// Compact Liquid Glass filter, tag, and chorus-audition chip button style.
public struct QipaoGlassChipButtonStyle: ButtonStyle {
    public var isSelected: Bool
    public var tint: Color
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat

    public init(
        isSelected: Bool = false,
        tint: Color = MusicTint.accent,
        horizontalPadding: CGFloat = QipaoGlassTokens.chipHorizontalPadding,
        verticalPadding: CGFloat = QipaoGlassTokens.chipVerticalPadding
    ) {
        self.isSelected = isSelected
        self.tint = tint
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    public func makeBody(configuration: Configuration) -> some View {
        QipaoGlassChipButtonBody(
            configuration: configuration,
            isSelected: isSelected,
            tint: tint,
            horizontalPadding: horizontalPadding,
            verticalPadding: verticalPadding
        )
    }
}

private struct QipaoGlassChipButtonBody: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    let configuration: ButtonStyle.Configuration
    let isSelected: Bool
    let tint: Color
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat

    var body: some View {
        let scale = QipaoGlassMotion.interactiveScale(
            isHovered: isHovered && isEnabled,
            isPressed: configuration.isPressed && isEnabled,
            hoverScale: QipaoGlassTokens.chipHoverScale,
            pressedScale: QipaoGlassTokens.chipPressedScale,
            reduceMotion: reduceMotion
        )
        let prominence: QipaoGlassProminence = isSelected ? .prominent : .regular

        configuration.label
            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
            .foregroundStyle(isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minHeight: QipaoGlassTokens.chipMinHeight)
            .contentShape(.capsule)
            .qipaoLiquidGlassSurface(
                shape: .capsule,
                prominence: prominence,
                tint: isSelected ? tint : nil,
                interactive: true,
                isHovered: isHovered && isEnabled,
                showsShadow: isSelected || isHovered
            )
            .scaleEffect(scale)
            .opacity(isEnabled ? 1.0 : 0.45)
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: reduceMotion), value: configuration.isPressed)
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.hoverSpring, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

// MARK: - Ergonomic ButtonStyle Dot-Syntax Extensions

public extension ButtonStyle where Self == QipaoGlassPillButtonStyle {
    static var qipaoGlassPill: QipaoGlassPillButtonStyle { QipaoGlassPillButtonStyle() }

    static func qipaoGlassPill(
        tint: Color? = nil,
        isProminent: Bool = false,
        minHeight: CGFloat = QipaoGlassTokens.pillMinHeight
    ) -> QipaoGlassPillButtonStyle {
        QipaoGlassPillButtonStyle(minHeight: minHeight, tint: tint, isProminent: isProminent)
    }
}

public extension ButtonStyle where Self == QipaoGlassCircleButtonStyle {
    static var qipaoGlassCircle: QipaoGlassCircleButtonStyle { QipaoGlassCircleButtonStyle() }

    static func qipaoGlassCircle(
        size: CGFloat = QipaoGlassTokens.codaCircleSize,
        tint: Color? = nil,
        isSelected: Bool = false
    ) -> QipaoGlassCircleButtonStyle {
        QipaoGlassCircleButtonStyle(size: size, tint: tint, isSelected: isSelected)
    }
}

public extension ButtonStyle where Self == QipaoCodaPrimaryPlayButtonStyle {
    static var qipaoCodaPrimaryPlay: QipaoCodaPrimaryPlayButtonStyle { QipaoCodaPrimaryPlayButtonStyle() }

    static func qipaoCodaPrimaryPlay(
        minWidth: CGFloat = QipaoGlassTokens.codaPlayMinWidth,
        height: CGFloat = QipaoGlassTokens.codaPlayHeight,
        useAccentTint: Bool = false
    ) -> QipaoCodaPrimaryPlayButtonStyle {
        QipaoCodaPrimaryPlayButtonStyle(minWidth: minWidth, height: height, useAccentTint: useAccentTint)
    }
}

public extension ButtonStyle where Self == QipaoGlassChipButtonStyle {
    static var qipaoGlassChip: QipaoGlassChipButtonStyle { QipaoGlassChipButtonStyle() }

    static func qipaoGlassChip(
        isSelected: Bool,
        tint: Color = MusicTint.accent
    ) -> QipaoGlassChipButtonStyle {
        QipaoGlassChipButtonStyle(isSelected: isSelected, tint: tint)
    }
}

// MARK: - Adaptive System `.glass` / `.glassProminent` Button Helper

public extension View {
    /// Applies SwiftUI's native `.buttonStyle(.glass)` / `.buttonStyle(.glassProminent)` on macOS 26.0+,
    /// falling back to `QipaoGlassPillButtonStyle` on macOS 15.0.
    @ViewBuilder
    func qipaoAdaptiveSystemGlassButton(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if prominent {
                self.buttonStyle(.glassProminent)
            } else {
                self.buttonStyle(.glass)
            }
        } else {
            self.buttonStyle(QipaoGlassPillButtonStyle(isProminent: prominent))
        }
        #else
        self.buttonStyle(QipaoGlassPillButtonStyle(isProminent: prominent))
        #endif
    }
}

// MARK: - Spring Hover / Press & Artwork Specular Rim Modifiers

public struct QipaoSpringHoverModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    public let hoverScale: CGFloat
    public let shadowBloom: Bool

    public init(hoverScale: CGFloat = QipaoGlassTokens.cardHoverScale, shadowBloom: Bool = true) {
        self.hoverScale = hoverScale
        self.shadowBloom = shadowBloom
    }

    public func body(content: Content) -> some View {
        content
            .scaleEffect(isHovered && !reduceMotion ? hoverScale : 1.0)
            .shadow(
                color: .black.opacity(shadowBloom ? (isHovered ? 0.22 : 0.08) : 0.0),
                radius: shadowBloom ? (isHovered ? 16 : 5) : 0,
                y: shadowBloom ? (isHovered ? 8 : 2) : 0
            )
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.cardLiftSpring, reduceMotion: reduceMotion), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

public struct QipaoArtworkSpecularRimModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.displayScale) private var displayScale

    public let cornerRadius: CGFloat
    public let isCircular: Bool

    public init(cornerRadius: CGFloat, isCircular: Bool = false) {
        self.cornerRadius = cornerRadius
        self.isCircular = isCircular
    }

    public func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let lineWidth = max(0.65, TelegramGeometry.hairline(displayScale: displayScale))
        let gradient = LinearGradient(
            stops: [
                .init(color: isDark ? Color.white.opacity(0.24) : Color.black.opacity(0.11), location: 0.0),
                .init(color: isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.06), location: 0.5),
                .init(color: isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.10), location: 1.0)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        content.overlay {
            if isCircular {
                Circle()
                    .strokeBorder(gradient, lineWidth: lineWidth)
                    .allowsHitTesting(false)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(gradient, lineWidth: lineWidth)
                    .allowsHitTesting(false)
            }
        }
    }
}

public extension View {
    /// Applies Apple Music spring hover lift and ambient shadow bloom, respecting `accessibilityReduceMotion`.
    func qipaoSpringHoverLift(
        scale: CGFloat = QipaoGlassTokens.cardHoverScale,
        shadowBloom: Bool = true
    ) -> some View {
        modifier(QipaoSpringHoverModifier(hoverScale: scale, shadowBloom: shadowBloom))
    }

    /// Adds a physical-pixel optical inner rim to album/playlist covers and circular portraits so both
    /// pure-white covers on light canvases and obsidian covers on dark canvases stay razor-sharp.
    func qipaoArtworkSpecularRim(cornerRadius: CGFloat, isCircular: Bool = false) -> some View {
        modifier(QipaoArtworkSpecularRimModifier(cornerRadius: cornerRadius, isCircular: isCircular))
    }
}

// MARK: - Coda & Apple Music 4-Bar Animated Equalizer Waveform

/// Composite-only (`scaleEffect(y:anchor:)`) 4-bar equalizer indicator rendered in Coda & Apple Music
/// track rows when a song is active. Automatically settles to a calm resting chord when paused or
/// when `accessibilityReduceMotion` is enabled.
public struct QipaoPlayingWaveformView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let isPlaying: Bool
    public var tint: Color
    public var height: CGFloat
    public var barWidth: CGFloat
    public var spacing: CGFloat

    nonisolated private static let restingLevels: [CGFloat] = [0.42, 0.78, 0.56, 0.34]
    nonisolated private static let frequencies: [Double] = [4.9, 6.3, 5.4, 7.1]
    nonisolated private static let phases: [Double] = [0.0, 1.35, 2.70, 0.85]

    public init(
        isPlaying: Bool,
        tint: Color = MusicTint.accent,
        height: CGFloat = 13,
        barWidth: CGFloat = 2.4,
        spacing: CGFloat = 2.0
    ) {
        self.isPlaying = isPlaying
        self.tint = tint
        self.height = height
        self.barWidth = barWidth
        self.spacing = spacing
    }

    /// Deterministic normalized bar height in `0.22...1.0`, testable without mounting a UI host.
    nonisolated public static func barLevel(
        barIndex: Int,
        time: TimeInterval,
        isPlaying: Bool,
        reduceMotion: Bool
    ) -> CGFloat {
        let clampedIndex = min(max(barIndex, 0), restingLevels.count - 1)
        guard isPlaying && !reduceMotion else {
            return restingLevels[clampedIndex]
        }
        let primary = sin(time * frequencies[clampedIndex] + phases[clampedIndex])
        let harmonic = cos(time * (frequencies[clampedIndex] * 0.57) + phases[clampedIndex] * 1.4)
        let normalized = 0.58 + 0.28 * primary + 0.14 * harmonic
        return CGFloat(min(max(normalized, 0.22), 1.0))
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { context in
            let timestamp = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<4, id: \.self) { bar in
                    let level = Self.barLevel(
                        barIndex: bar,
                        time: timestamp,
                        isPlaying: isPlaying,
                        reduceMotion: reduceMotion
                    )
                    Capsule(style: .continuous)
                        .fill(tint)
                        .frame(width: barWidth, height: height)
                        .scaleEffect(x: 1.0, y: level, anchor: .bottom)
                }
            }
            .frame(height: height, alignment: .bottom)
        }
        .accessibilityLabel(isPlaying ? "正在播放" : "已暂停")
    }
}
