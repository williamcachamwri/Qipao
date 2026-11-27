import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopArtworkView: View {
    @EnvironmentObject private var artwork: CoverArtwork
    let track: (any Playable)?
    let remoteURL: URL?
    var side: CGFloat = 36
    var cornerRadius: CGFloat = MusicArtworkMetrics.radius

    init(track: any Playable, side: CGFloat = 36, cornerRadius: CGFloat = MusicArtworkMetrics.radius) {
        self.track = track
        self.remoteURL = nil
        self.side = side
        self.cornerRadius = cornerRadius
    }

    init(url: URL?, side: CGFloat = 36, cornerRadius: CGFloat = MusicArtworkMetrics.radius) {
        self.track = nil
        self.remoteURL = url
        self.side = side
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        let _ = artwork.revision

        Color.secondary.opacity(MusicArtworkMetrics.placeholderFill)
            .overlay {
                if let resolvedImage {
                    Image(doni: resolvedImage)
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
                if let track {
                    await artwork.load(track: track, side: side)
                } else if let remoteURL {
                    await artwork.load(url: remoteURL, side: side)
                }
            }
    }

    private var resolvedImage: DoniImage? {
        if let track {
            return artwork.image(for: track, side: side)
        }
        if let remoteURL {
            return artwork.image(forURL: remoteURL, side: side)
        }
        return nil
    }

    private var taskIdentity: String {
        if let track { return "t:\(track.uniqueId):\(Int(side))" }
        if let remoteURL { return "u:\(remoteURL.absoluteString):\(Int(side))" }
        return "none"
    }
}
