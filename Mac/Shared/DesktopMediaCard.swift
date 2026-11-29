import Support
import SwiftUI
import TelegramDesignSystem

enum DesktopCardArtwork {
    case track(any Playable)
    case url(URL?)
    case image(QipaoImage?)
    case glyph(String)
}

struct DesktopMediaCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let subtitle: String?
    let artwork: DesktopCardArtwork
    var cornerRadius: CGFloat = 9
    var isCircular = false
    var action: () -> Void
    var playAction: (() -> Void)?

    @State private var isHovered = false

    private var isVideoTrackCard: Bool {
        if case let .track(track) = artwork {
            return track.isVideoMedia
        }
        return false
    }

    var body: some View {
        VStack(alignment: isCircular ? .center : .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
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
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3)
                                .background(.black.opacity(0.62), in: .capsule)
                                .overlay {
                                    Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                                }
                                .padding(8)
                                .allowsHitTesting(false)
                            }
                        }
                        .scaleEffect(isHovered ? 1.018 : 1)
                        .shadow(
                            color: .black.opacity(isHovered ? 0.20 : 0.08),
                            radius: isHovered ? 12 : 4,
                            y: isHovered ? 6 : 2
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(title)

                if let playAction, isHovered {
                    Button(action: playAction) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(MusicTint.accent, in: .circle)
                            .shadow(radius: 8, y: 3)
                    }
                    .buttonStyle(.plain)
                    .padding(10)
                    .help(localized("播放《%@》", title))
                    .transition(.scale.combined(with: .opacity))
                }
            }

            Text(title)
                .font(.system(size: 14, weight: .medium))
                .lineLimit(1)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: isCircular ? .center : .leading)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.24, extraBounce: 0.08)) {
                isHovered = hovering
            }
        }
    }

    @ViewBuilder private var surface: some View {
        let clipRadius = isCircular ? 999 : cornerRadius
        switch artwork {
        case let .track(track):
            DesktopArtworkView(track: track, side: 180, cornerRadius: clipRadius)
        case let .url(url):
            DesktopArtworkView(url: url, side: 180, cornerRadius: clipRadius)
        case let .image(image):
            if let image {
                Color.secondary.opacity(MusicArtworkMetrics.placeholderFill)
                    .overlay {
                        Image(qipao: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .clipShape(.rect(cornerRadius: clipRadius, style: .continuous))
            } else {
                glyph("music.note", radius: clipRadius)
            }
        case let .glyph(name):
            glyph(name, radius: clipRadius)
        }
    }

    private func glyph(_ name: String, radius: CGFloat) -> some View {
        ZStack {
            Color.secondary.opacity(MusicArtworkMetrics.placeholderFill)
            Image(systemName: name)
                .font(MusicArtworkMetrics.placeholderGlyph)
                .foregroundStyle(.tertiary)
        }
        .clipShape(.rect(cornerRadius: radius, style: .continuous))
    }
}
