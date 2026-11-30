import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// 桌面端封面与头像视图，按目标点尺寸与屏幕倍率精确请求降采样缩略图。
struct DesktopArtworkView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    private static let placeholderGradient = LinearGradient(
        colors: [
            Color.secondary.opacity(MusicArtworkMetrics.placeholderFill * 1.15),
            Color.secondary.opacity(MusicArtworkMetrics.placeholderFill * 0.72)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    @MainActor
    private static var canonicalKeyMemo: [String: String] = [:]

    let track: (any Playable)?
    let remoteURL: URL?
    var side: CGFloat = 36
    var cornerRadius: CGFloat = MusicArtworkMetrics.radius
    var showsSpecularRim: Bool = true

    @State private var loadedImage: QipaoImage?
    @State private var loadedIdentity: String = ""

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
    }

    private var isCircularShape: Bool {
        side > 0 && cornerRadius >= side * 0.48
    }

    /// 结合目标点尺寸与显示器缩放倍率计算精确的逻辑采样边长并限制统一内存峰值。
    private var effectivePointSide: CGFloat {
        let baseSide = (side.isFinite && side > 0) ? side : 36
        let clampedScale = min(max(displayScale, 1.0), 2.0)
        let scaledPoints = (baseSide * (clampedScale / 2.0)).rounded(.up)
        return min(max(scaledPoints, 16), 384)
    }

    var body: some View {
        let targetSide = effectivePointSide
        let currentIdentity = Self.makeIdentity(
            track: track,
            remoteURL: remoteURL,
            effectiveSide: targetSide
        )
        // 严格校验加载标识，防止切歌或复用行时短暂闪现旧封面。
        let cachedHit = immediateCachedImage(forSide: targetSide)
        let validLoaded = (loadedIdentity == currentIdentity) ? loadedImage : nil
        let displayImage = cachedHit ?? validLoaded

        Self.placeholderGradient
            .overlay {
                if let displayImage {
                    Image(qipao: displayImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .transition(.opacity)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: min(max(side, 16) * 0.36, 48), weight: .medium))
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
                if let hit = immediateCachedImage(forSide: targetSide) {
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
                    if let fetched = await CoverArtwork.shared.load(track: track, side: targetSide) {
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : MusicArtworkMetrics.loadFade) {
                            loadedImage = fetched
                            loadedIdentity = currentIdentity
                        }
                    }
                } else if let remoteURL {
                    if let fetched = await CoverArtwork.shared.load(url: remoteURL, side: targetSide) {
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : MusicArtworkMetrics.loadFade) {
                            loadedImage = fetched
                            loadedIdentity = currentIdentity
                        }
                    }
                }
            }
    }

    private func immediateCachedImage(forSide targetSide: CGFloat) -> QipaoImage? {
        if let track {
            return CoverArtwork.shared.cachedImage(for: track, side: targetSide)
        }
        if let remoteURL {
            return CoverArtwork.shared.cachedImage(forURL: remoteURL, side: targetSide)
        }
        return nil
    }

    @MainActor
    private static func memoizedCanonicalKey(forRaw raw: String) -> String {
        if let hit = canonicalKeyMemo[raw] {
            return hit
        }
        let resolved = QipaoImageURLBuilder.canonicalCacheKey(forRawURL: raw)
        if canonicalKeyMemo.count >= 2_048 {
            canonicalKeyMemo.removeAll(keepingCapacity: true)
        }
        canonicalKeyMemo[raw] = resolved
        return resolved
    }

    @MainActor
    private static func makeIdentity(
        track: (any Playable)?,
        remoteURL: URL?,
        effectiveSide: CGFloat
    ) -> String {
        let px = Int((effectiveSide * 2).rounded(.up))
        if let track {
            let coverKey = track.coverUniqueId.map(memoizedCanonicalKey(forRaw:)) ?? ""
            return "t:\(track.uniqueId):\(coverKey)@\(px)"
        }
        if let remoteURL {
            let urlKey = memoizedCanonicalKey(forRaw: remoteURL.absoluteString)
            return "u:\(urlKey)@\(px)"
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
