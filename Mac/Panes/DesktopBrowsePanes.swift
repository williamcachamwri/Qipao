import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

// MARK: - Catalog Coda × Apple Music Liquid Glass Primitives

enum CatalogCodaMotion {
    static let heroAppear = Animation.spring(duration: 0.42, bounce: 0.14)
    static let cardHover = Animation.spring(duration: 0.25, bounce: 0.10)
    static let press = Animation.spring(duration: 0.15, bounce: 0.12)
    static let shelfToggle = Animation.spring(duration: 0.34, bounce: 0.06)
    static let filterMorph = Animation.snappy(duration: 0.24, extraBounce: 0.04)
}

/// Groups neighboring Liquid Glass controls in `GlassEffectContainer` on macOS 26+.
struct CatalogCodaGlassGroup<Content: View>: View {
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

/// Reusable circular Liquid Glass surface (`38×38pt` Coda Follow / Collect / More button & carousel paddle).
struct CatalogCodaCircleGlassModifier: ViewModifier {
    var diameter: CGFloat = 38
    var isHighlighted: Bool = false
    var isHovered: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        let base = content
            .frame(width: diameter, height: diameter)
            .contentShape(.circle)
            .opacity(appearsActive ? 1.0 : 0.72)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            base
                .background(
                    (isHighlighted ? MusicTint.accent.opacity(0.14) : Color.primary.opacity(isHovered ? 0.065 : 0.02)),
                    in: .circle
                )
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            fallbackCircle(base)
        }
        #else
        fallbackCircle(base)
        #endif
    }

    private func fallbackCircle<V: View>(_ content: V) -> some View {
        let topSpecular = colorScheme == .dark ? 0.26 : 0.62
        let fillSheen = colorScheme == .dark ? 0.12 : 0.44
        return content
            .background(.ultraThinMaterial, in: .circle)
            .background(
                (isHighlighted ? MusicTint.accent.opacity(0.14) : Color.primary.opacity(isHovered ? 0.055 : 0.02)),
                in: .circle
            )
            .overlay {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [.white.opacity(fillSheen), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .allowsHitTesting(false)
            }
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isHovered ? min(topSpecular + 0.12, 0.85) : topSpecular),
                                Color.primary.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: .black.opacity(isHovered ? 0.16 : 0.09),
                radius: isHovered ? 10 : 5,
                y: isHovered ? 4 : 2
            )
    }
}

/// Coda signature `38×38pt` circular Liquid Glass button style with spring hover & press.
struct CatalogCodaCircleGlassButtonStyle: ButtonStyle {
    var diameter: CGFloat = 38
    var isHighlighted: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(
                CatalogCodaCircleGlassModifier(
                    diameter: diameter,
                    isHighlighted: isHighlighted,
                    isHovered: isHovered
                )
            )
            .scaleEffect(
                configuration.isPressed
                    ? 0.93
                    : (isHovered && !reduceMotion ? 1.04 : 1.0)
            )
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : CatalogCodaMotion.press, value: configuration.isPressed)
            .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
    }
}

/// Coda signature wide high-contrast Primary Play Capsule (`~142pt × 40pt`, inverse obsidian/ivory fill + Liquid Glass sheen + `0.96` tactile spring press).
struct CatalogCodaPrimaryPlayButtonStyle: ButtonStyle {
    var minWidth: CGFloat = 142
    var height: CGFloat = 40

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let isDark = colorScheme == .dark
        let fillColor = isDark
            ? Color(red: 0.96, green: 0.965, blue: 0.98)
            : Color(red: 0.055, green: 0.06, blue: 0.075)
        let labelColor = isDark
            ? Color(red: 0.06, green: 0.065, blue: 0.08)
            : Color.white

        let pill = configuration.label
            .font(.system(size: 14.5, weight: .semibold))
            .foregroundStyle(labelColor)
            .padding(.horizontal, 24)
            .frame(minWidth: minWidth, minHeight: height, maxHeight: height)
            .background(fillColor, in: .capsule)
            .overlay {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                .white.opacity(isDark ? 0.32 : (isHovered ? 0.18 : 0.11)),
                                .clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .allowsHitTesting(false)
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(isDark ? 0.55 : 0.24),
                                Color.primary.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
                    .allowsHitTesting(false)
            }
            .contentShape(.capsule)
            .shadow(
                color: .black.opacity(isHovered ? 0.24 : 0.14),
                radius: isHovered ? 14 : 8,
                y: isHovered ? 6 : 3
            )
            .opacity(!isEnabled ? 0.45 : (appearsActive ? 1.0 : 0.78))

        return glassEnhancedCapsule(pill)
            .scaleEffect(
                configuration.isPressed
                    ? 0.96
                    : (isHovered && !reduceMotion && isEnabled ? 1.02 : 1.0)
            )
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : CatalogCodaMotion.press, value: configuration.isPressed)
            .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
    }

    @ViewBuilder
    private func glassEnhancedCapsule<V: View>(_ content: V) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content.glassEffect(.clear.interactive(), in: .capsule)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// Fallback pill Liquid Glass button style for macOS 15.0 when `.buttonStyle(.glass)` is unavailable.
struct CatalogCodaFallbackGlassButtonStyle: ButtonStyle {
    var prominent: Bool = false
    var tintColor: Color? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let resolvedTint = tintColor ?? MusicTint.accent
        let isDestructive = (tintColor == .red)
        let fg: Color = prominent
            ? (isDestructive ? .white : MusicTint.onAccent)
            : (isDestructive ? .red : Color.primary.opacity(0.90))
        let baseLabel = configuration.label
            .font(.system(size: 12.5, weight: prominent ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(fg)
            .padding(.horizontal, 12.5)
            .padding(.vertical, 6)
            .contentShape(.capsule)

        Group {
            if prominent {
                baseLabel
                    .background(resolvedTint.opacity(isHovered ? 0.90 : 1.0), in: .capsule)
                    .overlay {
                        Capsule()
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.65)
                    }
            } else {
                #if compiler(>=6.2)
                if #available(macOS 26.0, *) {
                    baseLabel
                        .glassEffect(.regular.interactive(), in: .capsule)
                } else {
                    legacySecondaryCapsule(baseLabel)
                }
                #else
                legacySecondaryCapsule(baseLabel)
                #endif
            }
        }
            .opacity(isEnabled ? 1.0 : 0.45)
            .scaleEffect(
                configuration.isPressed
                    ? 0.96
                    : (isHovered && !reduceMotion && isEnabled ? 1.02 : 1.0)
            )
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : CatalogCodaMotion.press, value: configuration.isPressed)
            .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
    }

    private func legacySecondaryCapsule<V: View>(_ label: V) -> some View {
        label
            .background(.ultraThinMaterial, in: .capsule)
            .background(Color.primary.opacity(isHovered ? 0.055 : 0.025), in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(colorScheme == .dark ? 0.24 : 0.56),
                                Color.primary.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.65
                    )
            }
    }
}

/// Tactile spring button style for custom cards, compact cells, inline icon triggers, and expandable elements.
struct CatalogCodaTactileButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.97

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1.0)
            .animation(reduceMotion ? nil : CatalogCodaMotion.press, value: configuration.isPressed)
    }
}

/// Liquid Glass filter/category chip button style (`1.02` hover, `0.96` tactile press, zero clipping in scroll strips).
struct CatalogCodaGlassChipButtonStyle: ButtonStyle {
    var isSelected: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(isSelected ? MusicTint.onAccent : Color.primary.opacity(0.88))
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .background {
                if isSelected {
                    Capsule().fill(MusicTint.accent)
                } else {
                    Capsule().fill(Color.primary.opacity(isHovered ? 0.11 : 0.065))
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        isSelected
                            ? Color.primary.opacity(0.12)
                            : Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10),
                        lineWidth: 0.6
                    )
            }
            .contentShape(.capsule)
            .scaleEffect(
                configuration.isPressed
                    ? 0.96
                    : (isHovered && !reduceMotion ? 1.02 : 1.0)
            )
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : CatalogCodaMotion.press, value: configuration.isPressed)
            .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
    }
}

extension View {
    /// Upgrades standard action buttons to high-contrast monochrome prominent pills or native `.glass` buttons.
    @ViewBuilder
    func catalogGlassActionButton(prominent: Bool = false, tintColor: Color? = nil) -> some View {
        self.buttonStyle(CatalogCodaFallbackGlassButtonStyle(prominent: prominent, tintColor: tintColor))
    }

    /// Wraps custom pill/card surfaces in Liquid Glass on macOS 26+ with `.ultraThinMaterial` specular fallback on macOS 15.
    @ViewBuilder
    func catalogLiquidGlassCapsule(interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                self.glassEffect(.regular, in: .capsule)
            }
        } else {
            self
                .background(.ultraThinMaterial, in: .capsule)
                .overlay {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.32), Color.primary.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.65
                        )
                }
        }
        #else
        self
            .background(.ultraThinMaterial, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.32), Color.primary.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.65
                    )
            }
        #endif
    }

    @ViewBuilder
    func catalogLiquidGlassRect(cornerRadius: CGFloat = 12, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
            } else {
                self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            self
                .background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.28), Color.primary.opacity(0.08)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.65
                        )
                }
        }
        #else
        self
            .background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.28), Color.primary.opacity(0.08)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.65
                    )
            }
        #endif
    }
}

/// Interactive Coda section header (`热门单曲 >`, `专辑 >`, `单曲与 EP >`, `热门视频 >`, `相似歌手 >`).
struct CatalogCodaChevronHeader<Trailing: View>: View {
    let title: String
    var isExpanded: Bool = false
    var action: (() -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    init(
        title: String,
        isExpanded: Bool = false,
        action: (() -> Void)? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.isExpanded = isExpanded
        self.action = action
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if let action {
                Button(action: action) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(tr(title))
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.primary)

                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(MusicTint.accent)
                            .offset(x: (!isExpanded && isHovered && !reduceMotion) ? 2.0 : 0)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(CatalogCodaTactileButtonStyle())
                .onHover { isHovered = $0 }
                .animation(reduceMotion ? nil : .spring(duration: 0.20, bounce: 0.12), value: isHovered)
                .help(tr(isExpanded ? "收起\(title)" : "展开全部\(title)"))
            } else {
                Text(tr(title))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
            }

            Spacer(minLength: 8)

            trailing()
        }
    }
}

/// Full-width translucent Liquid Glass pill search bar matching Coda Playlist Detail's top bar (`magnifyingglass` + `搜索歌单内歌曲` + clear button).
struct CatalogCodaSearchPillBar: View {
    @Binding var query: String
    var placeholder: String = "搜索歌单内歌曲"
    var matchCount: Int? = nil
    var totalCount: Int? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isFocused ? MusicTint.accent : .secondary)

            TextField(tr(placeholder), text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isFocused)

            if !query.isEmpty {
                if let matchCount, let totalCount, totalCount > 0 {
                    Text("\(matchCount)/\(totalCount)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }

                Button {
                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                        query = ""
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(CatalogCodaTactileButtonStyle())
                .help(tr("清除搜索"))
                .transition(.scale.combined(with: .opacity))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .frame(maxWidth: .infinity)
        .background(
            Color.primary.opacity(isFocused ? 0.055 : (isHovered ? 0.042 : 0.03)),
            in: .capsule
        )
        .catalogLiquidGlassCapsule(interactive: false)
        .overlay {
            if isFocused {
                Capsule()
                    .strokeBorder(MusicTint.accent.opacity(0.42), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isFocused)
    }
}

/// Coda × Apple Music compact track row (`42×42pt` `cornerRadius: 8` cover, `Artist - Album` subtitle,
/// accent red title + animated equalizer bars when playing, hover Liquid Glass actions, and `54pt`-inset hairline bottom divider).
struct CatalogCodaCompactTrackCell: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let track: any Playable
    let tracks: [any Playable]
    var isPicking: Bool = false
    var isSelected: Bool = false
    var showsBottomDivider: Bool = true
    var onToggleSelect: (() -> Void)? = nil
    var onRemove: ((any Playable) -> Void)? = nil
    var onMoveToTop: (() -> Void)? = nil
    var removeLabel: String = "从歌单移除"

    private let subtitleLine: String
    private let durationText: String

    @State private var isHovered = false

    init(
        track: any Playable,
        tracks: [any Playable],
        isPicking: Bool = false,
        isSelected: Bool = false,
        showsBottomDivider: Bool = true,
        onToggleSelect: (() -> Void)? = nil,
        onRemove: ((any Playable) -> Void)? = nil,
        onMoveToTop: (() -> Void)? = nil,
        removeLabel: String = "从歌单移除"
    ) {
        self.track = track
        self.tracks = tracks
        self.isPicking = isPicking
        self.isSelected = isSelected
        self.showsBottomDivider = showsBottomDivider
        self.onToggleSelect = onToggleSelect
        self.onRemove = onRemove
        self.onMoveToTop = onMoveToTop
        self.removeLabel = removeLabel
        self.subtitleLine = Self.makeSubtitleLine(for: track)
        self.durationText = Self.formatDuration(track.duration)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if isPicking {
                    Button {
                        onToggleSelect?()
                    } label: {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(isSelected ? MusicTint.accent : Color.secondary)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(CatalogCodaTactileButtonStyle())
                }

                // 42×42 rounded-square artwork (cornerRadius: 8) with hover play scrim
                Button {
                    if isPicking {
                        onToggleSelect?()
                    } else {
                        playTrack()
                    }
                } label: {
                    ZStack {
                        DesktopArtworkView(track: track, side: 42, cornerRadius: 8)
                            .frame(width: 42, height: 42)
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                            }

                        if isHovered && !isPicking {
                            CompactTrackHoverPlayScrim(trackID: track.uniqueId)
                        }
                    }
                    .frame(width: 42, height: 42)
                }
                .buttonStyle(CatalogCodaTactileButtonStyle())
                .help(localized("播放《%@》", track.displayTitle))

                // Title & `Artist - Album` subtitle
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        CompactTrackTitleLeaf(title: track.displayTitle, trackID: track.uniqueId)

                        if track.qipaoMediaType == "mv" {
                            Text("MV")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)
                                .frame(height: 13.5)
                                .background(Color.primary.opacity(0.09), in: .rect(cornerRadius: 3, style: .continuous))
                        }

                        if track.isVIPTrack {
                            QipaoTrackVIPBadge()
                        }

                        if track.isAITrack {
                            QipaoTrackAIBadge()
                        }
                    }

                    HStack(spacing: 4) {
                        if track.isDownloaded {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                        Text(subtitleLine)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                trailingAccessory
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7.5)
            .background(
                isSelected
                    ? MusicTint.accent.opacity(0.09)
                    : (isHovered ? Color.primary.opacity(0.045) : Color.clear),
                in: .rect(cornerRadius: 10, style: .continuous)
            )
            .contentShape(.rect)
            .onTapGesture(count: 2) {
                if isPicking {
                    onToggleSelect?()
                } else {
                    playTrack()
                }
            }
            .simultaneousGesture(
                TapGesture(count: 1).onEnded {
                    if isPicking {
                        onToggleSelect?()
                    }
                }
            )

            if showsBottomDivider {
                Rectangle()
                    .fill(Color.primary.opacity(isHovered ? 0.0 : 0.065))
                    .frame(height: 0.5)
                    .padding(.leading, isPicking ? 96 : 62)
                    .padding(.trailing, 8)
            }
        }
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isHovered)
        .contextMenu {
            CompactTrackContextMenuContent(
                track: track,
                tracks: tracks,
                onRemove: onRemove,
                onMoveToTop: onMoveToTop,
                removeLabel: removeLabel
            )
        }
    }

    private func playTrack() {
        let player = model.player
        if track.isVideoMedia {
            player.prefersVideoDisplay = true
        }
        if player.current?.uniqueId == track.uniqueId {
            player.toggle()
        } else {
            player.play(track, in: tracks)
        }
        if track.isVideoMedia {
            withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                model.ui.isNowPlayingPresented = true
            }
        }
    }

    @ViewBuilder
    private var trailingAccessory: some View {
        HStack(spacing: 6) {
            CompactTrackAuditionSlot(track: track, tracks: tracks, isHovered: isHovered)

            CompactTrackFavoriteSlot(track: track, isHovered: isHovered)

            if isHovered {
                Menu {
                    CompactTrackContextMenuContent(
                        track: track,
                        tracks: tracks,
                        onRemove: onRemove,
                        onMoveToTop: onMoveToTop,
                        removeLabel: removeLabel
                    )
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12.5, weight: .semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(.rect)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 28, height: 28)
                .foregroundStyle(.secondary)
            } else {
                CompactTrackDurationOrWaveLeaf(trackID: track.uniqueId, durationText: durationText)
            }
        }
    }

    private static func makeSubtitleLine(for track: any Playable) -> String {
        let performer = track.displayPerformer.trimmingCharacters(in: .whitespacesAndNewlines)
        if let album = track.albumSubtitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !album.isEmpty,
           album != track.displayTitle {
            return performer.isEmpty ? album : "\(performer) - \(album)"
        }
        return performer
    }

    private static func formatDuration(_ seconds: Int?) -> String {
        guard let seconds, seconds > 0 else { return "0:00" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// 紧凑歌曲封面悬停遮罩，仅在指针悬停时按需挂载并读取播放态。
private struct CompactTrackHoverPlayScrim: View {
    @EnvironmentObject private var player: Player
    let trackID: String

    var body: some View {
        let isPlayingCurrent = (player.current?.uniqueId == trackID) && player.isPlaying
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.black.opacity(0.42))
                .frame(width: 42, height: 42)
            Image(systemName: isPlayingCurrent ? "pause.fill" : "play.fill")
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}

/// 紧凑歌曲标题叶节点，将当前曲目高亮隔离在单行文本内。
private struct CompactTrackTitleLeaf: View {
    @EnvironmentObject private var player: Player
    let title: String
    let trackID: String

    var body: some View {
        let isCurrent = player.current?.uniqueId == trackID
        Text(title)
            .font(.system(size: 13.5, weight: isCurrent ? .semibold : .medium))
            .foregroundStyle(isCurrent ? MusicTint.accent : Color.primary)
            .lineLimit(1)
    }
}

/// 紧凑歌曲副歌试听叶节点，仅在试听中或悬停时挂载按钮。
private struct CompactTrackAuditionSlot: View {
    @EnvironmentObject private var player: Player
    let track: any Playable
    let tracks: [any Playable]
    let isHovered: Bool

    var body: some View {
        let isAuditioning = player.auditionTrackID == track.uniqueId
        if isAuditioning || isHovered {
            Button {
                player.toggleChorusAudition(track, in: tracks)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: isAuditioning && player.isPlaying ? "stop.fill" : "waveform")
                        .font(.system(size: 8.5, weight: .bold))
                    Text(isAuditioning ? "\(max(1, player.auditionRemainingSeconds))s" : tr("副歌"))
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .lineLimit(1)
                        .fixedSize()
                }
                .foregroundStyle(isAuditioning ? MusicTint.onAccent : Color.secondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    isAuditioning ? AnyShapeStyle(MusicTint.accent) : AnyShapeStyle(Color.primary.opacity(0.065)),
                    in: .capsule
                )
            }
            .buttonStyle(CatalogCodaTactileButtonStyle())
            .help(tr(isAuditioning ? "停止副歌试听" : "试听 30 秒副歌高潮"))
        }
    }
}

