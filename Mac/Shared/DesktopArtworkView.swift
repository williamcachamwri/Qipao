import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopArtworkView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let track: (any Playable)?
    let remoteURL: URL?
    var side: CGFloat = 36
    var cornerRadius: CGFloat = MusicArtworkMetrics.radius
    var showsSpecularRim: Bool = true

    @State private var loadedImage: QipaoImage?
    @State private var loadedIdentity: String

    init(
        track: any Playable,
        side: CGFloat = 36,
        cornerRadius: CGFloat = MusicArtworkMetrics.radius,
        showsSpecularRim: Bool = true
    ) {
        self.track = track
        self.remoteURL = nil
        self.side = side
        self.cornerRadius = cornerRadius
        self.showsSpecularRim = showsSpecularRim
        let identity = Self.makeIdentity(track: track, remoteURL: nil, side: side)
        _loadedImage = State(initialValue: CoverArtwork.shared.cachedImage(for: track, side: side))
        _loadedIdentity = State(initialValue: identity)
    }

    init(
        url: URL?,
        side: CGFloat = 36,
        cornerRadius: CGFloat = MusicArtworkMetrics.radius,
        showsSpecularRim: Bool = true
    ) {
        self.track = nil
        self.remoteURL = url
        self.side = side
        self.cornerRadius = cornerRadius
        self.showsSpecularRim = showsSpecularRim
        let identity = Self.makeIdentity(track: nil, remoteURL: url, side: side)
        _loadedImage = State(initialValue: CoverArtwork.shared.cachedImage(forURL: url, side: side))
        _loadedIdentity = State(initialValue: identity)
    }

    private var isCircularShape: Bool {
        side > 0 && cornerRadius >= side * 0.48
    }

    var body: some View {
        let currentIdentity = taskIdentity
        // Strictly reject `@State loadedImage` whenever `loadedIdentity != currentIdentity`
        // so switching from Song A -> Song B NEVER shows Song A's stale cover!
        let validLoaded = (loadedIdentity == currentIdentity) ? loadedImage : nil
        let displayImage = immediateCachedImage ?? validLoaded

        placeholderSurface
            .overlay {
                if let displayImage {
                    Image(qipao: displayImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: min(side * 0.36, 48), weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .modifier(ArtworkClipAndRimModifier(
                cornerRadius: cornerRadius,
                isCircular: isCircularShape,
                showsSpecularRim: showsSpecularRim && cornerRadius > 0
            ))
            .task(id: currentIdentity) {
                if let hit = immediateCachedImage {
                    if loadedImage !== hit || loadedIdentity != currentIdentity {
                        loadedImage = hit
                        loadedIdentity = currentIdentity
                    }
                    return
                }
                if loadedIdentity != currentIdentity {
                    loadedImage = nil
                    loadedIdentity = currentIdentity
                }
                if let track {
                    if let fetched = await CoverArtwork.shared.load(track: track, side: side) {
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : MusicArtworkMetrics.loadFade) {
                            loadedImage = fetched
                            loadedIdentity = currentIdentity
                        }
                    }
                } else if let remoteURL {
                    if let fetched = await CoverArtwork.shared.load(url: remoteURL, side: side) {
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : MusicArtworkMetrics.loadFade) {
                            loadedImage = fetched
                            loadedIdentity = currentIdentity
                        }
                    }
                }
            }
    }

    private var placeholderSurface: some View {
        LinearGradient(
            colors: [
                Color.secondary.opacity(MusicArtworkMetrics.placeholderFill * 1.15),
                Color.secondary.opacity(MusicArtworkMetrics.placeholderFill * 0.72)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var immediateCachedImage: QipaoImage? {
        if let track {
            return CoverArtwork.shared.cachedImage(for: track, side: side)
        }
        if let remoteURL {
            return CoverArtwork.shared.cachedImage(forURL: remoteURL, side: side)
        }
        return nil
    }

    private var taskIdentity: String {
        Self.makeIdentity(track: track, remoteURL: remoteURL, side: side)
    }

    private static func makeIdentity(track: (any Playable)?, remoteURL: URL?, side: CGFloat) -> String {
        let px = CoverArtwork.pixels(forSide: side)
        if let track {
            let coverKey = track.coverUniqueId.map(QipaoImageURLBuilder.canonicalCacheKey(forRawURL:)) ?? ""
            return "t:\(track.uniqueId):\(coverKey)@\(px)"
        }
        if let remoteURL {
            return "u:\(QipaoImageURLBuilder.canonicalCacheKey(for: remoteURL))@\(px)"
        }
        return "none"
    }
}

private struct ArtworkClipAndRimModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isCircular: Bool
    let showsSpecularRim: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if isCircular {
            if showsSpecularRim {
                content
                    .clipShape(Circle())
                    .qipaoArtworkSpecularRim(cornerRadius: cornerRadius, isCircular: true)
            } else {
                content.clipShape(Circle())
            }
        } else {
            let rect = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            if showsSpecularRim {
                content
                    .clipShape(rect)
                    .qipaoArtworkSpecularRim(cornerRadius: cornerRadius, isCircular: false)
            } else {
                content.clipShape(rect)
            }
        }
    }
}
