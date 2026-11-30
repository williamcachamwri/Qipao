// 移动端歌词副文本布局模块（桌面端使用独立实现）
#if os(iOS)
import SwiftUI

/// 歌词主文本与副文本布局容器，缓存子视图测量结果避免放置阶段重复测量。
public struct LyricAnnotationLayout: Layout {
    public struct CacheData {
        var width: CGFloat?
        var primarySize: CGSize = .zero
        var annotationSize: CGSize = .zero
        var hasMeasurement = false
    }

    public var expansion: CGFloat
    public let spacing: CGFloat

    public var animatableData: CGFloat {
        get { expansion }
        set { expansion = newValue }
    }

    public func makeCache(subviews: Subviews) -> CacheData {
        CacheData()
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CacheData
    ) -> CGSize {
        guard let primaryLyric = subviews.first else {
            return .zero
        }

        let primarySize: CGSize
        let annotationSize: CGSize
        if cache.hasMeasurement && cache.width == proposal.width && proposal.height == nil {
            primarySize = cache.primarySize
            annotationSize = cache.annotationSize
        } else {
            primarySize = primaryLyric.sizeThatFits(proposal)
            // 同时测量折叠态副文本，确保展开动画首帧具备稳定的目标尺寸。
            annotationSize = subviews.count > 1
                ? subviews[1].sizeThatFits(annotationProposal(from: proposal))
                : .zero
            if proposal.height == nil {
                cache.width = proposal.width
                cache.primarySize = primarySize
                cache.annotationSize = annotationSize
                cache.hasMeasurement = true
            }
        }

        guard subviews.count > 1 else {
            return primarySize
        }

        return CGSize(
            width: proposal.width
                ?? max(primarySize.width, annotationSize.width),
            height: primarySize.height
                + clampedExpansion * (spacing + annotationSize.height)
        )
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CacheData
    ) {
        guard let primaryLyric = subviews.first else { return }

        let childProposal = ProposedViewSize(
            width: bounds.width,
            height: nil
        )
        let primarySize: CGSize
        if cache.hasMeasurement,
           let cachedW = cache.width,
           abs(cachedW - bounds.width) <= 0.5 {
            primarySize = cache.primarySize
        } else {
            primarySize = primaryLyric.sizeThatFits(childProposal)
            cache.width = bounds.width
            cache.primarySize = primarySize
            if subviews.count > 1 {
                cache.annotationSize = subviews[1].sizeThatFits(childProposal)
            }
            cache.hasMeasurement = true
        }

        primaryLyric.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: childProposal
        )

        guard subviews.count > 1 else { return }
        subviews[1].place(
            at: CGPoint(
                x: bounds.minX,
                y: bounds.minY + primarySize.height + spacing
            ),
            anchor: .topLeading,
            proposal: childProposal
        )
    }

    private var clampedExpansion: CGFloat {
        min(max(expansion, 0), 1)
    }

    private func annotationProposal(
        from proposal: ProposedViewSize
    ) -> ProposedViewSize {
        ProposedViewSize(
            width: proposal.width,
            height: nil
        )
    }
}
#endif
