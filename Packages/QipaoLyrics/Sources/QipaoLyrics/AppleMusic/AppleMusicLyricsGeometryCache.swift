import CoreGraphics

/// 在观察系统外部缓存实时滚动帧几何数据，避免每次滚动采样触发整页歌词重绘。
@MainActor
final class AppleMusicLyricsGeometryCache {
    var frames: [LyricLine.ID: CGRect] = [:]
    var layoutHeights: [LyricLine.ID: CGFloat] = [:]
    var annotationHeights: [LyricLine.ID: CGFloat] = [:]
    var interludeFrames: [LyricInterlude.ID: CGRect] = [:]

    func remove(_ id: LyricLine.ID) {
        frames.removeValue(forKey: id)
        layoutHeights.removeValue(forKey: id)
        annotationHeights.removeValue(forKey: id)
    }

    func removeInterlude(_ id: LyricInterlude.ID) {
        interludeFrames.removeValue(forKey: id)
    }

    func removeAll() {
        frames.removeAll(keepingCapacity: true)
        layoutHeights.removeAll(keepingCapacity: true)
        annotationHeights.removeAll(keepingCapacity: true)
        interludeFrames.removeAll(keepingCapacity: true)
    }
}
