import Support
import SwiftUI
import TelegramDesignSystem

/// 媒体卡片封面数据源枚举。
enum DesktopCardArtwork {
    case track(any Playable)
    case url(URL?)
    case image(QipaoImage?)
    case glyph(String)
}

/// 桌面端歌单、专辑、单曲与歌手卡片，按需懒挂载悬停播放浮钮。
struct DesktopMediaCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let placeholderGradient = LinearGradient(
        colors: [
            Color.secondary.opacity(MusicArtworkMetrics.placeholderFill * 1.2),
            Color.secondary.opacity(MusicArtworkMetrics.placeholderFill * 0.72)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    let title: String
    let subtitle: String?
    let artwork: DesktopCardArtwork
    var cornerRadius: CGFloat
    var isCircular: Bool
    var action: () -> Void
    var playAction: (() -> Void)?

    @State private var isHovered = false
    @State private var isPlayHovered = false

    init(
        title: String,
        subtitle: String?,
        artwork: DesktopCardArtwork,
        cornerRadius: CGFloat = 10,
        isCircular: Bool = false,
        action: @escaping () -> Void,
        playAction: (() -> Void)? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.artwork = artwork
        self.cornerRadius = cornerRadius
        self.isCircular = isCircular
        self.action = action
        self.playAction = playAction
    }

    private var isVideoTrackCard: Bool {
        if case let .track(track) = artwork {
            return track.isVideoMedia
        }
        return false
    }

    var body: some View {
        VStack(alignment: isCircular ? .center : .leading, spacing: 8) {
            ZStack(alignment: isCircular ? .center : .bottomTrailing) {
                Button(action: action) {
                    surface
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .topLeading) {
                            if isVideoTrackCard && !isCircular {
                                HStack(spacing: 3.5) {
                                    Image(systemName: "play.tv.fill")
                                        .font(.system(size: 8.5, weight: .bold))
                                    Text(tr("视频"))
                                        .font(.system(size: 9.5, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(Color.black.opacity(0.38), in: .capsule)
                                .qipaoLiquidGlassSurface(
                                    shape: .capsule,
                                    prominence: .clear,
                                    showsShadow: false
                                )
                                .padding(8)
                                .allowsHitTesting(false)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(DesktopMediaCardSurfaceButtonStyle(isHovered: isHovered, reduceMotion: reduceMotion))
                .help(title)

                if let playAction, isHovered {
                    Button(action: playAction) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(MusicTint.onAccent)
                            .offset(x: 1.0)
                            .frame(width: 40, height: 40)
                            .qipaoLiquidGlassSurface(
                                shape: .circle,
                                prominence: .prominent,
                                tint: MusicTint.accent,
                                interactive: true,
                                isHovered: isPlayHovered,
                                showsShadow: true
                            )
                    }
                    .buttonStyle(DesktopFloatingPlayOrbButtonStyle(reduceMotion: reduceMotion))
                    .padding(isCircular ? 0 : 10)
                    .onHover { isPlayHovered = $0 }
                    .help(localized("播放《%@》", title))
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 0.78).combined(with: .opacity),
                            removal: .scale(scale: 0.88).combined(with: .opacity)
                        )
                    )
                }
            }

            VStack(alignment: isCircular ? .center : .leading, spacing: 2.5) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: isCircular ? .center : .leading)
        .onHover { hovering in
            withAnimation(QipaoGlassMotion.resolve(QipaoGlassMotion.cardLiftSpring, reduceMotion: reduceMotion)) {
                isHovered = hovering
                if !hovering {
                    isPlayHovered = false
                }
            }
        }
    }

    @ViewBuilder private var surface: some View {
        let clipRadius = isCircular ? 999 : cornerRadius
        switch artwork {
        case let .track(track):
            DesktopArtworkView(track: track, side: MusicFeedMetrics.cardArtwork, cornerRadius: clipRadius)
        case let .url(url):
            DesktopArtworkView(url: url, side: MusicFeedMetrics.cardArtwork, cornerRadius: clipRadius)
        case let .image(image):
            if let image {
                let rawImage = Color.secondary.opacity(MusicArtworkMetrics.placeholderFill)
                    .overlay {
                        Image(qipao: image)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                    }
                    .clipped()
                if isCircular {
                    rawImage
                        .clipShape(Circle())
                        .qipaoArtworkSpecularRim(cornerRadius: clipRadius, isCircular: true)
                } else {
                    rawImage
                        .clipShape(RoundedRectangle(cornerRadius: clipRadius, style: .continuous))
                        .qipaoArtworkSpecularRim(cornerRadius: clipRadius, isCircular: false)
                }
            } else {
                glyph("music.note", radius: clipRadius)
            }
        case let .glyph(name):
            glyph(name, radius: clipRadius)
        }
    }

    @ViewBuilder
    private func glyph(_ name: String, radius: CGFloat) -> some View {
        let tile = ZStack {
            Self.placeholderGradient
            Image(systemName: name)
                .font(MusicArtworkMetrics.placeholderGlyph)
                .foregroundStyle(.tertiary)
        }
        if isCircular {
            tile
                .clipShape(Circle())
                .qipaoArtworkSpecularRim(cornerRadius: radius, isCircular: true)
        } else {
            tile
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .qipaoArtworkSpecularRim(cornerRadius: radius, isCircular: false)
        }
    }
}

private struct DesktopMediaCardSurfaceButtonStyle: ButtonStyle {
    let isHovered: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        let scale = QipaoGlassMotion.interactiveScale(
            isHovered: isHovered,
            isPressed: configuration.isPressed,
            hoverScale: QipaoGlassTokens.cardHoverScale,
            pressedScale: QipaoGlassTokens.cardPressedScale,
            reduceMotion: reduceMotion
        )
        configuration.label
            .scaleEffect(scale)
            .shadow(
                color: .black.opacity(isHovered ? 0.22 : 0.08),
                radius: isHovered ? 16 : 5,
                y: isHovered ? 8 : 2.5
            )
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

private struct DesktopFloatingPlayOrbButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? QipaoGlassTokens.iconPressedScale : 1.0)
            .animation(QipaoGlassMotion.resolve(QipaoGlassMotion.pressSpring, reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}
