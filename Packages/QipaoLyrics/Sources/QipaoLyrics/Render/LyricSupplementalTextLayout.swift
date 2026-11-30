import SwiftUI

public enum LyricSupplementalTextRole: Hashable {
    case primary
    case transliteration
    case translation
}

nonisolated private struct LyricSupplementalTextRoleKey: LayoutValueKey {
    public static let defaultValue = LyricSupplementalTextRole.primary
}

extension View {
    public func lyricSupplementalTextRole(
        _ role: LyricSupplementalTextRole
    ) -> some View {
        layoutValue(key: LyricSupplementalTextRoleKey.self, value: role)
    }
}

/// 三层稳定歌词行布局容器，缓存子层测量尺寸避免放置阶段重复排版计算。
public struct LyricSupplementalTextLayout: Layout {
    public struct CacheData {
        var width: CGFloat?
        var primarySize: CGSize = .zero
        var transliterationSize: CGSize = .zero
        var translationSize: CGSize = .zero
        var hasMeasurement = false
    }

    public var transliterationExpansion: CGFloat
    public var translationExpansion: CGFloat
    public let transliterationSpacing: CGFloat
    public let translationSpacing: CGFloat
    public let translationBottomPadding: CGFloat

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get {
            AnimatablePair(
                transliterationExpansion,
                translationExpansion
            )
        }
        set {
            transliterationExpansion = newValue.first
            translationExpansion = newValue.second
        }
    }

    public func makeCache(subviews: Subviews) -> CacheData {
        CacheData()
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CacheData
    ) -> CGSize {
        guard let primary = subview(.primary, in: subviews) else {
            return .zero
        }

        let childProposal = ProposedViewSize(
            width: proposal.width,
            height: nil
        )
        let primarySize: CGSize
        let transliterationSize: CGSize
        let translationSize: CGSize
        if cache.hasMeasurement && cache.width == proposal.width {
            primarySize = cache.primarySize
            transliterationSize = cache.transliterationSize
            translationSize = cache.translationSize
        } else {
            primarySize = primary.sizeThatFits(childProposal)
            transliterationSize = subview(
                .transliteration,
                in: subviews
            )?.sizeThatFits(childProposal) ?? .zero
            translationSize = subview(
                .translation,
                in: subviews
            )?.sizeThatFits(childProposal) ?? .zero
            cache.width = proposal.width
            cache.primarySize = primarySize
            cache.transliterationSize = transliterationSize
            cache.translationSize = translationSize
            cache.hasMeasurement = true
        }

        let transliterationContribution =
            clampedTransliterationExpansion
            * (
                transliterationSpacing
                    + transliterationSize.height
            )
        let translationContribution =
            clampedTranslationExpansion
            * (
                translationSpacing
                    + translationSize.height
                    + translationBottomPadding
            )
        return CGSize(
            width: proposal.width
                ?? max(
                    primarySize.width,
                    transliterationSize.width,
                    translationSize.width
                ),
            height: primarySize.height
                + transliterationContribution
                + translationContribution
        )
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout CacheData
    ) {
        guard let primary = subview(.primary, in: subviews) else {
            return
        }
        let childProposal = ProposedViewSize(
            width: bounds.width,
            height: nil
        )
        let primarySize: CGSize
        let cachedTranslitHeight: CGFloat?
        if cache.hasMeasurement,
           let cachedW = cache.width,
           abs(cachedW - bounds.width) <= 0.5 {
            primarySize = cache.primarySize
            cachedTranslitHeight = cache.transliterationSize.height
        } else {
            primarySize = primary.sizeThatFits(childProposal)
            cachedTranslitHeight = nil
        }

        primary.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: childProposal
        )

        var cursorY = bounds.minY + primarySize.height
        if let transliteration = subview(
            .transliteration,
            in: subviews
        ) {
            let height = cachedTranslitHeight
                ?? transliteration.sizeThatFits(childProposal).height
            transliteration.place(
                at: CGPoint(
                    x: bounds.minX,
                    y: cursorY + transliterationSpacing
                ),
                anchor: .topLeading,
                proposal: childProposal
            )
            cursorY += clampedTransliterationExpansion
                * (transliterationSpacing + height)
        }

        if let translation = subview(.translation, in: subviews) {
            translation.place(
                at: CGPoint(
                    x: bounds.minX,
                    y: cursorY + translationSpacing
                ),
                anchor: .topLeading,
                proposal: childProposal
            )
        }
    }

    private func subview(
        _ role: LyricSupplementalTextRole,
        in subviews: Subviews
    ) -> LayoutSubview? {
        subviews.first {
            $0[LyricSupplementalTextRoleKey.self] == role
        }
    }

    private var clampedTransliterationExpansion: CGFloat {
        min(max(transliterationExpansion, 0), 1)
    }

    private var clampedTranslationExpansion: CGFloat {
        min(max(translationExpansion, 0), 1)
    }
}