/// 紧凑歌曲红心收藏叶节点，将本地曲库订阅限制在图标内。
private struct CompactTrackFavoriteSlot: View {
    @EnvironmentObject private var library: Library
    let track: any Playable
    let isHovered: Bool

    var body: some View {
        let isKept = library.isFavorite(track.uniqueId)
        if isKept || isHovered {
            Button {
                library.toggleFavorite(track)
            } label: {
                Image(systemName: isKept ? "heart.fill" : "heart")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isKept ? MusicTint.accent : .secondary)
                    .symbolEffect(.bounce, value: isKept)
                    .frame(width: 24, height: 24)
                    .contentShape(.circle)
            }
            .buttonStyle(CatalogCodaTactileButtonStyle())
            .help(tr(isKept ? "取消喜欢" : "喜欢"))
        }
    }
}

/// 紧凑歌曲尾部时长或播放声波叶节点。
private struct CompactTrackDurationOrWaveLeaf: View {
    @EnvironmentObject private var player: Player
    let trackID: String
    let durationText: String

    var body: some View {
        if player.current?.uniqueId == trackID {
            QipaoSoundWaveBars(isPlaying: player.isPlaying, color: MusicTint.accent)
                .frame(width: 38, alignment: .trailing)
        } else {
            Text(durationText)
                .font(.system(size: 12, weight: .regular).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(minWidth: 38, alignment: .trailing)
        }
    }
}

/// 紧凑歌曲上下文菜单内容，按需在菜单展开时读取播放与收藏状态。
private struct CompactTrackContextMenuContent: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    let track: any Playable
    let tracks: [any Playable]
    let onRemove: ((any Playable) -> Void)?
    let onMoveToTop: (() -> Void)?
    let removeLabel: String

    var body: some View {
        let isAuditioning = player.auditionTrackID == track.uniqueId
        let isKept = library.isFavorite(track.uniqueId)

        Button(tr("立即播放"), systemImage: "play.fill") {
            player.play(track, in: tracks)
        }

        Button(tr(isAuditioning ? "停止副歌试听" : "试听 30 秒副歌高潮"), systemImage: "waveform") {
            player.toggleChorusAudition(track, in: tracks)
        }

        Button(tr("下一首播放"), systemImage: "text.line.first.and.arrowtriangle.forward") {
            player.playNext(track)
        }

        if !track.uniqueId.hasPrefix("local:") {
            Button(tr("开启相似歌曲漫游"), systemImage: "sparkles") {
                let held = track
                Task {
                    await model.catalog.startRelatedRadio(seedTrack: held, player: player, library: library)
                }
            }
        }

        Divider()

        Button(isKept ? tr("取消喜欢") : tr("喜欢"), systemImage: isKept ? "heart.slash" : "heart") {
            library.toggleFavorite(track)
        }

        if !track.isDownloaded && !track.uniqueId.hasPrefix("local:") {
            Button(tr("下载到本地"), systemImage: "arrow.down.circle") {
                let sound = player, held = track
                Task { await sound.download(held) }
            }
        }

        if let qTrack = track as? QipaoTrack {
            if let album = qTrack.album, !album.id.isEmpty {
                Button(tr("查看专辑《\(album.name)》"), systemImage: "square.stack") {
                    model.ui.navigate(to: .album(album))
                }
            }
            if let firstArtist = qTrack.artists?.first,
               (!firstArtist.id.isEmpty || firstArtist.isPureUserCreator) {
                let targetLabel = firstArtist.isPureUserCreator
                    ? tr("查看创作者「\(firstArtist.displayName)」")
                    : tr("查看歌手「\(firstArtist.displayName)」")
                Button(targetLabel, systemImage: firstArtist.isPureUserCreator ? "person.crop.circle" : "music.mic") {
                    model.catalog.navigateToArtistOrCreator(firstArtist, ui: model.ui)
                }
            }
        }

        if let onMoveToTop {
            Button(tr("置顶至歌单首位"), systemImage: "arrow.up.to.line") {
                onMoveToTop()
            }
        }

        Button(tr("查看歌曲评论"), systemImage: "bubble.left.and.bubble.right") {
            if player.current?.uniqueId != track.uniqueId {
                player.play(track, in: tracks)
            }
            model.ui.inspector = .comments
        }

        Button(tr("生成歌词海报…"), systemImage: "photo.artframe") {
            model.ui.openLyricPoster(for: track)
        }

        if !track.uniqueId.hasPrefix("local:") {
            Button(tr("复制分享口令"), systemImage: "square.and.arrow.up") {
                let held = track
                Task {
                    await model.catalog.copyShareLink(
                        itemType: "track",
                        itemID: held.uniqueId,
                        title: held.displayTitle,
                        subtitle: held.displayPerformer
                    )
                }
            }
        }

        Divider()
        DesktopPlaylistMenuItems(track: track)

        if let onRemove {
            Divider()
            Button(tr(removeLabel), systemImage: "minus.circle", role: .destructive) {
                onRemove(track)
            }
        }
    }
}

struct DesktopShelf<Content: View>: View {
    let title: String
    var showsSeeAll = false
    var seeAll: () -> Void = {}
    @ViewBuilder var content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHeaderHovered = false

    private static var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 148, maximum: 206), spacing: 24)]
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center, spacing: 10) {
                if showsSeeAll {
                    Button(action: seeAll) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(tr(title))
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(.primary)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(MusicTint.accent)
                                .offset(x: isHeaderHovered && !reduceMotion ? 2.0 : 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.98))
                    .onHover { isHeaderHovered = $0 }
                    .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHeaderHovered)
                } else {
                    Text(tr(title))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.primary)
                }

                Spacer()

                if showsSeeAll {
                    Button(action: seeAll) {
                        HStack(spacing: 4) {
                            Text(tr("查看全部"))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                        }
                    }
                    .catalogGlassActionButton()
                    .controlSize(.small)
                }
            }
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: 20) {
                content()
            }
        }
    }
}

/// Widescreen `16:9` MV / Music Video card with Liquid Glass play overlay, spring hover lift, and monospaced duration badge.
struct DesktopVideoCard: View {
    let track: QipaoTrack
    let onPlay: () -> Void
    private let durationLabel: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private static let bottomScrim = LinearGradient(
        colors: [.clear, .black.opacity(0.56)],
        startPoint: .center,
        endPoint: .bottom
    )

    init(track: QipaoTrack, onPlay: @escaping () -> Void) {
        self.track = track
        self.onPlay = onPlay
        self.durationLabel = Self.formatDuration(track.durationSeconds)
    }

    private static func formatDuration(_ secs: Int?) -> String? {
        guard let secs, secs > 0 else { return nil }
        if secs >= 3600 {
            return String(format: "%d:%02d:%02d", secs / 3600, (secs % 3600) / 60, secs % 60)
        }
        return String(format: "%d:%02d", secs / 60, secs % 60)
    }

    private var badgeTitle: String {
        if track.isLongFormVideo {
            return tr("长视频")
        }
        return track.effectiveMediaType == "mv" ? "MV" : tr("视频")
    }

    var body: some View {
        Button(action: onPlay) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay {
                        ZStack(alignment: .bottomTrailing) {
                            DesktopArtworkView(url: track.coverURL(sidePixels: 480), side: 240, cornerRadius: 0)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                                .scaleEffect(isHovered && !reduceMotion ? 1.035 : 1.0)

                            Self.bottomScrim

                            HStack {
                                Text(badgeTitle)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.95))
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2.5)
                                    .background(.ultraThinMaterial, in: .capsule)
                                    .environment(\.colorScheme, .dark)

                                Spacer()

                                if let dur = durationLabel {
                                    Text(dur)
                                        .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                                        .foregroundStyle(.white.opacity(0.95))
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 2.5)
                                        .background(.black.opacity(0.52), in: .capsule)
                                }
                            }
                            .padding(9)

                            if isHovered {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(.white)
                                    .modifier(
                                        CatalogCodaCircleGlassModifier(
                                            diameter: 40,
                                            isHighlighted: false,
                                            isHovered: true
                                        )
                                    )
                                    .environment(\.colorScheme, .dark)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .transition(.scale(scale: 0.88).combined(with: .opacity))
                            }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [.white.opacity(isHovered ? 0.28 : 0.14), Color.primary.opacity(0.08)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.65
                            )
                    }
                    .shadow(
                        color: .black.opacity(isHovered ? 0.20 : 0.08),
                        radius: isHovered ? 14 : 6,
                        y: isHovered ? 6 : 2.5
                    )

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(track.name)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(track.artistDisplayName)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .scaleEffect(isHovered && !reduceMotion ? 1.015 : 1.0)
            .contentShape(.rect)
        }
        .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.98))
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
        .contextMenu {
            DesktopVideoCardContextMenu(track: track, onPlay: onPlay)
        }
    }
}

/// 视频卡片右键菜单叶节点，避免卡片主体订阅本地曲库。
private struct DesktopVideoCardContextMenu: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    let track: QipaoTrack
    let onPlay: () -> Void

    var body: some View {
        let isLiked = library.isFavorite(track.uniqueId)
        Button(tr("立即播放视频"), systemImage: "play.fill", action: onPlay)
        Button(
            tr(isLiked ? "取消收藏视频" : "收藏此视频"),
            systemImage: isLiked ? "heart.slash" : "heart"
        ) {
            library.toggleFavorite(track)
        }
        if let firstArt = track.artists?.first, (!firstArt.id.isEmpty || firstArt.isPureUserCreator) {
            Button(
                tr(firstArt.isPureUserCreator ? "查看创作者主页" : "查看歌手详情"),
                systemImage: "person.crop.circle"
            ) {
                model.catalog.navigateToArtistOrCreator(firstArt, ui: model.ui)
            }
        }
        ForEach(Array(track.extractedHashtags.prefix(3)), id: \.self) { tag in
            Button("#\(tag)", systemImage: "number") {
                model.catalog.openHashtagTopic(tag, ui: model.ui)
            }
        }
        if let firstArt = track.artists?.first {
            let targetID = firstArt.isPureUserCreator ? (firstArt.userInfo?.id ?? firstArt.id) : firstArt.id
            let targetType = firstArt.isPureUserCreator ? "user" : "artist"
            if !targetID.isEmpty {
                Divider()
                let blocked = model.catalog.isEntityBlocked(targetID)
                Button(
                    tr(blocked ? "移出黑名单" : "拉黑该创作者"),
                    systemImage: blocked ? "hand.raised.slash" : "hand.raised"
                ) {
                    let name = firstArt.displayName.isEmpty ? track.artistDisplayName : firstArt.displayName
                    Task {
                        await model.catalog.setAccountBlocked(
                            id: targetID,
                            itemType: targetType,
                            name: name,
                            blocked: !blocked
                        )
                    }
                }
            }
        }
    }
}

// MARK: - Home Pane (`推荐` + `为你精选` + `听歌模式` + `个性电台`)

struct DesktopHomePane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRefreshingRadio = false
    @State private var homeAppeared = false

    var body: some View {
        let _ = AppLocalization.shared.language
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                HStack(alignment: .center, spacing: 12) {
                    Text(tr("推荐"))
                        .font(.system(size: 28, weight: .bold))

                    if let modeID = catalog.activeSceneModeID,
                       let active = catalog.sceneModes.first(where: { $0.id == modeID }) {
                        DesktopActiveSceneModeBadge(title: active.localizedTitle)
                    }

                    Spacer()

                    CatalogCodaGlassGroup(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                model.ui.showsAICreationStudioSheet = true
                            } label: {
                                Label(tr("AI 创作"), systemImage: "sparkles")
                            }
                            .catalogGlassActionButton()

                            Button {
                                model.ui.showsAIAssistantSheet = true
                            } label: {
                                Label(tr("AI 找歌"), systemImage: "waveform.and.magnifyingglass")
                            }
                            .catalogGlassActionButton()

                            Button {
                                isRefreshingRadio = true
                                let player = model.player
                                Task {
                                    await catalog.refreshDailyRadio(into: library, player: player)
                                    isRefreshingRadio = false
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.clockwise")
                                        .rotationEffect(.degrees(isRefreshingRadio && !reduceMotion ? 360 : 0))
                                        .animation(
                                            isRefreshingRadio && !reduceMotion
                                                ? .linear(duration: 0.85).repeatForever(autoreverses: false)
                                                : .default,
                                            value: isRefreshingRadio
                                        )
                                    Text(tr(isRefreshingRadio ? "刷新中…" : "换一批推荐"))
                                }
                            }
                            .catalogGlassActionButton()
                            .disabled(isRefreshingRadio)

                            if !catalog.feedTracks.isEmpty {
                                Button {
                                    let player = model.player
                                    let first = catalog.feedTracks[0]
                                    if first.isVideoMedia {
                                        player.prefersVideoDisplay = true
                                    }
                                    player.play(first, in: catalog.feedTracks)
                                    if first.isVideoMedia {
                                        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                            model.ui.isNowPlayingPresented = true
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 11.5, weight: .bold))
                                        Text(tr("播放个性电台"))
                                            .font(.system(size: 13.5, weight: .semibold))
                                    }
                                }
                                .buttonStyle(CatalogCodaPrimaryPlayButtonStyle(minWidth: 136, height: 36))
                            }
                        }
                    }
                }

                DesktopHomeHeroes()
                    .opacity(homeAppeared ? 1 : 0)
                    .offset(y: homeAppeared || reduceMotion ? 0 : 10)

                DesktopSceneModeSection()
                    .opacity(homeAppeared ? 1 : 0)
                    .offset(y: homeAppeared || reduceMotion ? 0 : 14)

                if !catalog.feedTracks.isEmpty {
                    DesktopShelf(title: "今日为你推荐") {
                        ForEach(catalog.feedTracks.prefix(12)) { track in
                            let startTrack = {
                                let player = model.player
                                if track.isVideoMedia {
                                    player.prefersVideoDisplay = true
                                }
                                player.play(track, in: catalog.feedTracks)
                                if track.isVideoMedia {
                                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                }
                            }
                            DesktopMediaCard(
                                title: track.name,
                                subtitle: track.artistDisplayName,
                                artwork: .track(track),
                                cornerRadius: 12,
                                action: startTrack,
                                playAction: startTrack
                            )
                        }
                    }
                }

                if !catalog.discoverPlaylists.isEmpty {
                    DesktopShelf(
                        title: "推荐歌单",
                        showsSeeAll: catalog.discoverPlaylists.count > 6,
                        seeAll: { model.ui.selection = .discover }
                    ) {
                        ForEach(catalog.discoverPlaylists.prefix(6)) { pl in
                            DesktopMediaCard(
                                title: pl.localizedTitle,
                                subtitle: pl.countTracks.map { tr("\($0) 首") } ?? pl.desc,
                                artwork: .url(pl.coverURL),
                                cornerRadius: 12
                            ) {
                                model.ui.navigate(to: .cloudPlaylist(pl))
                            } playAction: {
                                Task { await playCloudPlaylist(pl) }
                            }
                        }
                    }
                }

                if !catalog.videoFeedTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 15) {
                        CatalogCodaChevronHeader(
                            title: "音乐视频与 MV",
                            action: { model.ui.selection = .discover }
                        ) {
                            Button {
                                model.ui.selection = .discover
                            } label: {
                                HStack(spacing: 4) {
                                    Text(tr("查看全部"))
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .bold))
                                }
                            }
                            .catalogGlassActionButton()
                            .controlSize(.small)
                        }

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 20)],
                            alignment: .leading,
                            spacing: 18
                        ) {
                            ForEach(catalog.videoFeedTracks.prefix(4)) { videoTrack in
                                DesktopVideoCard(track: videoTrack) {
                                    let player = model.player
                                    player.prefersVideoDisplay = true
                                    player.play(videoTrack, in: catalog.videoFeedTracks)
                                    withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                        model.ui.isNowPlayingPresented = true
                                    }
                                }
                            }
                        }
                    }
                }

                let recentTracks = recent
                if !recentTracks.isEmpty {
                    DesktopShelf(
                        title: "继续收听",
                        showsSeeAll: recentTracks.count > 6,
                        seeAll: { model.ui.selection = .recent }
                    ) {
                        ForEach(Array(recentTracks.prefix(6)), id: \.uniqueId) { track in
                            DesktopMediaCard(
                                title: track.displayTitle,
                                subtitle: track.displayPerformer,
                                artwork: .track(track),
                                cornerRadius: 12
                            ) {
                                model.player.play(track, in: recentTracks)
                            } playAction: {
                                model.player.play(track, in: recentTracks)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
        }
        .navigationTitle(Text(tr("推荐")))
        .onAppear {
            if reduceMotion {
                homeAppeared = true
            } else {
                withAnimation(CatalogCodaMotion.heroAppear) {
                    homeAppeared = true
                }
            }
        }
    }

    private var recent: [any Playable] { DesktopPanes.recent(model) }

    private func playCloudPlaylist(_ pl: QipaoPlaylist) async {
        guard let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
              let first = detail.tracks.first else { return }
        library.upsertQipaoTracks(detail.tracks)
        model.player.play(first, in: detail.tracks)
    }
}

/// 推荐页顶部当前模式声波胶囊叶节点，避免整个主页随播放器重绘。
private struct DesktopActiveSceneModeBadge: View {
    @EnvironmentObject private var player: Player
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            QipaoSoundWaveBars(isPlaying: player.isPlaying, color: MusicTint.accent)
            Text(tr("正在播放：\(title)"))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MusicTint.accent)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .catalogLiquidGlassCapsule(interactive: false)
    }
}

