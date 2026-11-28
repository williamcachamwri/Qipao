import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopArtworkView: View {
    let track: (any Playable)?
    let remoteURL: URL?
    var side: CGFloat = 36
    var cornerRadius: CGFloat = MusicArtworkMetrics.radius

    @State private var loadedImage: DoniImage?

    init(track: any Playable, side: CGFloat = 36, cornerRadius: CGFloat = MusicArtworkMetrics.radius) {
        self.track = track
        self.remoteURL = nil
        self.side = side
        self.cornerRadius = cornerRadius
        _loadedImage = State(initialValue: CoverArtwork.shared.cachedImage(for: track, side: side))
    }

    init(url: URL?, side: CGFloat = 36, cornerRadius: CGFloat = MusicArtworkMetrics.radius) {
        self.track = nil
        self.remoteURL = url
        self.side = side
        self.cornerRadius = cornerRadius
        _loadedImage = State(initialValue: CoverArtwork.shared.cachedImage(forURL: url, side: side))
    }

    var body: some View {
        let displayImage = immediateCachedImage ?? loadedImage

        Color.secondary.opacity(MusicArtworkMetrics.placeholderFill)
            .overlay {
                if let displayImage {
                    Image(doni: displayImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: min(side * 0.36, 48), weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
            .clipped()
            .clipShape(.rect(cornerRadius: cornerRadius, style: .continuous))
            .task(id: taskIdentity) {
                if let hit = immediateCachedImage {
                    if loadedImage !== hit { loadedImage = hit }
                    return
                }
                if let track {
                    if let fetched = await CoverArtwork.shared.load(track: track, side: side) {
                        loadedImage = fetched
                    }
                } else if let remoteURL {
                    if let fetched = await CoverArtwork.shared.load(url: remoteURL, side: side) {
                        loadedImage = fetched
                    }
                }
            }
    }

    private var immediateCachedImage: DoniImage? {
        if let track {
            return CoverArtwork.shared.cachedImage(for: track, side: side)
        }
        if let remoteURL {
            return CoverArtwork.shared.cachedImage(forURL: remoteURL, side: side)
        }
        return nil
    }

    private var taskIdentity: String {
        if let track { return "t:\(track.uniqueId):\(Int(side))" }
        if let remoteURL { return "u:\(remoteURL.absoluteString):\(Int(side))" }
        return "none"
    }
}
