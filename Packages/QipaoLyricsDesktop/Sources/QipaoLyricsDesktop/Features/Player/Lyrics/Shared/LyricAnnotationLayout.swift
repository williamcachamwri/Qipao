import QipaoLyrics
import SwiftUI

/// 歌词主文本与翻译注音双层布局容器，缓存子视图测量尺寸避免二次排版测量。
struct LyricAnnotationLayout: Layout {
    struct CacheData {
        var width: CGFloat?
        var primarySize: CGSize = .zero
        var annotationSize: CGSize = .zero
        var hasMeasurement = false
    }

    var expansion: CGFloat
    let spacing: CGFloat
    var constrainedWidth: CGFloat? = nil

    var animatableData: CGFloat {
        get { expansion }
        set { expansion = newValue }
    }

    func makeCache(subviews: Subviews) -> CacheData {
        CacheData()
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CacheData
    ) -> CGSize {
        guard let primaryLyric = subviews.first else {
            return .zero
        }

        let childProposal = constrainedProposal(from: proposal)
        let primarySize: CGSize
        let annotationSize: CGSize
        if cache.hasMeasurement && cache.width == childProposal.width {
            primarySize = cache.primarySize
            annotationSize = cache.annotationSize
        } else {
            primarySize = primaryLyric.sizeThatFits(childProposal)
            // 同时测量折叠态副文本，确保展开动画首帧具备稳定的目标尺寸。
            annotationSize = subviews.count > 1
                ? subviews[1].sizeThatFits(childProposal)
                : .zero
            cache.width = childProposal.width
            cache.primarySize = primarySize
            cache.annotationSize = annotationSize
            cache.hasMeasurement = true
        }

        guard subviews.count > 1 else {
            return CGSize(
                width: childProposal.width ?? primarySize.width,
                height: primarySize.height
            )
        }

        return CGSize(
            width: childProposal.width
                ?? max(primarySize.width, annotationSize.width),
            height: primarySize.height
                + clampedExpansion * (spacing + annotationSize.height)
        )
    }

    func placeSubviews(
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

    private func constrainedProposal(
        from proposal: ProposedViewSize
    ) -> ProposedViewSize {
        ProposedViewSize(
            width: proposal.width ?? constrainedWidth,
            height: nil
        )
    }
}