// MARK: - Discover & Playlist Square Pane (`发现` + `官方排行榜` + `歌单广场`)

struct DesktopDiscoverPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var squareCategoryNamespace

    private var displayedSquarePlaylists: [QipaoPlaylist] {
        if !catalog.squarePlaylists.isEmpty {
            return catalog.squarePlaylists
        }
        return catalog.discoverPlaylists
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                Text(tr("发现"))
                    .font(.system(size: 28, weight: .bold))

                if !catalog.chartSections.isEmpty {
                    DesktopShelf(title: "官方排行榜") {
                        ForEach(catalog.chartSections) { chart in
                            DesktopMediaCard(
                                title: chart.localizedTitle,
                                subtitle: chart.localizedSubtitle ?? tr("\(chart.tracks.count) 首"),
                                artwork: .url(chart.tracks.first?.coverURL(sidePixels: 512)),
                                cornerRadius: 12
                            ) {
                                model.ui.navigate(
                                    to: .chart(
                                        id: chart.id,
                                        title: chart.localizedTitle,
                                        subtitle: chart.localizedSubtitle,
                                        tracks: chart.tracks
                                    )
                                )
                            } playAction: {
                                if let first = chart.tracks.first {
                                    library.upsertQipaoTracks(chart.tracks)
                                    model.player.play(first, in: chart.tracks)
                                }
                            }
                        }
                    }
                }

                // Official Qipao `听视频` / `MV` Widescreen Feed (`GET /luna/v2/feed/listen-video/module` + `POST /luna/feed/listen-video-tab`)
                if !catalog.videoFeedTracks.isEmpty || catalog.isLoadingVideoFeed || !catalog.listenVideoCategories.isEmpty {
                    let activeVideos = catalog.displayedListenVideoTracks()
                    VStack(alignment: .leading, spacing: 15) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(tr("音乐视频与听视频"))
                                .font(.system(size: 19, weight: .bold))
                            if catalog.isLoadingVideoFeed {
                                ProgressView().controlSize(.mini)
                            }
                            Spacer()
                            Button {
                                Task { await catalog.refreshActiveListenVideoSection(into: library) }
                            } label: {
                                Label(tr("换一批视频"), systemImage: "arrow.clockwise")
                            }
                            .catalogGlassActionButton()
                            .controlSize(.small)
                            .disabled(catalog.isLoadingVideoFeed)
                        }

                        listenVideoFilterStrip

                        if activeVideos.isEmpty && catalog.isLoadingVideoFeed {
                            ProgressView()
                                .controlSize(.small)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                        } else if activeVideos.isEmpty {
                            Text(tr("当前筛选下暂无视频，点击右上角「换一批视频」加载更多。"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 18)
                        } else {
                            LazyVGrid(
                                columns: [GridItem(.adaptive(minimum: 225, maximum: 310), spacing: 20)],
                                alignment: .leading,
                                spacing: 18
                            ) {
                                ForEach(activeVideos.prefix(12)) { videoTrack in
                                    DesktopVideoCard(track: videoTrack) {
                                        let player = model.player
                                        player.prefersVideoDisplay = true
                                        player.play(videoTrack, in: activeVideos)
                                        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
                                            model.ui.isNowPlayingPresented = true
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Official Qishui `#音乐话题广场` (`GET /luna/hashtag/recommend`)
                if !catalog.recommendedHashtags.isEmpty {
                    VStack(alignment: .leading, spacing: 15) {
                        Text(tr("音乐话题广场"))
                            .font(.system(size: 19, weight: .bold))

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 210, maximum: 285), spacing: 14)],
                            alignment: .leading,
                            spacing: 13
                        ) {
                            ForEach(catalog.recommendedHashtags.prefix(8)) { topic in
                                DesktopHashtagTopicGlassCard(topic: topic) {
                                    model.ui.navigate(to: .hashtag(id: topic.id, title: topic.text))
                                }
                            }
                        }
                    }
                }

                // Official Qipao `歌单广场` (`FeedPlaylistSquare` 14 Genre/Mood Categories)
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        Text(tr("歌单广场"))
                            .font(.system(size: 19, weight: .bold))
                        if catalog.isLoadingSquare {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }

                    if !catalog.squareCategories.isEmpty {
                        squareCategoryStrip
                    }

                    if !displayedSquarePlaylists.isEmpty {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 148, maximum: 206), spacing: 24)],
                            alignment: .leading,
                            spacing: 20
                        ) {
                            ForEach(displayedSquarePlaylists) { pl in
                                DesktopMediaCard(
                                    title: pl.localizedTitle,
                                    subtitle: pl.desc ?? pl.countTracks.map { tr("\($0) 首") },
                                    artwork: .url(pl.coverURL),
                                    cornerRadius: 12
                                ) {
                                    model.ui.navigate(to: .cloudPlaylist(pl))
                                } playAction: {
                                    let player = model.player
                                    Task {
                                        if let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
                                           let first = detail.tracks.first {
                                            library.upsertQipaoTracks(detail.tracks)
                                            player.play(first, in: detail.tracks)
                                        }
                                    }
                                }
                            }
                        }
                        .opacity(catalog.isLoadingSquare ? 0.58 : 1.0)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: catalog.isLoadingSquare)
                    } else if catalog.isLoadingSquare {
                        ProgressView()
                            .controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 44)
                    }
                }
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 26)
        }
        .navigationTitle(Text(tr("发现")))
        .task {
            if catalog.squareCategories.isEmpty {
                await catalog.selectSquareCategory(0)
            }
        }
    }

    private var listenVideoFilterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            CatalogCodaGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    listenVideoPill(title: tr("全部"), filterID: nil)
                    listenVideoPill(title: tr("长视频歌单 (10p+)"), filterID: -1)
                    listenVideoPill(title: tr("MV 单曲"), filterID: -2)
                    ForEach(catalog.listenVideoCategories) { cat in
                        listenVideoPill(title: cat.localizedName, filterID: cat.id)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func listenVideoPill(title: String, filterID: Int64?) -> some View {
        let selected = (catalog.selectedListenVideoFilter == filterID)
        return Button {
            guard catalog.selectedListenVideoFilter != filterID else { return }
            Task { await catalog.selectListenVideoFilter(filterID, library: library) }
        } label: {
            Text(title)
        }
        .buttonStyle(CatalogCodaGlassChipButtonStyle(isSelected: selected))
        .animation(reduceMotion ? nil : CatalogCodaMotion.filterMorph, value: catalog.selectedListenVideoFilter)
    }

    private var squareCategoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(catalog.squareCategories) { cat in
                    let isSelected = catalog.selectedSquareCategoryID == cat.id
                    Button {
                        guard catalog.selectedSquareCategoryID != cat.id else { return }
                        Task { await catalog.selectSquareCategory(cat.id) }
                    } label: {
                        Text(cat.localizedName)
                    }
                    .buttonStyle(CatalogCodaGlassChipButtonStyle(isSelected: isSelected))
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct DesktopHashtagTopicGlassCard: View {
    let topic: QipaoHashtagInfo
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Text("#")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(MusicTint.accent)
                    Text(topic.text)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(isHovered ? MusicTint.accent : Color.secondary)
                        .offset(x: isHovered && !reduceMotion ? 2.0 : 0)
                }

                if let desc = topic.description ?? topic.prompt, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let views = topic.viewCount, views > 0 {
                    Text(
                        views >= 10_000
                            ? String(format: "%.1fw ", Double(views) / 10_000.0) + tr("人正在参与讨论")
                            : "\(views) " + tr("人正在参与讨论")
                    )
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .catalogLiquidGlassRect(cornerRadius: 12, interactive: true)
            .scaleEffect(isHovered && !reduceMotion ? 1.02 : 1.0)
            .shadow(
                color: .black.opacity(isHovered ? 0.14 : 0.05),
                radius: isHovered ? 10 : 4,
                y: isHovered ? 4 : 1.5
            )
            .contentShape(.rect(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(CatalogCodaTactileButtonStyle(pressedScale: 0.97))
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
    }
}

// MARK: - Playlists Pane (Cloud + Collected + Local)

/// 歌单页收藏与本机首曲封面缓存盒，避免输入歌单名时重复查询数据库。
@MainActor
private final class PlaylistsPaneMemo {
    private var cachedMixed: [QipaoMixedCollectionItem] = []
    private var cachedCollected: [QipaoPlaylist] = []
    private var hasResolvedMixed = false

    private var cachedLocalPlaylists: [StoredPlaylist] = []
    private var cachedTrackCount = -1
    private var cachedFirstTracks: [Int64: StoreTrack] = [:]

    func collectedPlaylists(from mixed: [QipaoMixedCollectionItem]) -> [QipaoPlaylist] {
        if !hasResolvedMixed || cachedMixed != mixed {
            hasResolvedMixed = true
            cachedMixed = mixed
            cachedCollected = mixed.compactMap(\.playlist)
        }
        return cachedCollected
    }

    func firstTracks(in library: Library) -> [Int64: StoreTrack] {
        let locals = library.playlists
        let totalCount = library.trackCount
        if cachedTrackCount != totalCount || cachedLocalPlaylists != locals {
            cachedTrackCount = totalCount
            cachedLocalPlaylists = locals
            var map: [Int64: StoreTrack] = [:]
            map.reserveCapacity(locals.count)
            for list in locals {
                if let first = library.firstTrack(in: list.id) {
                    map[list.id] = first
                }
            }
            cachedFirstTracks = map
        }
        return cachedFirstTracks
    }
}

struct DesktopPlaylistsPane: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController
    @State private var showsCreation = false
    @State private var showsExternalImport = false
    @State private var name = ""
    @State private var paneMemo = PlaylistsPaneMemo()

    var body: some View {
        let _ = AppLocalization.shared.language
        let collectedPlaylists = paneMemo.collectedPlaylists(from: catalog.mixedCollections)
        let firstTracksByID = paneMemo.firstTracks(in: library)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(tr("歌单"))
                        .font(.system(size: 28, weight: .bold))
                    Spacer()

                    CatalogCodaGlassGroup(spacing: 10) {
                        HStack(spacing: 10) {
                            Button {
                                showsExternalImport = true
                            } label: {
                                Label(tr("导入外部歌单…"), systemImage: "square.and.arrow.down")
                            }
                            .catalogGlassActionButton()

                            Button {
                                name = ""
                                showsCreation = true
                            } label: {
                                Label(tr("新建歌单"), systemImage: "plus")
                            }
                            .catalogGlassActionButton(prominent: true, tintColor: MusicTint.accent)
                        }
                    }
                }

                if catalog.cloudPlaylists.isEmpty && collectedPlaylists.isEmpty && library.playlists.isEmpty {
                    ContentUnavailableView(
                        tr("暂无歌单"),
                        systemImage: "music.note.list",
                        description: Text(tr("创建新歌单，或从歌单广场收藏你喜爱的歌单。"))
                    )
                    .padding(.top, 60)
                } else {
                    if !catalog.cloudPlaylists.isEmpty {
                        DesktopShelf(title: "创建的歌单") {
                            ForEach(catalog.cloudPlaylists) { pl in
                                DesktopMediaCard(
                                    title: pl.localizedTitle,
                                    subtitle: pl.countTracks.map { tr("\($0) 首") },
                                    artwork: .url(pl.coverURL)
                                ) {
                                    model.ui.navigate(to: .cloudPlaylist(pl))
                                } playAction: {
                                    let player = model.player
                                    Task {
                                        if let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
                                           let first = detail.tracks.first {
                                            library.upsertQipaoTracks(detail.tracks)
                                            player.play(first, in: detail.tracks)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !collectedPlaylists.isEmpty {
                        DesktopShelf(title: "收藏的歌单") {
                            ForEach(collectedPlaylists) { pl in
                                DesktopMediaCard(
                                    title: pl.localizedTitle,
                                    subtitle: pl.countTracks.map { tr("\($0) 首") },
                                    artwork: .url(pl.coverURL)
                                ) {
                                    model.ui.navigate(to: .cloudPlaylist(pl))
                                } playAction: {
                                    let player = model.player
                                    Task {
                                        if let detail = try? await catalog.playlistService.getPlaylistDetail(playlistID: pl.id, count: 80),
                                           let first = detail.tracks.first {
                                            library.upsertQipaoTracks(detail.tracks)
                                            player.play(first, in: detail.tracks)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if !library.playlists.isEmpty {
                        DesktopShelf(title: "本机歌单") {
                            ForEach(library.playlists) { list in
                                let firstTrack = firstTracksByID[list.id]
                                DesktopMediaCard(
                                    title: list.name,
                                    subtitle: tr("\(list.trackCount) 首"),
                                    artwork: firstTrack.map { .track($0) } ?? .glyph("music.note.list")
                                ) {
                                    model.ui.navigate(to: .localPlaylist(list.id))
                                } playAction: {
                                    let tracks = library.tracks(in: list.id)
                                    if let first = tracks.first {
                                        model.player.play(first, in: tracks)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
        }
        .navigationTitle(Text(tr("歌单")))
        .sheet(isPresented: $showsCreation) {
            DesktopNameSheet(title: "新建歌单", placeholder: "输入歌单名称", name: $name) {
                let targetName = name
                showsCreation = false
                Task {
                    await catalog.createCloudPlaylist(named: targetName, library: library)
                }
            }
        }
        .sheet(isPresented: $showsExternalImport) {
            DesktopExternalPlaylistImporterSheet { created in
                showsExternalImport = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(240))
                    model.ui.navigate(to: .cloudPlaylist(created))
                }
            }
            .environment(model)
            .environmentObject(catalog)
            .environmentObject(library)
            .environmentObject(model.player)
        }
    }
}

// MARK: - Cloud Playlist, Local Playlist, Album, and Artist Detail Pages

struct DesktopCloudPlaylistDetail: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    let playlist: QipaoPlaylist

    @State private var tracks: [QipaoTrack] = []
    @State private var cachedReleaseTimestamp: Int64?
    @State private var fullPlaylist: QipaoPlaylist?
    @State private var isLoading = true
    @State private var showsEditSheet = false
    @State private var showsCommentsSheet = false
    @State private var confirmsDelete = false
    @State private var editTitle = ""
    @State private var editDesc = ""
    @State private var editIsPrivate = false
    @State private var localShareDelta = 0
    @State private var liveCommentCountOverride: Int?

    private static func computeLatestTimestamp(in list: [QipaoTrack]) -> Int64? {
        var latest: Int64?
        for item in list where item.date > 0 {
            if let current = latest {
                if item.date > current { latest = item.date }
            } else {
                latest = item.date
            }
        }
        return latest
    }

    private func updateTracks(_ updated: [QipaoTrack]) {
        tracks = updated
        cachedReleaseTimestamp = Self.computeLatestTimestamp(in: updated)
    }

    private var info: QipaoPlaylist {
        fullPlaylist ?? playlist
    }

    private var isOwned: Bool {
        catalog.isOwnedPlaylist(info, myUserID: session.profile?.id)
    }

    private var isEditableOwned: Bool {
        isOwned && !info.isFavoritePlaylist && !info.isSystemSyncedPlaylist
    }

    private var resolvedCommentCount: Int {
        if let override = liveCommentCountOverride {
            return override
        }
        if let cached = catalog.commentCountCache[info.id] {
            return max(cached, info.stats?.countComment ?? 0)
        }
        return info.stats?.countComment ?? 0
    }

    private var resolvedShareCount: Int {
        (info.stats?.countShared ?? 0) + localShareDelta
    }

    var body: some View {
        let _ = AppLocalization.shared.language
        let collected = catalog.isPlaylistCollected(info.id)

        DesktopCollectionHeroPage(
            eyebrow: tr(info.isPrivate == true ? "隐私歌单" : "公开歌单"),
            title: info.localizedTitle,
            authorLine: info.owner?.displayName ?? tr("汽水音乐"),
            creatorAvatarURL: info.owner?.bestAvatarURL,
            creatorVIPTier: info.owner?.vipTier ?? .none,
            onTapAuthor: info.owner.flatMap { owner in
                guard !owner.id.isEmpty else { return nil }
                return {
                    if owner.id == session.profile?.id {
                        model.ui.openProfile()
                    } else {
                        model.ui.navigate(to: .user(owner))
                    }
                }
            },
            descriptionLine: info.desc,
            artworkURL: info.coverURL,
            searchPlaceholder: "搜索歌单内歌曲",
            releaseTimestamp: cachedReleaseTimestamp,
            tracks: tracks,
            isLoading: isLoading,
            isCollected: isOwned ? nil : collected,
            collectCount: isOwned ? nil : info.stats?.countCollected,
            onToggleCollect: isOwned ? nil : {
                Task { await catalog.togglePlaylistCollected(info) }
            },
            commentCount: info.isSystemSyncedPlaylist ? nil : resolvedCommentCount,
            onOpenComments: info.isSystemSyncedPlaylist ? nil : {
                showsCommentsSheet = true
            },
            shareCount: resolvedShareCount,
            onShare: {
                let target = info
                localShareDelta += 1
                Task {
                    await catalog.copyShareLink(
                        itemType: "playlist",
                        itemID: target.id,
                        title: target.title,
                        subtitle: target.owner?.displayName
                    )
                }
            },
            isPrivateOwned: isEditableOwned ? (info.isPrivate ?? false) : nil,
            onTogglePrivacyOwned: isEditableOwned ? {
                let current = info
                var optimistic = current
                optimistic.isPrivate = !(current.isPrivate ?? false)
                fullPlaylist = optimistic
                Task {
                    let committed = await catalog.toggleCloudPlaylistPrivacy(current)
                    var synced = fullPlaylist ?? current
                    synced.isPrivate = committed
                    fullPlaylist = synced
                }
            } : nil,
            onEditOwned: isEditableOwned ? {
                editTitle = info.title
                editDesc = info.desc ?? ""
                editIsPrivate = info.isPrivate ?? false
                showsEditSheet = true
            } : nil,
            onDeleteOwned: isEditableOwned ? {
                confirmsDelete = true
            } : nil,
            onRemove: isOwned ? { removed in
                var remaining = tracks
                remaining.removeAll { $0.id == removed.uniqueId }
                updateTracks(remaining)
                Task { await catalog.removeTrack(removed, fromCloudPlaylist: info.id) }
            } : nil,
            onReorderOwned: isEditableOwned ? { orderedPlayables in
                let reordered = orderedPlayables.compactMap { $0 as? QipaoTrack }
                guard reordered.count == tracks.count, reordered.count >= 2 else { return }
                updateTracks(reordered)
                Task {
                    await catalog.reorderCloudPlaylistTracks(
                        playlistID: info.id,
                        orderedTracks: reordered
                    )
                }
            } : nil
        )
        .task(id: playlist.id) {
            isLoading = true
            localShareDelta = 0
            liveCommentCountOverride = nil
            cachedReleaseTimestamp = nil
            defer { isLoading = false }
            if playlist.isFavoritePlaylist, !catalog.likedTracks.isEmpty {
                updateTracks(catalog.likedTracks)
                isLoading = false
            }
            if let resp = try? await catalog.playlistService.getPlaylistDetail(playlistID: playlist.id, cursor: "0", count: 100) {
                fullPlaylist = resp.playlist ?? playlist
                var accumulated = resp.tracks
                var seen = Set(accumulated.map(\.id))
                updateTracks(accumulated)
                isLoading = false
                library.upsertQipaoTracks(resp.tracks)

                var hasMore = (resp.hasMore == true)
                var cursor = resp.nextCursor ?? ""
                var pageGuard = 0
                while hasMore, !cursor.isEmpty, pageGuard < 25, !Task.isCancelled {
                    pageGuard += 1
                    guard let nextPage = try? await catalog.playlistService.getPlaylistDetail(
                        playlistID: playlist.id,
                        cursor: cursor,
                        count: 100
                    ) else { break }
                    let fresh = nextPage.tracks.filter { seen.insert($0.id).inserted }
                    if !fresh.isEmpty {
                        accumulated.append(contentsOf: fresh)
                        updateTracks(accumulated)
                        library.upsertQipaoTracks(fresh)
                    }
                    let nextCur = nextPage.nextCursor ?? ""
                    hasMore = (nextPage.hasMore == true) && !nextCur.isEmpty && nextCur != cursor
                    cursor = nextCur
                }
            }
        }
        .sheet(isPresented: $showsCommentsSheet) {
            DesktopPlaylistCommentsSheet(
                playlist: info,
                onCommentCountChanged: { updatedCount in
                    liveCommentCountOverride = max(updatedCount, info.stats?.countComment ?? 0)
                }
            )
            .environment(model)
            .environmentObject(model.player)
            .environmentObject(catalog)
            .environmentObject(session)
        }
        .sheet(isPresented: $showsEditSheet) {
            DesktopEditPlaylistSheet(
                title: $editTitle,
                descriptionText: $editDesc,
                isPrivate: $editIsPrivate,
                currentCoverURL: info.coverURL
            ) { pickedJPEGData, pickedPreviewURL in
                let updatedName = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                let updatedDesc = editDesc.trimmingCharacters(in: .whitespacesAndNewlines)
                let updatedPrivate = editIsPrivate
                showsEditSheet = false
                guard !updatedName.isEmpty else { return }
                var copy = info
                copy.title = updatedName
                copy.desc = updatedDesc
                copy.isPrivate = updatedPrivate
                if let pickedPreviewURL {
                    copy.urlCover = QipaoURLInfo(urls: [pickedPreviewURL.absoluteString])
                }
                fullPlaylist = copy
                Task {
                    var uploadedCoverURI: String?
                    if let pickedJPEGData {
                        uploadedCoverURI = try? await catalog.commentService.uploadImageData(pickedJPEGData, width: 800, height: 800)
                    }
                    await catalog.updateCloudPlaylist(
                        playlistID: info.id,
                        name: updatedName,
                        description: updatedDesc,
                        isPrivate: updatedPrivate,
                        coverURI: uploadedCoverURI,
                        localCoverPreviewURL: pickedPreviewURL
                    )
                }
            }
        }
        .confirmationDialog(tr("确定要删除歌单「\(info.localizedTitle)」吗？"), isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button(tr("删除歌单"), role: .destructive) {
                Task {
                    await catalog.deleteCloudPlaylist(playlistID: info.id)
                    dismiss()
                }
            }
            Button(tr("取消"), role: .cancel) {}
        }
    }
}

struct DesktopAlbumDetail: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    let album: QipaoAlbum

    @State private var tracks: [QipaoTrack] = []
    @State private var fullAlbum: QipaoAlbum?
    @State private var isLoading = true

    var body: some View {
        let _ = AppLocalization.shared.language
        let info = fullAlbum ?? album
        let collected = catalog.isAlbumCollected(info.id)

        DesktopCollectionHeroPage(
            eyebrow: tr("专辑"),
            title: info.name,
            authorLine: info.artistDisplayName,
            creatorAvatarURL: info.artists?.first?.avatarURL,
            onTapAuthor: info.artists?.first.flatMap { firstArtist in
                guard !firstArtist.id.isEmpty else { return nil }
                return { model.ui.navigate(to: .artist(firstArtist)) }
            },
            descriptionLine: info.desc,
            artworkURL: info.coverURL,
            searchPlaceholder: "搜索专辑内歌曲",
            releaseTimestamp: info.releaseDate,
            tracks: tracks,
            isLoading: isLoading,
            isCollected: collected,
            onToggleCollect: {
                Task { await catalog.toggleAlbumCollected(info) }
            },
            onShare: {
                let target = info
                Task {
                    await catalog.copyShareLink(
                        itemType: "album",
                        itemID: target.id,
                        title: target.name,
                        subtitle: target.artistDisplayName
                    )
                }
            }
        )
        .task(id: album.id) {
            isLoading = true
            defer { isLoading = false }
            if let resp = try? await catalog.catalogService.getAlbumDetail(albumID: album.id) {
                fullAlbum = resp.album ?? album
                tracks = resp.allPlayableTracks
                library.upsertQipaoTracks(tracks)
            }
        }
    }
}

/// 歌手详情页派生列表与足迹缓存盒，避免指针悬停与展开切换时重复遍历。
@MainActor
private final class ArtistDetailMemo {
    static let gregorianCalendar = Calendar(identifier: .gregorian)

    private var cachedTracks: [QipaoTrack] = []
    private var cachedQuery: String = ""
    private var hasResolvedTracks = false
    private var cachedFilteredTracks: [QipaoTrack] = []
    private var cachedCompactTopTracks: [QipaoTrack] = []

    private var cachedAlbums: [QipaoAlbum] = []
    private var cachedAlbumsLang: AppLanguage?
    private var cachedStudioAlbums: [QipaoAlbum] = []
    private var cachedSingleAndEPAlbums: [QipaoAlbum] = []
    private var cachedAlbumSubtitles: [String: String] = [:]

    private var cachedFootprintArtistID: String = ""
    private var cachedFootprintArtistName: String = ""
    private var cachedFootprintServerMs: Int?
    private var cachedLikedTracks: [QipaoTrack] = []
    private var cachedWallTracks: [QipaoTrack] = []
    private var cachedRecentTracks: [QipaoTrack] = []
    private var hasResolvedFootprint = false
    private var cachedFootprint: (likedCount: Int, bestWallRank: Int?, heardSongs: Int, listenMinutes: Int?) = (0, nil, 0, nil)

    private var cachedMetaArtist: QipaoArtist?
    private var cachedMetaTrackCount = -1
    private var cachedMetaAlbumCount = -1
    private var cachedMetaLang: AppLanguage?
    private var cachedRoleSubtitle: String = ""
    private var cachedStatsSummary: String = ""

    func resolveTracks(
        tracks: [QipaoTrack],
        query: String,
        isExpanded: Bool,
        compactLimit: Int
    ) -> (filtered: [QipaoTrack], displayed: [QipaoTrack]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !hasResolvedTracks || cachedTracks != tracks || cachedQuery != trimmed {
            hasResolvedTracks = true
            cachedTracks = tracks
            cachedQuery = trimmed
            cachedCompactTopTracks = Array(tracks.prefix(compactLimit))
            if trimmed.isEmpty {
                cachedFilteredTracks = tracks
            } else {
                cachedFilteredTracks = tracks.filter {
                    $0.name.localizedCaseInsensitiveContains(trimmed)
                        || $0.artistDisplayName.localizedCaseInsensitiveContains(trimmed)
                        || ($0.albumSubtitle?.localizedCaseInsensitiveContains(trimmed) == true)
                }
            }
        }
        return (cachedFilteredTracks, isExpanded ? cachedFilteredTracks : cachedCompactTopTracks)
    }

    func resolveAlbums(
        albums: [QipaoAlbum],
        language: AppLanguage,
        isSingleOrEP: (QipaoAlbum) -> Bool,
        subtitleBuilder: (QipaoAlbum) -> String
    ) -> (studio: [QipaoAlbum], singles: [QipaoAlbum], subtitles: [String: String]) {
        if cachedAlbumsLang != language || cachedAlbums != albums {
            cachedAlbumsLang = language
            cachedAlbums = albums
            var studios: [QipaoAlbum] = []
            var singles: [QipaoAlbum] = []
            var subtitles: [String: String] = [:]
            subtitles.reserveCapacity(albums.count)
            for item in albums {
                subtitles[item.id] = subtitleBuilder(item)
                if isSingleOrEP(item) {
                    singles.append(item)
                } else {
                    studios.append(item)
                }
            }
            if studios.isEmpty {
                cachedStudioAlbums = albums
                cachedSingleAndEPAlbums = []
            } else {
                cachedStudioAlbums = studios
                cachedSingleAndEPAlbums = singles
            }
            cachedAlbumSubtitles = subtitles
        }
        return (cachedStudioAlbums, cachedSingleAndEPAlbums, cachedAlbumSubtitles)
    }

    func resolveFootprint(
        for target: QipaoArtist,
        catalog: QipaoCatalogController
    ) -> (likedCount: Int, bestWallRank: Int?, heardSongs: Int, listenMinutes: Int?) {
        let liked = catalog.likedTracks
        let wall = catalog.musicWallTracks
        let recent = catalog.cloudRecentTracks
        if !hasResolvedFootprint
            || cachedFootprintArtistID != target.id
            || cachedFootprintArtistName != target.name
            || cachedFootprintServerMs != target.totalListenDurationMs
            || cachedLikedTracks != liked
            || cachedWallTracks != wall
            || cachedRecentTracks != recent {
            hasResolvedFootprint = true
            cachedFootprintArtistID = target.id
            cachedFootprintArtistName = target.name
            cachedFootprintServerMs = target.totalListenDurationMs
            cachedLikedTracks = liked
            cachedWallTracks = wall
            cachedRecentTracks = recent

            let matchTrack: (QipaoTrack) -> Bool = { t in
                (t.artists ?? []).contains { $0.id == target.id || (!target.name.isEmpty && $0.name == target.name) }
            }
            var likedCount = 0
            var uniqueIDs = Set<String>()
            for t in liked where matchTrack(t) {
                likedCount += 1
                uniqueIDs.insert(t.id)
            }
            var wallRank: Int?
            for (idx, t) in wall.enumerated() where matchTrack(t) {
                if wallRank == nil { wallRank = idx + 1 }
                uniqueIDs.insert(t.id)
            }
            for t in recent where matchTrack(t) {
                uniqueIDs.insert(t.id)
            }
            let serverMins = target.totalListenDurationMs.map { max(1, $0 / 60_000) }
            let estimatedMins = uniqueIDs.isEmpty ? nil : max(uniqueIDs.count * 4, (wallRank != nil ? 28 : 0))
            cachedFootprint = (likedCount, wallRank, uniqueIDs.count, serverMins ?? estimatedMins)
        }
        return cachedFootprint
    }

    func resolveMetadata(
        for target: QipaoArtist,
        trackCount: Int,
        albumCount: Int,
        language: AppLanguage,
        roleBuilder: (QipaoArtist) -> String,
        statsBuilder: (QipaoArtist) -> String
    ) -> (roleLine: String, statsLine: String) {
        if cachedMetaLang != language
            || cachedMetaTrackCount != trackCount
            || cachedMetaAlbumCount != albumCount
            || cachedMetaArtist != target {
            cachedMetaLang = language
            cachedMetaTrackCount = trackCount
            cachedMetaAlbumCount = albumCount
            cachedMetaArtist = target
            cachedRoleSubtitle = roleBuilder(target)
            cachedStatsSummary = statsBuilder(target)
        }
        return (cachedRoleSubtitle, cachedStatsSummary)
    }
}

/// 歌手圆形肖像叶节点，将悬停缩放阴影隔离在头像内部。
private struct ArtistHeroPortraitLeaf: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let avatarURL: URL?
    let hdPreviewURL: URL?
    let displayName: String
    let diameter: CGFloat
    let heroAppeared: Bool

    @State private var isHovered = false

    var body: some View {
        DesktopArtworkView(
            url: avatarURL,
            side: diameter,
            cornerRadius: diameter * 0.5
        )
        .frame(width: diameter, height: diameter)
        .clipShape(.circle)
        .overlay {
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            .white.opacity(colorScheme == .dark ? 0.28 : 0.65),
                            Color.primary.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        }
        .shadow(
            color: MusicTint.accent.opacity(isHovered ? 0.14 : 0.06),
            radius: isHovered ? 26 : 18,
            y: 8
        )
        .shadow(
            color: .black.opacity(isHovered ? 0.24 : 0.16),
            radius: isHovered ? 22 : 16,
            y: isHovered ? 11 : 8
        )
        .scaleEffect(
            (heroAppeared ? 1.0 : 0.93) * (isHovered && !reduceMotion ? 1.018 : 1.0)
        )
        .opacity(heroAppeared ? 1.0 : 0.0)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
        .onTapGesture(count: 2) {
            if let url = hdPreviewURL {
                DesktopCommentImagePreviewController.shared.presentCover(url: url, title: displayName)
            }
        }
        .contextMenu {
            if let url = hdPreviewURL {
                Button(tr("查看高清头像"), systemImage: "magnifyingglass") {
                    DesktopCommentImagePreviewController.shared.presentCover(url: url, title: displayName)
                }
                Button(tr("复制头像图片"), systemImage: "doc.on.doc") {
                    Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: url) }
                }
                Button(tr("保存头像图片…"), systemImage: "arrow.down.to.line") {
                    Task {
                        await DesktopCommentImagePreviewController.saveRemoteImage(
                            from: url,
                            suggestedName: displayName
                        )
                    }
                }
            }
        }
    }
}

/// 圆形玻璃更多菜单按钮容器，将悬停重绘隔离在按钮自身。
private struct CircularGlassMoreMenuButton<MenuItems: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var diameter: CGFloat = 38
    var isHighlighted: Bool = false
    @ViewBuilder var menuItems: () -> MenuItems

    @State private var isHovered = false

    var body: some View {
        Menu {
            menuItems()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: diameter, height: diameter)
                .contentShape(.circle)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: diameter, height: diameter)
        .foregroundStyle(.primary)
        .modifier(
            CatalogCodaCircleGlassModifier(
                diameter: diameter,
                isHighlighted: isHighlighted,
                isHovered: isHovered
            )
        )
        .scaleEffect(isHovered && !reduceMotion ? 1.04 : 1.0)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
        .help(tr("更多操作"))
        .accessibilityLabel(Text(tr("更多操作")))
    }
}

struct DesktopArtistDetail: View {
    private enum TrackSortMode: Int, CaseIterable, Identifiable {
        case hot = 0
        case newest = 1

        var id: Int { rawValue }
        var label: String { tr(self == .hot ? "最热" : "最新") }
    }

    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var sortPillNamespace

    let artist: QipaoArtist

    @State private var tracks: [QipaoTrack] = []
    @State private var hotMVs: [QipaoTrack] = []
    @State private var albums: [QipaoAlbum] = []
    @State private var relatedArtists: [QipaoArtist] = []
    @State private var fullArtist: QipaoArtist?
    @State private var sortMode: TrackSortMode = .hot
    @State private var isLoading = true
    @State private var isSortingTracks = false
    @State private var tracksCursor = "0"
    @State private var tracksHasMore = false
    @State private var isLoadingMoreTracks = false
    @State private var albumsCursor = "0"
    @State private var albumsHasMore = false
    @State private var isLoadingMoreAlbums = false
    @State private var filterQuery = ""
    @State private var isBioExpanded = false
    @State private var showsBioSheet = false
    @State private var isTopSongsExpanded = false
    @State private var isAlbumsExpanded = false
    @State private var isSinglesExpanded = false
    @State private var isMVsExpanded = false
    @State private var isRelatedExpanded = false
    @State private var heroAppeared = false
    @State private var contentWidth: CGFloat = 780
    @State private var detailMemo = ArtistDetailMemo()

    private static let portraitDiameter: CGFloat = 192
    private static let compactTopSongsLimit = 14

    private var info: QipaoArtist {
        fullArtist ?? artist
    }

    private var gridColumns: [GridItem] {
        if contentWidth >= 620 {
            return [
                GridItem(.flexible(minimum: 250), spacing: 28, alignment: .top),
                GridItem(.flexible(minimum: 250), spacing: 28, alignment: .top)
            ]
        }
        return [GridItem(.flexible(minimum: 240), spacing: 0, alignment: .top)]
    }

    private func artistRoleSubtitle(for target: QipaoArtist) -> String {
        let lang = AppLocalization.shared.language
        var parts: [String] = []
        if let nat = target.artistProfile?.nationality?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nat.isEmpty,
           nat.caseInsensitiveCompare("unknown") != .orderedSame,
           nat.caseInsensitiveCompare("n/a") != .orderedSame,
           nat != "未知",
           nat != "-" {
            parts.append(lang == .zhHant ? QipaoL10n.toTraditionalChinese(nat) : tr(nat))
        }
        if let occ = target.artistProfile?.occupations?.filter({
            let t = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && t.caseInsensitiveCompare("unknown") != .orderedSame && t != "未知"
        }), !occ.isEmpty {
            parts.append(occ.map { tr($0) }.joined(separator: " / "))
        }
        return parts.isEmpty ? tr("歌手") : parts.joined(separator: " · ")
    }

    private func artistStatsSummary(for target: QipaoArtist) -> String {
        let resolvedSongCount = max(target.countTracks ?? 0, tracks.count)
        let resolvedAlbumCount = max(target.countAlbums ?? 0, albums.count)
        var segments: [String] = []
        if resolvedSongCount > 0 {
            segments.append(tr("\(resolvedSongCount) 首歌曲"))
        }
        if resolvedAlbumCount > 0 {
            segments.append(tr("\(resolvedAlbumCount) 张专辑"))
        }
        if let followers = target.followerCount, followers > 0 {
            segments.append("\(Self.compactArtistCount(followers)) \(tr("关注"))")
        }
        return segments.joined(separator: " · ")
    }

    var body: some View {
        let lang = AppLocalization.shared.language
        let activeArtist = info
        let followed = catalog.isArtistCollected(activeArtist.id)
        let footprint = detailMemo.resolveFootprint(for: activeArtist, catalog: catalog)
        let meta = detailMemo.resolveMetadata(
            for: activeArtist,
            trackCount: tracks.count,
            albumCount: albums.count,
            language: lang,
            roleBuilder: { artistRoleSubtitle(for: $0) },
            statsBuilder: { artistStatsSummary(for: $0) }
        )
        let resolvedTracks = detailMemo.resolveTracks(
            tracks: tracks,
            query: filterQuery,
            isExpanded: isTopSongsExpanded,
            compactLimit: Self.compactTopSongsLimit
        )
        let resolvedAlbums = detailMemo.resolveAlbums(
            albums: albums,
            language: lang,
            isSingleOrEP: Self.isSingleOrEP,
            subtitleBuilder: Self.albumSubtitle
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                heroHeader(
                    activeArtist: activeArtist,
                    followed: followed,
                    roleLine: meta.roleLine,
                    statsLine: meta.statsLine,
                    footprint: footprint
                )

                if isLoading && tracks.isEmpty {
                    ProgressView()
                        .controlSize(.regular)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if !tracks.isEmpty {
                    topSongsSection(
                        filteredCount: resolvedTracks.filtered.count,
                        shownTracks: resolvedTracks.displayed
                    )
                }

                if !resolvedAlbums.studio.isEmpty {
                    albumShelfSection(
                        title: "专辑",
                        items: resolvedAlbums.studio,
                        subtitles: resolvedAlbums.subtitles,
                        isExpanded: $isAlbumsExpanded,
                        showsLoadMore: albumsHasMore && resolvedAlbums.singles.isEmpty
                    )
                }

                if !resolvedAlbums.singles.isEmpty {
                    albumShelfSection(
                        title: "单曲与 EP",
                        items: resolvedAlbums.singles,
                        subtitles: resolvedAlbums.subtitles,
                        isExpanded: $isSinglesExpanded,
                        showsLoadMore: albumsHasMore
                    )
                }

                if !hotMVs.isEmpty {
                    mvShelfSection
                }

                if !relatedArtists.isEmpty {
                    relatedArtistsSection
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 14)
            .padding(.bottom, 42)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(contentWidth - newWidth) > 1 {
                    contentWidth = newWidth
                }
            }
        }
        .navigationTitle(Text(activeArtist.displayName.isEmpty ? activeArtist.name : activeArtist.displayName))
        .onAppear {
            if reduceMotion {
                heroAppeared = true
            } else {
                withAnimation(CatalogCodaMotion.heroAppear) {
                    heroAppeared = true
                }
            }
        }
        .sheet(isPresented: $showsBioSheet) {
            DesktopArtistBioSheet(
                artist: activeArtist,
                roleLine: meta.roleLine,
                statsLine: meta.statsLine,
                footprint: footprint
            )
        }
        .task(id: artist.id) {
            isLoading = true
            sortMode = .hot
            isTopSongsExpanded = false
            isAlbumsExpanded = false
            isSinglesExpanded = false
            isMVsExpanded = false
            isRelatedExpanded = false
            filterQuery = ""
            defer { isLoading = false }

            async let detailTask = try? catalog.catalogService.getArtistDetail(artistID: artist.id)
            async let tracksTask = try? catalog.catalogService.listArtistTracks(artistID: artist.id, count: 50, sortType: 0)
            async let albumsTask = try? catalog.catalogService.listArtistAlbums(artistID: artist.id, count: 30)
            let (det, trk, alb) = await (detailTask, tracksTask, albumsTask)

            let resolved = det?.artist ?? artist
            fullArtist = resolved
            let songList = trk?.tracks ?? det?.hotTracks ?? []
            let mvList = (det?.hotMVs ?? []).compactMap { $0.asPlayableTrack() }
            hotMVs = mvList
            let mergedTracks = Self.mergeUnique(songList + mvList)
            tracks = mergedTracks
            tracksCursor = trk?.cursor ?? ""
            tracksHasMore = (trk?.hasMore ?? false) && !tracksCursor.isEmpty

            let loadedAlbums = alb?.albums ?? det?.albums ?? []
            albums = loadedAlbums
            albumsCursor = alb?.cursor ?? ""
            albumsHasMore = (alb?.hasMore ?? false) && !albumsCursor.isEmpty
            library.upsertQipaoTracks(mergedTracks)

            await loadRelatedArtists(for: resolved, tracks: mergedTracks, albums: loadedAlbums)
        }
        .onChange(of: sortMode) { _, newSort in
            Task { await reloadTracks(sort: newSort) }
        }
    }

    // MARK: - Horizontal Coda Hero Header (`192×192pt` Circle Portrait + Right Info + Coda 3-Button Row)

    private func heroHeader(
        activeArtist: QipaoArtist,
        followed: Bool,
        roleLine: String,
        statsLine: String,
        footprint: (likedCount: Int, bestWallRank: Int?, heardSongs: Int, listenMinutes: Int?)
    ) -> some View {
        HStack(alignment: .top, spacing: 32) {
            // Left: 192×192pt Circular Portrait
            ArtistHeroPortraitLeaf(
                avatarURL: activeArtist.avatarURL,
                hdPreviewURL: Self.upgradedHDURL(from: activeArtist.avatarURL),
                displayName: activeArtist.displayName,
                diameter: Self.portraitDiameter,
                heroAppeared: heroAppeared
            )

            // Right: Bold Name (28pt), Role, Stats, Collapsible Bio, and Bottom-Aligned Coda Action Row
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(activeArtist.displayName.isEmpty ? artist.name : activeArtist.displayName)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    Text(roleLine)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if !statsLine.isEmpty {
                        HStack(spacing: 8) {
                            Text(statsLine)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .contentTransition(.numericText())

                            if footprint.likedCount > 0 {
                                Text(tr("红心 \(footprint.likedCount) 首"))
                                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                                    .foregroundStyle(MusicTint.accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(MusicTint.accent.opacity(0.10), in: .capsule)
                            }
                        }
                    }

                    if let rawBio = activeArtist.resolvedIntro, !rawBio.isEmpty {
                        let localizedBio = AppLocalization.shared.language == .zhHant
                            ? QipaoL10n.toTraditionalChinese(rawBio)
                            : rawBio
                        Button {
                            withAnimation(reduceMotion ? nil : CatalogCodaMotion.shelfToggle) {
                                isBioExpanded.toggle()
                            }
                        } label: {
                            Text(localizedBio)
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary.opacity(0.90))
                                .lineSpacing(2.5)
                                .lineLimit(isBioExpanded ? 5 : 2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: 540, alignment: .leading)
                        }
                        .buttonStyle(CatalogCodaTactileButtonStyle())
                        .padding(.top, 2)
                        .help(tr(isBioExpanded ? "点击收起简介" : "点击展开简介"))
                    }
                }
                .padding(.top, 6)

                Spacer(minLength: 16)

                // Coda Signature 3-Button Liquid Glass Action Row
                CatalogCodaGlassGroup(spacing: 12) {
                    HStack(spacing: 12) {
                        // 1. Circular Liquid Glass Follow Button (38×38pt)
                        Button {
                            Task { await catalog.toggleArtistCollected(activeArtist) }
                        } label: {
                            Image(systemName: followed ? "checkmark" : "plus")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(followed ? MusicTint.accent : .primary)
                                .contentTransition(.symbolEffect(.replace))
                                .symbolEffect(.bounce, value: followed)
                        }
                        .buttonStyle(CatalogCodaCircleGlassButtonStyle(diameter: 38, isHighlighted: followed))
                        .help(tr(followed ? "已关注（点击取消关注）" : "关注歌手"))
                        .accessibilityLabel(Text(tr(followed ? "已关注" : "关注")))

                        // 2. Wide Capsule Primary Play Button (`▶ 播放`, ~142×40pt)
                        Button {
                            guard let first = tracks.first else { return }
                            model.player.play(first, in: tracks)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12.5, weight: .bold))
                                Text(tr("播放"))
                                    .font(.system(size: 14.5, weight: .semibold))
                            }
                        }
                        .buttonStyle(CatalogCodaPrimaryPlayButtonStyle(minWidth: 142, height: 40))
                        .disabled(tracks.isEmpty)
                        .help(tr("播放热门单曲"))

                        // 3. Circular Liquid Glass More (`...`, 38×38pt) Menu Button
                        CircularGlassMoreMenuButton(diameter: 38) {
                            Button(tr("随机播放"), systemImage: "shuffle") {
                                guard let randomTrack = tracks.randomElement() ?? tracks.first else { return }
                                model.player.setShuffled(true)
                                model.player.play(randomTrack, in: tracks)
                            }
                            .disabled(tracks.isEmpty)

                            Button(tr("开启歌手电台"), systemImage: "dot.radiowaves.left.and.right") {
                                let player = model.player
                                Task {
                                    await catalog.startArtistRadio(
                                        artist: activeArtist,
                                        seedTracks: tracks,
                                        player: player,
                                        library: library
                                    )
                                }
                            }

                            Button(tr("将热门单曲加入播放队列"), systemImage: "text.badge.plus") {
                                let topBatch = Array(tracks.prefix(15))
                                guard !topBatch.isEmpty else { return }
                                for item in topBatch.reversed() {
                                    model.player.playNext(item)
                                }
                                catalog.showToast("已将 \(topBatch.count) 首热门单曲加入下一首播放")
                            }
                            .disabled(tracks.isEmpty)

                            Divider()

                            Button(tr("查看歌手简介与档案…"), systemImage: "person.text.rectangle") {
                                showsBioSheet = true
                            }

                            Button(tr("复制分享链接"), systemImage: "square.and.arrow.up") {
                                let target = activeArtist
                                Task {
                                    await catalog.copyShareLink(
                                        itemType: "artist",
                                        itemID: target.id,
                                        title: target.displayName.isEmpty ? target.name : target.displayName
                                    )
                                }
                            }

                            if !activeArtist.id.isEmpty {
                                Divider()
                                let currentlyBlocked = catalog.isEntityBlocked(activeArtist.id)
                                Button(
                                    tr(currentlyBlocked ? "移出黑名单" : "拉黑该歌手"),
                                    systemImage: currentlyBlocked ? "hand.raised.slash" : "hand.raised",
                                    role: currentlyBlocked ? nil : .destructive
                                ) {
                                    let aid = activeArtist.id
                                    let aname = activeArtist.displayName.isEmpty ? activeArtist.name : activeArtist.displayName
                                    Task {
                                        await catalog.setAccountBlocked(
                                            id: aid,
                                            itemType: "artist",
                                            name: aname,
                                            blocked: !currentlyBlocked
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(minHeight: Self.portraitDiameter, alignment: .topLeading)

            Spacer(minLength: 0)
        }
    }

    // MARK: - `热门单曲 >` 2-Column Compact Track Grid

    private func topSongsSection(filteredCount: Int, shownTracks: [QipaoTrack]) -> some View {
        let trimmedQuery = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 16) {
            CatalogCodaChevronHeader(
                title: "热门单曲",
                isExpanded: isTopSongsExpanded,
                action: {
                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.shelfToggle) {
                        isTopSongsExpanded.toggle()
                        if !isTopSongsExpanded {
                            filterQuery = ""
                        }
                    }
                }
            ) {
                if isTopSongsExpanded {
                    HStack(spacing: 10) {
                        if isSortingTracks {
                            ProgressView().controlSize(.mini)
                        }

                        // Liquid Glass Sort Mode Pills (`最热` / `最新`)
                        HStack(spacing: 4) {
                            ForEach(TrackSortMode.allCases) { mode in
                                let selected = sortMode == mode
                                Button {
                                    guard sortMode != mode else { return }
                                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                                        sortMode = mode
                                    }
                                } label: {
                                    Text(mode.label)
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .foregroundStyle(selected ? MusicTint.onAccent : .secondary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 4.5)
                                        .background {
                                            if selected {
                                                Capsule()
                                                    .fill(MusicTint.accent)
                                                    .matchedGeometryEffect(id: "artistSortPill", in: sortPillNamespace)
                                            }
                                        }
                                        .contentShape(.capsule)
                                }
                                .buttonStyle(CatalogCodaTactileButtonStyle())
                            }
                        }
                        .padding(3)
                        .catalogLiquidGlassCapsule(interactive: false)
                    }
                }
            }

            if isTopSongsExpanded && tracks.count >= 6 {
                CatalogCodaSearchPillBar(
                    query: $filterQuery,
                    placeholder: "搜索歌手单曲或所属专辑",
                    matchCount: filteredCount,
                    totalCount: tracks.count
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }

            if shownTracks.isEmpty && !trimmedQuery.isEmpty {
                ContentUnavailableView.search(text: filterQuery)
                    .padding(.vertical, 28)
            } else {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
                    ForEach(shownTracks) { track in
                        CatalogCodaCompactTrackCell(
                            track: track,
                            tracks: shownTracks
                        )
                    }
                }

                if isTopSongsExpanded
                    && tracksHasMore
                    && trimmedQuery.isEmpty {
                    HStack {
                        Spacer()
                        Button {
                            Task { await loadMoreArtistTracks() }
                        } label: {
                            Label(
                                tr(isLoadingMoreTracks ? "正在加载单曲…" : "加载更多单曲"),
                                systemImage: "arrow.down.circle"
                            )
                        }
                        .catalogGlassActionButton()
                        .disabled(isLoadingMoreTracks)
                        Spacer()
                    }
                    .padding(.top, 14)
                }
            }
        }
    }

    // MARK: - `专辑 >` & `单曲与 EP >` Apple Music Carousels / Expandable Grids

    private func albumShelfSection(
        title: String,
        items: [QipaoAlbum],
        subtitles: [String: String],
        isExpanded: Binding<Bool>,
        showsLoadMore: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            CatalogCodaChevronHeader(
                title: title,
                isExpanded: isExpanded.wrappedValue,
                action: items.count > 4 ? {
                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.shelfToggle) {
                        isExpanded.wrappedValue.toggle()
                    }
                } : nil
            ) {
                Text(tr("\(items.count) 张"))
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            if isExpanded.wrappedValue {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 150, maximum: 200), spacing: 22)],
                    alignment: .leading,
                    spacing: 20
                ) {
                    ForEach(items) { alb in
                        albumCard(alb, subtitle: subtitles[alb.id])
                    }
                }

                if showsLoadMore {
                    HStack {
                        Spacer()
                        Button {
                            Task { await loadMoreArtistAlbums() }
                        } label: {
                            Label(
                                tr(isLoadingMoreAlbums ? "正在加载专辑…" : "加载更多专辑"),
                                systemImage: "arrow.down.circle"
                            )
                        }
                        .catalogGlassActionButton()
                        .disabled(isLoadingMoreAlbums)
                        Spacer()
                    }
                    .padding(.top, 8)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 20) {
                        ForEach(items.prefix(12)) { alb in
                            albumCard(alb, subtitle: subtitles[alb.id])
                                .frame(width: 164)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func albumCard(_ alb: QipaoAlbum, subtitle: String?) -> some View {
        DesktopMediaCard(
            title: alb.name,
            subtitle: subtitle ?? Self.albumSubtitle(for: alb),
            artwork: .url(alb.coverURL),
            cornerRadius: 12,
            action: {
                model.ui.navigate(to: .album(alb))
            },
            playAction: {
                let player = model.player
                Task {
                    if let resp = try? await catalog.catalogService.getAlbumDetail(albumID: alb.id) {
                        let playable = resp.allPlayableTracks
                        if let first = playable.first {
                            library.upsertQipaoTracks(playable)
                            player.play(first, in: playable)
                        }
                    }
                }
            }
        )
    }

    // MARK: - `热门视频 >` Shelf

    private var mvShelfSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            CatalogCodaChevronHeader(
                title: "热门视频",
                isExpanded: isMVsExpanded,
                action: hotMVs.count > 3 ? {
                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.shelfToggle) {
                        isMVsExpanded.toggle()
                    }
                } : nil
            ) {
                Text("\(hotMVs.count) MV")
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            if isMVsExpanded {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 20)],
                    alignment: .leading,
                    spacing: 18
                ) {
                    ForEach(hotMVs) { mv in
                        DesktopVideoCard(track: mv) {
                            playMV(mv)
                        }
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(hotMVs.prefix(10)) { mv in
                            DesktopVideoCard(track: mv) {
                                playMV(mv)
                            }
                            .frame(width: 256)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func playMV(_ mv: QipaoTrack) {
        let player = model.player
        player.prefersVideoDisplay = true
        player.play(mv, in: hotMVs)
        withAnimation(reduceMotion ? nil : DesktopPlayerMotion.nowPlayingPresentation) {
            model.ui.isNowPlayingPresented = true
        }
    }

    // MARK: - `相似歌手 >` Shelf

    private var relatedArtistsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            CatalogCodaChevronHeader(
                title: "相似歌手",
                isExpanded: isRelatedExpanded,
                action: relatedArtists.count > 5 ? {
                    withAnimation(reduceMotion ? nil : CatalogCodaMotion.shelfToggle) {
                        isRelatedExpanded.toggle()
                    }
                } : nil
            )

            if isRelatedExpanded {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 124, maximum: 156), spacing: 22)],
                    alignment: .leading,
                    spacing: 20
                ) {
                    ForEach(relatedArtists) { peer in
                        relatedArtistCard(peer)
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 22) {
                        ForEach(relatedArtists.prefix(10)) { peer in
                            relatedArtistCard(peer)
                                .frame(width: 132)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func relatedArtistCard(_ peer: QipaoArtist) -> some View {
        DesktopMediaCard(
            title: peer.displayName.isEmpty ? peer.name : peer.displayName,
            subtitle: peer.countTracks.flatMap { $0 > 0 ? tr("\($0) 首歌曲") : nil } ?? tr("歌手"),
            artwork: .url(peer.avatarURL),
            isCircular: true
        ) {
            catalog.navigateToArtistOrCreator(peer, ui: model.ui)
        }
    }

    // MARK: - Data Loading & Helpers

    private func loadRelatedArtists(
        for target: QipaoArtist,
        tracks loadedTracks: [QipaoTrack],
        albums loadedAlbums: [QipaoAlbum]
    ) async {
        var collected: [QipaoArtist] = []
        var seen = Set<String>()
        if !target.id.isEmpty { seen.insert(target.id) }
        let targetName = target.displayName.isEmpty ? target.name : target.displayName

        func appendCandidate(_ candidate: QipaoArtist) {
            let cid = candidate.id.trimmingCharacters(in: .whitespacesAndNewlines)
            let cname = (candidate.displayName.isEmpty ? candidate.name : candidate.displayName)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cid.isEmpty, !cname.isEmpty, cname != targetName else { return }
            guard seen.insert(cid).inserted else { return }
            collected.append(candidate)
        }

        for track in loadedTracks {
            for coArtist in track.artists ?? [] {
                appendCandidate(coArtist)
            }
        }
        for alb in loadedAlbums {
            for coArtist in alb.artists ?? [] {
                appendCandidate(coArtist)
            }
        }
        for item in catalog.mixedCollections {
            if let favArtist = item.artist {
                appendCandidate(favArtist)
            }
        }

        if collected.count < 8, !targetName.isEmpty {
            if let searchResp = try? await catalog.searchService.search(query: targetName, type: .artist) {
                for searched in searchResp.artists {
                    appendCandidate(searched)
                }
            }
        }

        relatedArtists = Array(collected.prefix(12))
    }

    private func reloadTracks(sort: TrackSortMode) async {
        isSortingTracks = true
        defer { isSortingTracks = false }
        if let trk = try? await catalog.catalogService.listArtistTracks(
            artistID: artist.id,
            count: 50,
            sortType: sort.rawValue
        ) {
            let list = trk.tracks ?? []
            let combined = sort == .hot ? (list + hotMVs) : list
            let merged = Self.mergeUnique(combined)
            if !merged.isEmpty {
                tracks = merged
                library.upsertQipaoTracks(merged)
            }
            tracksCursor = trk.cursor ?? ""
            tracksHasMore = (trk.hasMore ?? false) && !tracksCursor.isEmpty
        }
    }

    private func loadMoreArtistTracks() async {
        guard tracksHasMore, !tracksCursor.isEmpty, !isLoadingMoreTracks else { return }
        isLoadingMoreTracks = true
        defer { isLoadingMoreTracks = false }
        guard let trk = try? await catalog.catalogService.listArtistTracks(
            artistID: artist.id,
            cursor: tracksCursor,
            count: 50,
            sortType: sortMode.rawValue
        ) else { return }
        let more = trk.tracks ?? []
        if !more.isEmpty {
            tracks = Self.mergeUnique(tracks + more)
            library.upsertQipaoTracks(more)
        }
        tracksCursor = trk.cursor ?? ""
        tracksHasMore = (trk.hasMore ?? false) && !tracksCursor.isEmpty
    }

    private func loadMoreArtistAlbums() async {
        guard albumsHasMore, !albumsCursor.isEmpty, !isLoadingMoreAlbums else { return }
        isLoadingMoreAlbums = true
        defer { isLoadingMoreAlbums = false }
        guard let alb = try? await catalog.catalogService.listArtistAlbums(
            artistID: artist.id,
            cursor: albumsCursor,
            count: 30
        ) else { return }
        let existing = Set(albums.map(\.id))
        albums.append(contentsOf: (alb.albums ?? []).filter { !existing.contains($0.id) })
        albumsCursor = alb.cursor ?? ""
        albumsHasMore = (alb.hasMore ?? false) && !albumsCursor.isEmpty
    }

    private static func isSingleOrEP(_ album: QipaoAlbum) -> Bool {
        if let count = album.countTracks, count > 0, count <= 3 {
            return true
        }
        let lower = album.name.lowercased()
        return lower.contains(" single") || lower.hasSuffix("ep") || lower.contains("单曲")
    }

    private static func albumSubtitle(for album: QipaoAlbum) -> String {
        var parts: [String] = []
        if let rawTs = album.releaseDate, rawTs > 0 {
            let secs = rawTs > 10_000_000_000 ? Double(rawTs) / 1000.0 : Double(rawTs)
            let year = ArtistDetailMemo.gregorianCalendar.component(.year, from: Date(timeIntervalSince1970: secs))
            if year >= 1950 && year <= 2100 {
                parts.append("\(year)")
            }
        }
        if let count = album.countTracks, count > 0 {
            parts.append(tr("\(count) 首"))
        } else if !album.artistDisplayName.isEmpty {
            parts.append(album.artistDisplayName)
        }
        return parts.joined(separator: " · ")
    }

    private static func upgradedHDURL(from url: URL?) -> URL? {
        guard let url else { return nil }
        let upgraded = url.absoluteString
            .replacingOccurrences(of: "640x640", with: "1200x1200")
            .replacingOccurrences(of: "600x600", with: "1200x1200")
            .replacingOccurrences(of: "512x512", with: "1200x1200")
            .replacingOccurrences(of: "320x320", with: "1200x1200")
        return URL(string: upgraded) ?? url
    }

    fileprivate static func compactArtistCount(_ count: Int) -> String {
        switch QipaoL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
            if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000.0) }
            return "\(count)"
        case .zhHant:
            if count >= 10_000 { return String(format: "%.1f萬", Double(count) / 10_000.0) }
            return "\(count)"
        case .zhHans:
            if count >= 10_000 { return String(format: "%.1fw", Double(count) / 10_000.0) }
            return "\(count)"
        }
    }

    private static func mergeUnique(_ input: [QipaoTrack]) -> [QipaoTrack] {
        var merged: [QipaoTrack] = []
        var seen = Set<String>()
        for item in input where seen.insert(item.id).inserted {
            merged.append(item)
        }
        return merged
    }
}

/// Clean Apple Music / Coda Artist Biography & Personal Listening Footprint Sheet (`查看歌手简介与档案`).
private struct DesktopArtistBioSheet: View {
    @Environment(\.dismiss) private var dismiss
    let artist: QipaoArtist
    let roleLine: String
    let statsLine: String
    let footprint: (likedCount: Int, bestWallRank: Int?, heardSongs: Int, listenMinutes: Int?)

    var body: some View {
        let _ = AppLocalization.shared.language
        let rawBio = artist.resolvedIntro ?? tr("暂无详细歌手简介。")
        let localizedBio = AppLocalization.shared.language == .zhHant
            ? QipaoL10n.toTraditionalChinese(rawBio)
            : rawBio

        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                DesktopArtworkView(url: artist.avatarURL, side: 64, cornerRadius: 32)
                    .frame(width: 64, height: 64)
                    .clipShape(.circle)

                VStack(alignment: .leading, spacing: 4) {
                    Text(artist.displayName.isEmpty ? artist.name : artist.displayName)
                        .font(.system(size: 20, weight: .bold))
                    Text(roleLine)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    if !statsLine.isEmpty {
                        Text(statsLine)
                            .font(.system(size: 12))
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(CatalogCodaCircleGlassButtonStyle(diameter: 30))
                .keyboardShortcut(.cancelAction)
            }

            if footprint.heardSongs > 0 || (artist.followerCount ?? 0) > 0 || (artist.consecutiveListenDays ?? 0) > 0 {
                HStack(spacing: 22) {
                    if let followers = artist.followerCount, followers > 0 {
                        milestoneCell(label: tr("关注乐迷"), value: DesktopArtistDetail.compactArtistCount(followers))
                    }
                    if let rank = footprint.bestWallRank {
                        milestoneCell(label: tr("我的常听榜"), value: "#\(rank)")
                    }
                    if footprint.likedCount > 0 {
                        milestoneCell(label: tr("红心收藏"), value: tr("\(footprint.likedCount) 首"))
                    }
                    if let mins = footprint.listenMinutes, mins > 0 {
                        milestoneCell(
                            label: tr("累计聆听"),
                            value: mins >= 60 ? tr("\(mins / 60) 小时 \(mins % 60) 分钟") : tr("\(mins) 分钟")
                        )
                    }
                    if let days = artist.consecutiveListenDays, days > 0 {
                        milestoneCell(label: tr("连续收听"), value: tr("\(days) 天"))
                    }
                    Spacer()
                }
                .padding(14)
                .catalogLiquidGlassRect(cornerRadius: 12)
            }

            ScrollView {
                Text(localizedBio)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.primary.opacity(0.90))
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 280)
        }
        .padding(24)
        .frame(width: 480)
    }

    private func milestoneCell(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
    }
}

/// 本机歌单详情页数据库读取缓存盒，避免重命名输入时重复同步查询曲目表。
@MainActor
private final class LocalPlaylistDetailMemo {
    private var cachedID: Int64?
    private var cachedPlaylists: [StoredPlaylist] = []
    private var cachedTrackCount = -1
    private var cachedDownloadedCount = -1
    private var cachedPlaylist: StoredPlaylist?
    private var cachedTracks: [StoreTrack] = []
    private var cachedCoverURL: URL?

    func resolve(id: Int64, library: Library) -> (playlist: StoredPlaylist?, tracks: [StoreTrack], coverURL: URL?) {
        let lists = library.playlists
        let tCount = library.trackCount
        let dCount = library.downloadedCount
        if cachedID != id
            || cachedTrackCount != tCount
            || cachedDownloadedCount != dCount
            || cachedPlaylists != lists {
            cachedID = id
            cachedPlaylists = lists
            cachedTrackCount = tCount
            cachedDownloadedCount = dCount
            let pl = lists.first { $0.id == id }
            let trks = library.tracks(in: id)
            cachedPlaylist = pl
            cachedTracks = trks
            if let customPath = pl?.coverPath, !customPath.isEmpty {
                cachedCoverURL = URL(fileURLWithPath: customPath)
            } else if let firstCover = trks.first?.coverUniqueId, !firstCover.isEmpty {
                cachedCoverURL = URL(string: firstCover)
            } else {
                cachedCoverURL = nil
            }
        }
        return (cachedPlaylist, cachedTracks, cachedCoverURL)
    }
}

struct DesktopPlaylistDetail: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var session: QipaoSession
    let id: Int64

    @State private var showsRenameSheet = false
    @State private var confirmsDelete = false
    @State private var renameDraft = ""
    @State private var detailMemo = LocalPlaylistDetailMemo()

    var body: some View {
        let _ = AppLocalization.shared.language
        let resolved = detailMemo.resolve(id: id, library: library)
        let playlist = resolved.playlist
        let tracks = resolved.tracks
        DesktopCollectionHeroPage(
            eyebrow: tr("本机歌单"),
            title: playlist?.name ?? tr("歌单"),
            authorLine: session.profile?.displayName ?? tr("气泡音"),
            creatorAvatarURL: session.profile?.bestAvatarURL,
            creatorVIPTier: session.vipTier,
            descriptionLine: nil,
            artworkURL: resolved.coverURL,
            searchPlaceholder: "搜索歌单内歌曲",
            releaseTimestamp: playlist?.createdAt,
            tracks: tracks,
            isLoading: false,
            onEditOwned: playlist != nil ? {
                renameDraft = playlist?.name ?? ""
                showsRenameSheet = true
            } : nil,
            onDeleteOwned: playlist != nil ? {
                confirmsDelete = true
            } : nil,
            onRemove: { removed in
                library.remove(removed, from: id)
            }
        )
        .sheet(isPresented: $showsRenameSheet) {
            DesktopNameSheet(title: "重命名歌单", placeholder: "输入新的歌单名称", name: $renameDraft) {
                let updated = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                showsRenameSheet = false
                guard !updated.isEmpty else { return }
                library.renamePlaylist(id: id, name: updated)
            }
        }
        .confirmationDialog(
            tr("确定要删除本机歌单「\(playlist?.name ?? tr("歌单"))」吗？"),
            isPresented: $confirmsDelete,
            titleVisibility: .visible
        ) {
            Button(tr("删除歌单"), role: .destructive) {
                library.deletePlaylist(id: id)
                dismiss()
            }
            Button(tr("取消"), role: .cancel) {}
        }
    }
}

// MARK: - Shared Coda × Apple Music Playlist & Album Detail Hero Page

/// 歌单与专辑曲目排序维度。
private enum CollectionTrackSortOrder: Hashable {
    case titleAscending
    case performerAscending
    case durationDescending
    case reversed
}

/// 歌单与专辑详情曲目过滤、总时长汇总及排序缓存盒。
@MainActor
private final class CollectionHeroTracksMemo {
    private var cachedSignature: PlayableListSignature?
    private var cachedQuery: String = ""
    private var cachedFiltered: [any Playable] = []
    private var cachedIndexed: [IndexedPlayableItem] = []

    private var cachedDurationSignature: PlayableListSignature?
    private var cachedTotalDurationSeconds: Int = 0

    private var cachedSortSignature: PlayableListSignature?
    private var sortedCache: [CollectionTrackSortOrder: [any Playable]] = [:]

    func resolve(
        tracks: [any Playable],
        signature: PlayableListSignature,
        query: String
    ) -> (
        trimmedQuery: String,
        filtered: [any Playable],
        indexed: [IndexedPlayableItem],
        totalDurationSeconds: Int
    ) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if cachedSignature != signature || cachedQuery != trimmed {
            cachedSignature = signature
            cachedQuery = trimmed
            if trimmed.isEmpty {
                cachedFiltered = tracks
            } else {
                cachedFiltered = tracks.filter {
                    $0.displayTitle.localizedCaseInsensitiveContains(trimmed)
                        || $0.displayPerformer.localizedCaseInsensitiveContains(trimmed)
                        || ($0.albumSubtitle?.localizedCaseInsensitiveContains(trimmed) == true)
                }
            }
            cachedIndexed = cachedFiltered.enumerated().map { IndexedPlayableItem(offset: $0.offset, track: $0.element) }
        }
        if cachedDurationSignature != signature {
            cachedDurationSignature = signature
            var sum = 0
            for item in tracks {
                sum += max(item.duration ?? 0, 0)
            }
            cachedTotalDurationSeconds = sum
        }
        return (trimmed, cachedFiltered, cachedIndexed, cachedTotalDurationSeconds)
    }

    func sorted(
        _ tracks: [any Playable],
        signature: PlayableListSignature,
        by order: CollectionTrackSortOrder
    ) -> [any Playable] {
        if cachedSortSignature != signature {
            cachedSortSignature = signature
            sortedCache.removeAll(keepingCapacity: true)
        }
        if let hit = sortedCache[order] {
            return hit
        }
        let result: [any Playable]
        switch order {
        case .titleAscending:
            result = tracks.sorted {
                $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending
            }
        case .performerAscending:
            result = tracks.sorted {
                $0.displayPerformer.localizedStandardCompare($1.displayPerformer) == .orderedAscending
            }
        case .durationDescending:
            result = tracks.sorted { ($0.duration ?? 0) > ($1.duration ?? 0) }
        case .reversed:
            result = Array(tracks.reversed())
        }
        sortedCache[order] = result
        return result
    }
}

private struct DesktopCollectionHeroPage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let eyebrow: String
    let title: String
    let authorLine: String
    var creatorAvatarURL: URL?
    var creatorVIPTier: QipaoVIPTier
    var onTapAuthor: (() -> Void)?
    let descriptionLine: String?
    let artworkURL: URL?
    var searchPlaceholder: String
    var releaseTimestamp: Int64?
    let tracks: [any Playable]
    let isLoading: Bool
    var isCollected: Bool?
    var collectCount: Int?
    var onToggleCollect: (() -> Void)?
    var onStartRadio: (() -> Void)?
    var commentCount: Int?
    var onOpenComments: (() -> Void)?
    var shareCount: Int?
    var onShare: (() -> Void)?
    var isPrivateOwned: Bool?
    var onTogglePrivacyOwned: (() -> Void)?
    var onEditOwned: (() -> Void)?
    var onDeleteOwned: (() -> Void)?
    var onRemove: ((any Playable) -> Void)?
    var onReorderOwned: (([any Playable]) -> Void)?

    private let tracksSignature: PlayableListSignature

    @State private var filterQuery = ""
    @State private var isPicking = false
    @State private var selectedIDs = Set<String>()
    @State private var draggingTrackID: String?
    @State private var tracksMemo = CollectionHeroTracksMemo()

    init(
        eyebrow: String,
        title: String,
        authorLine: String,
        creatorAvatarURL: URL? = nil,
        creatorVIPTier: QipaoVIPTier = .none,
        onTapAuthor: (() -> Void)? = nil,
        descriptionLine: String?,
        artworkURL: URL?,
        searchPlaceholder: String = "搜索歌单内歌曲",
        releaseTimestamp: Int64? = nil,
        tracks: [any Playable],
        isLoading: Bool,
        isCollected: Bool? = nil,
        collectCount: Int? = nil,
        onToggleCollect: (() -> Void)? = nil,
        onStartRadio: (() -> Void)? = nil,
        commentCount: Int? = nil,
        onOpenComments: (() -> Void)? = nil,
        shareCount: Int? = nil,
        onShare: (() -> Void)? = nil,
        isPrivateOwned: Bool? = nil,
        onTogglePrivacyOwned: (() -> Void)? = nil,
        onEditOwned: (() -> Void)? = nil,
        onDeleteOwned: (() -> Void)? = nil,
        onRemove: ((any Playable) -> Void)? = nil,
        onReorderOwned: (([any Playable]) -> Void)? = nil
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.authorLine = authorLine
        self.creatorAvatarURL = creatorAvatarURL
        self.creatorVIPTier = creatorVIPTier
        self.onTapAuthor = onTapAuthor
        self.descriptionLine = descriptionLine
        self.artworkURL = artworkURL
        self.searchPlaceholder = searchPlaceholder
        self.releaseTimestamp = releaseTimestamp
        self.tracks = tracks
        self.isLoading = isLoading
        self.isCollected = isCollected
        self.collectCount = collectCount
        self.onToggleCollect = onToggleCollect
        self.onStartRadio = onStartRadio
        self.commentCount = commentCount
        self.onOpenComments = onOpenComments
        self.shareCount = shareCount
        self.onShare = onShare
        self.isPrivateOwned = isPrivateOwned
        self.onTogglePrivacyOwned = onTogglePrivacyOwned
        self.onEditOwned = onEditOwned
        self.onDeleteOwned = onDeleteOwned
        self.onRemove = onRemove
        self.onReorderOwned = onReorderOwned
        self.tracksSignature = PlayableListSignature(tracks)
    }

    var body: some View {
        let resolved = tracksMemo.resolve(tracks: tracks, signature: tracksSignature, query: filterQuery)
        let filteredTracks = resolved.filtered
        let indexedTracks = resolved.indexed
        let sortAction: ((CollectionTrackSortOrder) -> Void)? = (onReorderOwned != nil && tracks.count >= 2) ? { order in
            onReorderOwned?(tracksMemo.sorted(tracks, signature: tracksSignature, by: order))
        } : nil

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // 1. Top In-Playlist Search Pill Bar (matching Coda Image 3 Left!)
                CatalogCodaSearchPillBar(
                    query: $filterQuery,
                    placeholder: searchPlaceholder,
                    matchCount: filteredTracks.count,
                    totalCount: tracks.count
                )

                // 2. Horizontal Coda Hero Header (`196×196pt` rounded-square cover + Coda 3-button row)
                DesktopCollectionHeaderView(
                    eyebrow: eyebrow,
                    title: title,
                    authorLine: authorLine,
                    creatorAvatarURL: creatorAvatarURL,
                    creatorVIPTier: creatorVIPTier,
                    onTapAuthor: onTapAuthor,
                    descriptionLine: descriptionLine,
                    artworkURL: artworkURL,
                    releaseTimestamp: releaseTimestamp,
                    allTrackCount: tracks.count,
                    totalDurationSeconds: resolved.totalDurationSeconds,
                    tracksToPlay: filteredTracks.isEmpty ? tracks : filteredTracks,
                    isCollected: isCollected,
                    collectCount: collectCount,
                    onToggleCollect: onToggleCollect,
                    onStartRadio: onStartRadio,
                    commentCount: commentCount,
                    onOpenComments: onOpenComments,
                    shareCount: shareCount,
                    onShare: onShare,
                    isPrivateOwned: isPrivateOwned,
                    onTogglePrivacyOwned: onTogglePrivacyOwned,
                    onEditOwned: onEditOwned,
                    onDeleteOwned: onDeleteOwned,
                    onSortByOrder: sortAction,
                    isPicking: isPicking,
                    onTogglePicking: tracks.isEmpty ? nil : {
                        withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                            isPicking.toggle()
                            if !isPicking { selectedIDs.removeAll() }
                        }
                    }
                )
                .padding(.top, 2)

                if let sortAction, resolved.trimmedQuery.isEmpty {
                    HStack(spacing: 10) {
                        Menu {
                            Button(tr("按歌名 A–Z 排序"), systemImage: "textformat.abc") {
                                sortAction(.titleAscending)
                            }
                            Button(tr("按歌手 A–Z 排序"), systemImage: "person.2") {
                                sortAction(.performerAscending)
                            }
                            Button(tr("按时长从长到短"), systemImage: "clock") {
                                sortAction(.durationDescending)
                            }
                            Button(tr("倒序排列"), systemImage: "arrow.up.arrow.down") {
                                sortAction(.reversed)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tr("云端排序"))
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .catalogLiquidGlassCapsule(interactive: true)

                        Text(tr("支持直接拖拽歌曲行调整云端顺序"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)

                        Spacer()
                    }
                }

                if isPicking && !tracks.isEmpty {
                    DesktopBatchPickbar(
                        allTracks: filteredTracks.isEmpty ? tracks : filteredTracks,
                        selectedIDs: $selectedIDs,
                        removeTitle: onRemove != nil ? "从歌单移除" : nil,
                        onBatchRemove: onRemove.map { removeFn in
                            { items in
                                for item in items { removeFn(item) }
                            }
                        },
                        onExit: {
                            withAnimation(reduceMotion ? nil : CatalogCodaMotion.filterMorph) {
                                isPicking = false
                                selectedIDs.removeAll()
                            }
                        }
                    )
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }

                // 3. Clean Coda / Apple Music Track List
                if isLoading && tracks.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 50)
                } else if tracks.isEmpty {
                    ContentUnavailableView(
                        tr("暂无歌曲"),
                        systemImage: "music.note.list"
                    )
                    .padding(.vertical, 36)
                } else if filteredTracks.isEmpty {
                    ContentUnavailableView.search(text: filterQuery)
                        .padding(.vertical, 32)
                } else {
                    let canDragReorder = (onReorderOwned != nil)
                        && !isPicking
                        && resolved.trimmedQuery.isEmpty
                        && tracks.count >= 2
                    LazyVStack(spacing: 0) {
                        ForEach(indexedTracks, id: \.id) { entry in
                            let offset = entry.offset
                            let track = entry.track
                            let baseRow = CatalogCodaCompactTrackCell(
                                track: track,
                                tracks: filteredTracks,
                                isPicking: isPicking,
                                isSelected: selectedIDs.contains(track.uniqueId),
                                showsBottomDivider: offset + 1 < filteredTracks.count,
                                onToggleSelect: {
                                    if selectedIDs.contains(track.uniqueId) {
                                        selectedIDs.remove(track.uniqueId)
                                    } else {
                                        selectedIDs.insert(track.uniqueId)
                                    }
                                },
                                onRemove: onRemove,
                                onMoveToTop: (canDragReorder && offset > 0) ? {
                                    var updated = tracks
                                    if let fromIdx = updated.firstIndex(where: { $0.uniqueId == track.uniqueId }) {
                                        let moved = updated.remove(at: fromIdx)
                                        updated.insert(moved, at: 0)
                                        onReorderOwned?(updated)
                                    }
                                } : nil
                            )

                            if canDragReorder {
                                baseRow
                                    .onDrag {
                                        draggingTrackID = track.uniqueId
                                        return NSItemProvider(object: track.uniqueId as NSString)
                                    }
                                    .onDrop(
                                        of: [UTType.plainText],
                                        delegate: DesktopPlaylistRowDropDelegate(
                                            targetTrackID: track.uniqueId,
                                            tracks: tracks,
                                            draggingTrackID: $draggingTrackID,
                                            onCommitReorder: { reordered in
                                                onReorderOwned?(reordered)
                                            }
                                        )
                                    )
                            } else {
                                baseRow
                            }
                        }
                    }
                    .animation(reduceMotion ? nil : CatalogCodaMotion.filterMorph, value: filteredTracks.count)
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 12)
            .padding(.bottom, 38)
        }
        .navigationTitle(Text(title))
    }
}

/// 歌单与专辑圆角封面叶节点，将悬停动效与阴影重绘限制在封面内。
private struct CollectionHeroCoverLeaf: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let artworkURL: URL?
    let hdPreviewURL: URL?
    let title: String
    let side: CGFloat
    let cornerRadius: CGFloat

    @State private var isHovered = false
    @State private var heroAppeared = false

    var body: some View {
        DesktopArtworkView(url: artworkURL, side: side, cornerRadius: cornerRadius)
            .frame(width: side, height: side)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                .white.opacity(colorScheme == .dark ? 0.28 : 0.62),
                                Color.primary.opacity(0.08)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
            }
            .scaleEffect((heroAppeared ? 1.0 : 0.94) * (isHovered && !reduceMotion ? 1.016 : 1.0))
            .opacity(heroAppeared ? 1.0 : 0.0)
            .shadow(
                color: .black.opacity(isHovered ? 0.24 : 0.16),
                radius: isHovered ? 24 : 18,
                y: isHovered ? 11 : 8
            )
            .onHover { isHovered = $0 }
            .animation(reduceMotion ? nil : CatalogCodaMotion.cardHover, value: isHovered)
            .onAppear {
                if reduceMotion {
                    heroAppeared = true
                } else {
                    withAnimation(CatalogCodaMotion.heroAppear) {
                        heroAppeared = true
                    }
                }
            }
            .onTapGesture(count: 2) {
                if let url = hdPreviewURL {
                    DesktopCommentImagePreviewController.shared.presentCover(url: url, title: title)
                }
            }
            .contextMenu {
                if let url = hdPreviewURL {
                    Button(tr("查看高清封面"), systemImage: "magnifyingglass") {
                        DesktopCommentImagePreviewController.shared.presentCover(url: url, title: title)
                    }
                    Button(tr("复制封面图片"), systemImage: "doc.on.doc") {
                        Task { await DesktopCommentImagePreviewController.copyRemoteImage(from: url) }
                    }
                    Button(tr("保存封面图片…"), systemImage: "arrow.down.to.line") {
                        Task { await DesktopCommentImagePreviewController.saveRemoteImage(from: url, suggestedName: title) }
                    }
                }
            }
    }
}

private struct DesktopCollectionHeaderView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var catalog: QipaoCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let eyebrow: String
    let title: String
    let authorLine: String
    var creatorAvatarURL: URL? = nil
    var creatorVIPTier: QipaoVIPTier = .none
    var onTapAuthor: (() -> Void)?
    let descriptionLine: String?
    let artworkURL: URL?
    var releaseTimestamp: Int64? = nil
    let allTrackCount: Int
    let totalDurationSeconds: Int
    let tracksToPlay: [any Playable]
    var isCollected: Bool?
    var collectCount: Int?
    var onToggleCollect: (() -> Void)?
    var onStartRadio: (() -> Void)?
    var commentCount: Int?
    var onOpenComments: (() -> Void)?
    var shareCount: Int?
    var onShare: (() -> Void)?
    var isPrivateOwned: Bool?
    var onTogglePrivacyOwned: (() -> Void)?
    var onEditOwned: (() -> Void)?
    var onDeleteOwned: (() -> Void)?
    var onSortByOrder: ((CollectionTrackSortOrder) -> Void)? = nil
    var isPicking = false
    var onTogglePicking: (() -> Void)?

    @State private var isDescExpanded = false

    private static let coverSide: CGFloat = 196
    private static let coverRadius: CGFloat = 16
    private static let gregorianCalendar = Calendar(identifier: .gregorian)

    private var metadataSummaryLine: String {
        var parts: [String] = [tr("\(allTrackCount) 首歌曲")]
        if totalDurationSeconds > 0 {
            let mins = max(1, (totalDurationSeconds + 30) / 60)
            if mins >= 180 {
                parts.append(tr("\(mins / 60) 小时 \(mins % 60) 分钟"))
            } else {
                parts.append(tr("\(mins) 分钟"))
            }
        }
        if let dateStr = Self.formattedReleaseDate(from: releaseTimestamp) {
            parts.append(dateStr)
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            // Left: 196×196pt Rounded-Square Cover Artwork (`cornerRadius: 16`, rich ambient shadow + hairline specular rim)
            CollectionHeroCoverLeaf(
                artworkURL: artworkURL,
                hdPreviewURL: Self.upgradedHDURL(from: artworkURL),
                title: title,
                side: Self.coverSide,
                cornerRadius: Self.coverRadius
            )

            // Right: Bold Title (`26pt`), Creator Row (`22pt` circle avatar + nickname), Metadata, Collapsible Desc, and Coda Action Row
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(title)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    if !authorLine.isEmpty {
                        creatorRow
                    }

                    HStack(spacing: 8) {
                        Text(metadataSummaryLine)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())

                        if isPrivateOwned == true {
                            Label(tr("仅自己可见"), systemImage: "lock.fill")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.primary.opacity(0.06), in: .capsule)
                        }
                    }

                    if let descriptionLine {
                        let cleanedDesc = descriptionLine.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleanedDesc.isEmpty {
                            Button {
                                withAnimation(reduceMotion ? nil : CatalogCodaMotion.shelfToggle) {
                                    isDescExpanded.toggle()
                                }
                            } label: {
                                Text(cleanedDesc)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary.opacity(0.90))
                                    .lineSpacing(2.5)
                                    .lineLimit(isDescExpanded ? 6 : 2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: 540, alignment: .leading)
                            }
                            .buttonStyle(CatalogCodaTactileButtonStyle())
                            .help(tr(isDescExpanded ? "点击收起简介" : "点击展开简介"))
                        }
                    }
                }
                .padding(.top, 4)

                Spacer(minLength: 14)

                // Coda Signature 3-Button Liquid Glass Action Row
                CatalogCodaGlassGroup(spacing: 12) {
                    HStack(spacing: 12) {
                        leadingCircleActionButton

                        // Wide Capsule Primary Play Button (`▶ 播放`, ~142pt × 40pt)
                        Button {
                            guard let first = tracksToPlay.first else { return }
                            model.player.play(first, in: tracksToPlay)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 12.5, weight: .bold))
                                Text(tr("播放"))
                                    .font(.system(size: 14.5, weight: .semibold))
                            }
                        }
                        .buttonStyle(CatalogCodaPrimaryPlayButtonStyle(minWidth: 142, height: 40))
                        .disabled(tracksToPlay.isEmpty)
                        .help(tr("播放全部"))

                        // Circular Liquid Glass More (`ellipsis` `...`, 38×38pt) Menu Button
                        CircularGlassMoreMenuButton(diameter: 38, isHighlighted: isPicking) {
                            moreMenuItems
                        }
                    }
                }
            }
            .frame(minHeight: Self.coverSide, alignment: .topLeading)

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var creatorRow: some View {
        let rowContent = HStack(spacing: 7) {
            if let creatorAvatarURL {
                DesktopArtworkView(url: creatorAvatarURL, side: 22, cornerRadius: 11)
                    .frame(width: 22, height: 22)
                    .clipShape(.circle)
                    .overlay {
                        Circle().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }
            } else {
                ZStack {
                    Circle().fill(Color.primary.opacity(0.08))
                    Image(systemName: eyebrow == tr("专辑") ? "music.mic" : "person.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .frame(width: 22, height: 22)
            }

            Text(authorLine)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)

            if creatorVIPTier != .none {
                QipaoCommentVIPBadge(tier: creatorVIPTier)
                    .scaleEffect(0.88)
            }
        }

        if let onTapAuthor {
            Button(action: onTapAuthor) {
                rowContent
                    .contentShape(.rect)
            }
            .buttonStyle(CatalogCodaTactileButtonStyle())
            .help(tr("查看创作者主页"))
        } else {
            rowContent
        }
    }

    @ViewBuilder
    private var leadingCircleActionButton: some View {
        if let isCollected, let onToggleCollect {
            Button(action: onToggleCollect) {
                Image(systemName: isCollected ? "star.fill" : "star")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(isCollected ? MusicTint.accent : .primary)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: isCollected)
            }
            .buttonStyle(CatalogCodaCircleGlassButtonStyle(diameter: 38, isHighlighted: isCollected))
            .help(
                collectCount.flatMap { $0 > 0 ? "\(tr(isCollected ? "已收藏" : "收藏")) \(Self.compactMetric($0))" : nil }
                    ?? tr(isCollected ? "已收藏（点击取消收藏）" : "收藏")
            )
            .accessibilityLabel(Text(tr(isCollected ? "已收藏" : "收藏")))
        } else if let onEditOwned {
            Button(action: onEditOwned) {
                Image(systemName: "pencil")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(CatalogCodaCircleGlassButtonStyle(diameter: 38))
            .help(tr("编辑歌单资料"))
            .accessibilityLabel(Text(tr("编辑歌单")))
        } else {
            Button {
                guard let randomTrack = tracksToPlay.randomElement() ?? tracksToPlay.first else { return }
                model.player.setShuffled(true)
                model.player.play(randomTrack, in: tracksToPlay)
            } label: {
                Image(systemName: "shuffle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(CatalogCodaCircleGlassButtonStyle(diameter: 38))
            .disabled(tracksToPlay.isEmpty)
            .help(tr("随机播放"))
            .accessibilityLabel(Text(tr("随机播放")))
        }
    }

    @ViewBuilder
    private var moreMenuItems: some View {
        Button(tr("随机播放"), systemImage: "shuffle") {
            guard let randomTrack = tracksToPlay.randomElement() ?? tracksToPlay.first else { return }
            model.player.setShuffled(true)
            model.player.play(randomTrack, in: tracksToPlay)
        }
        .disabled(tracksToPlay.isEmpty)

        Button(tr("下一首播放全部"), systemImage: "text.line.first.and.arrowtriangle.forward") {
            let batch = Array(tracksToPlay.prefix(50))
            guard !batch.isEmpty else { return }
            for item in batch.reversed() {
                model.player.playNext(item)
            }
            catalog.showToast("已将 \(batch.count) 首歌曲加入下一首播放")
        }
        .disabled(tracksToPlay.isEmpty)

        if let onStartRadio {
            Button(tr("开启电台漫游"), systemImage: "dot.radiowaves.left.and.right", action: onStartRadio)
        }

        if let onTogglePicking {
            Divider()
            Button(
                tr(isPicking ? "退出批量操作" : "批量选择歌曲"),
                systemImage: isPicking ? "xmark.circle" : "checkmark.circle",
                action: onTogglePicking
            )
        }

        if let onSortByOrder {
            Menu(tr("排序歌曲")) {
                Button(tr("按歌名 A–Z 排序"), systemImage: "textformat.abc") {
                    onSortByOrder(.titleAscending)
                }
                Button(tr("按歌手 A–Z 排序"), systemImage: "person.2") {
                    onSortByOrder(.performerAscending)
                }
                Button(tr("按时长从长到短"), systemImage: "clock") {
                    onSortByOrder(.durationDescending)
                }
                Button(tr("倒序排列"), systemImage: "arrow.up.arrow.down") {
                    onSortByOrder(.reversed)
                }
            }
        }

        if onOpenComments != nil || onShare != nil || onEditOwned != nil || onTogglePrivacyOwned != nil {
            Divider()
        }

        if let onOpenComments {
            let commentLabel: String = {
                if let c = commentCount, c > 0 {
                    return "\(tr("查看评论"))（\(Self.compactMetric(c))）"
                }
                return tr("查看评论…")
            }()
            Button(commentLabel, systemImage: "bubble.left", action: onOpenComments)
        }

        if let onShare {
            let shareLabel: String = {
                if let s = shareCount, s > 0 {
                    return "\(tr("复制分享链接"))（\(Self.compactMetric(s))）"
                }
                return tr("复制分享链接")
            }()
            Button(shareLabel, systemImage: "square.and.arrow.up", action: onShare)
        }

        if let isPrivateOwned, let onTogglePrivacyOwned {
            Button(
                tr(isPrivateOwned ? "设为公开歌单" : "设为隐私歌单"),
                systemImage: isPrivateOwned ? "globe" : "lock.fill",
                action: onTogglePrivacyOwned
            )
        }

        if let onEditOwned {
            Button(tr("编辑歌单资料…"), systemImage: "pencil", action: onEditOwned)
        }

        if let onDeleteOwned {
            Divider()
            Button(tr("删除歌单…"), systemImage: "trash", role: .destructive, action: onDeleteOwned)
        }
    }

    private static func formattedReleaseDate(from rawTimestamp: Int64?) -> String? {
        guard let rawTimestamp, rawTimestamp > 0 else { return nil }
        let seconds = rawTimestamp > 10_000_000_000 ? Double(rawTimestamp) / 1000.0 : Double(rawTimestamp)
        let date = Date(timeIntervalSince1970: seconds)
        let comps = gregorianCalendar.dateComponents([.year, .month, .day], from: date)
        guard let y = comps.year, let m = comps.month, let d = comps.day, y >= 1971, y <= 2100 else {
            return nil
        }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    private static func compactMetric(_ count: Int) -> String {
        switch QipaoL10n.currentLanguage() {
        case .en:
            if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000.0) }
            if count >= 1_000 { return String(format: "%.1fK", Double(count) / 1_000.0) }
            return "\(count)"
        case .zhHant:
            if count >= 10_000 { return String(format: "%.1f萬", Double(count) / 10_000.0) }
            return "\(count)"
        case .zhHans:
            if count >= 10_000 { return String(format: "%.1fw", Double(count) / 10_000.0) }
            return "\(count)"
        }
    }

    private static func upgradedHDURL(from url: URL?) -> URL? {
        guard let url else { return nil }
        let upgraded = url.absoluteString
            .replacingOccurrences(of: "640x640", with: "1200x1200")
            .replacingOccurrences(of: "600x600", with: "1200x1200")
            .replacingOccurrences(of: "512x512", with: "1200x1200")
            .replacingOccurrences(of: "320x320", with: "1200x1200")
        return URL(string: upgraded) ?? url
    }
}

struct DesktopNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let placeholder: String
    @Binding var name: String
    let commit: () -> Void

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(spacing: 16) {
            Text(tr(title))
                .font(.system(size: 16, weight: .semibold))
            TextField(tr(placeholder), text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 270)
                .onSubmit(commit)
            CatalogCodaGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Button(tr("取消")) { dismiss() }
                        .catalogGlassActionButton()
                    Button(tr("确定"), action: commit)
                        .catalogGlassActionButton(prominent: true, tintColor: MusicTint.accent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding(22)
        .frame(width: 332)
    }
}

private struct DesktopEditPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var title: String
    @Binding var descriptionText: String
    @Binding var isPrivate: Bool
    let currentCoverURL: URL?
    let commit: (_ pickedJPEGData: Data?, _ localPreviewURL: URL?) -> Void

    @State private var pickedJPEGData: Data?
    @State private var pickedPreviewURL: URL?

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("编辑歌单资料"))
                .font(.system(size: 16, weight: .semibold))

            HStack(spacing: 16) {
                DesktopArtworkView(url: pickedPreviewURL ?? currentCoverURL, side: 82, cornerRadius: 12)
                    .frame(width: 82, height: 82)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }

                VStack(alignment: .leading, spacing: 8) {
                    Button {
                        pickCoverFromDisk()
                    } label: {
                        Label(tr("更换歌单封面…"), systemImage: "photo.badge.plus")
                    }
                    .catalogGlassActionButton()
                    .controlSize(.small)

                    Text(tr("支持 JPG / PNG / HEIC，保存后自动上传同步至汽水音乐云端。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("歌单名称"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(tr("输入歌单名称"), text: $title)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(tr("歌单简介"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                TextField(tr("选填：添加歌单简介"), text: $descriptionText, axis: .vertical)
                    .lineLimit(3...5)
                    .textFieldStyle(.roundedBorder)
            }

            Toggle(isOn: $isPrivate) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(tr("设为隐私歌单"))
                        .font(.system(size: 13, weight: .medium))
                    Text(tr("开启后仅自己可见，不会显示在公开个人主页"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            CatalogCodaGlassGroup(spacing: 10) {
                HStack(spacing: 10) {
                    Spacer()
                    Button(tr("取消")) { dismiss() }
                        .catalogGlassActionButton()
                    Button(tr("保存")) {
                        commit(pickedJPEGData, pickedPreviewURL)
                    }
                    .catalogGlassActionButton(prominent: true, tintColor: MusicTint.accent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 408)
    }

    private func pickCoverFromDisk() {
        let panel = NSOpenPanel()
        panel.title = tr("选择歌单封面图片")
        panel.prompt = tr("选择")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url, let nsImage = NSImage(contentsOf: url) else { return }

        guard let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.90]) else {
            return
        }
        let dest = Library.coverDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        try? jpeg.write(to: dest, options: .atomic)
        pickedJPEGData = jpeg
        pickedPreviewURL = dest
    }
}

private struct DesktopPlaylistRowDropDelegate: DropDelegate {
    let targetTrackID: String
    let tracks: [any Playable]
    @Binding var draggingTrackID: String?
    let onCommitReorder: ([any Playable]) -> Void

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { draggingTrackID = nil }
        guard let draggedID = draggingTrackID,
              draggedID != targetTrackID,
              let fromIndex = tracks.firstIndex(where: { $0.uniqueId == draggedID }),
              let toIndex = tracks.firstIndex(where: { $0.uniqueId == targetTrackID }) else {
            return false
        }
        var updated = tracks
        let item = updated.remove(at: fromIndex)
        updated.insert(item, at: toIndex)
        onCommitReorder(updated)
        return true
    }
}

private struct DesktopPlaylistCommentsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let playlist: QipaoPlaylist
    var onCommentCountChanged: ((Int) -> Void)?

    var body: some View {
        let _ = AppLocalization.shared.language
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                DesktopArtworkView(url: playlist.coverURL, side: 38, cornerRadius: 8)
                    .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text(playlist.localizedTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                    Text(tr("歌单评论区"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(CatalogCodaCircleGlassButtonStyle(diameter: 28))
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            DesktopCommentsPane(
                presentation: .inspector,
                customTarget: DesktopCommentTarget(
                    entityID: playlist.id,
                    mediaType: "playlist",
                    title: playlist.localizedTitle
                ),
                onCommentCountChanged: onCommentCountChanged
            )
        }
        .frame(width: 480, height: 600)
    }
}
