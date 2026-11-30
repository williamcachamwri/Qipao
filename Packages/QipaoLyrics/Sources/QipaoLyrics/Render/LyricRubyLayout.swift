// 移动端注音对齐分行规划器（桌面端使用独立副本）
#if os(iOS)
import SwiftUI
import Support

/// 通过自定义水平偏移属性定位注音片段，无需向属性字符串插入占位空格。
public struct LyricRubyPlacementTextAttribute:
    TextAttribute,
    Hashable,
    Sendable
{
    public let horizontalOffset: CGFloat
}

/// 表示单行注音视觉流，仅借用原文映射宽度与折行点而不重复存储主歌词视图。
public struct LyricRubyRow: Identifiable {
    public let id: Int
    public let width: CGFloat
    public let romanizationText: Text
    public let plainRomanizationText: String
    public let romanizationTrailingVisualOverflow: CGFloat
    public let hasTimedContent: Bool
}

/// 主歌词与注音流共享的折行计划，偏移量按插入视觉换行前的原文字符计。
public struct LyricRubyLayoutPlan {
    public let rows: [LyricRubyRow]
    /// 为空表示存在超宽单元需回退原生折行，空集合表示单行即可完整容纳无需断行。
    public let sourceLineBreakCharacterOffsets: Set<Int>?
    /// 较宽注音撑开映射区间后需在后续原文单元前补偿的水平正偏移量。
    public let sourceHorizontalOffsetsByCharacterOffset: [Int: CGFloat]
}

public struct LyricRubyPlacementUnit {
    public let lyric: LyricRubyUnit
    public let romanizationOffset: CGFloat
}

@MainActor
public enum LyricRubyLayoutPlanner {
    private static let cache = LyricRubyLayoutCache()
    private static let stringWidthCache = LyricRubyStringWidthCache()

    public static func plan(
        for units: [LyricRubyUnit],
        fontSize: CGFloat,
        romanizationFontSize: CGFloat,
        primaryFontWeight: LyricsFontWeight,
        romanizationFontWeight: LyricsFontWeight,
        availableWidth: CGFloat?,
        minimumWordSpacing: CGFloat
    ) -> LyricRubyLayoutPlan {
        guard !units.isEmpty else {
            return LyricRubyLayoutPlan(
                rows: [],
                sourceLineBreakCharacterOffsets: [],
                sourceHorizontalOffsetsByCharacterOffset: [:]
            )
        }

        let maximumWidth = normalizedWidth(availableWidth)
        let spacing = normalizedSpacing(minimumWordSpacing)
        let key = LyricRubyLayoutCache.Key(
            units: units,
            fontSize: fontSize,
            romanizationFontSize: romanizationFontSize,
            primaryFontWeight: primaryFontWeight,
            romanizationFontWeight: romanizationFontWeight,
            availableWidth: maximumWidth,
            minimumWordSpacing: spacing
        )
        if let cachedPlan = cache.plan(for: key) {
            return cachedPlan
        }

        let originalFont = QipaoFont.systemFont(
            ofSize: fontSize,
            weight: primaryFontWeight.qipaoWeight
        )
        let romanizationFont = QipaoFont.systemFont(
            ofSize: romanizationFontSize,
            weight: romanizationFontWeight.qipaoWeight
        )
        let measuredUnits = units.map { unit in
            MeasuredUnit(
                lyric: unit,
                originalWidth: measuredWidth(
                    unit.originalText,
                    font: originalFont
                ),
                romanizationWidth: measuredWidth(
                    unit.romanizationText ?? "",
                    font: romanizationFont
                )
            )
        }

        var rows: [LyricRubyRow] = []
        var sourceLineBreakCharacterOffsets: Set<Int> = []
        var sourceHorizontalOffsetsByCharacterOffset: [Int: CGFloat] = [:]
        var sourceCharacterOffset = 0
        var hasOversizedUnit = false
        var rowBuilder = RowBuilder(
            id: 0,
            minimumWordSpacing: spacing
        )

        for measuredUnit in measuredUnits {
            if let offset = rowBuilder.sourceOffsetForNextUnit,
               sourceCharacterOffset > 0 {
                sourceHorizontalOffsetsByCharacterOffset[
                    sourceCharacterOffset
                ] = offset
            }
            var standaloneBuilder = RowBuilder(
                id: 0,
                minimumWordSpacing: spacing
            )
            standaloneBuilder.append(measuredUnit)
            if !standaloneBuilder.fits(within: maximumWidth) {
                hasOversizedUnit = true
            }
            if rowBuilder.containsContent,
               !rowBuilder.canAppend(
                   measuredUnit,
                   within: maximumWidth
               ) {
                if let row = rowBuilder.makeRow() {
                    rows.append(row)
                }
                sourceLineBreakCharacterOffsets.insert(
                    sourceCharacterOffset
                )
                sourceHorizontalOffsetsByCharacterOffset[
                    sourceCharacterOffset
                ] = nil
                rowBuilder = RowBuilder(
                    id: rows.count,
                    minimumWordSpacing: spacing
                )
            }
            rowBuilder.append(measuredUnit)
            sourceCharacterOffset += measuredUnit.lyric.originalText.count
        }
        if let row = rowBuilder.makeRow() {
            rows.append(row)
        }

        let plan = LyricRubyLayoutPlan(
            rows: rows,
            sourceLineBreakCharacterOffsets:
                hasOversizedUnit
                    ? nil
                    : sourceLineBreakCharacterOffsets,
            sourceHorizontalOffsetsByCharacterOffset:
                hasOversizedUnit
                    ? [:]
                    : sourceHorizontalOffsetsByCharacterOffset
        )
        cache.insert(plan, for: key)
        return plan
    }

    private static func measuredWidth(
        _ text: String,
        font: QipaoFont
    ) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return max(
            ceil(
                stringWidthCache.width(
                    for: text,
                    font: font
                )
            ),
            1
        )
    }

    private static func normalizedWidth(
        _ width: CGFloat?
    ) -> CGFloat {
        guard let width, width.isFinite, width > 0 else {
            return .greatestFiniteMagnitude
        }
        return width
    }

    private static func normalizedSpacing(
        _ spacing: CGFloat
    ) -> CGFloat {
        guard spacing.isFinite else { return 0 }
        return max(spacing, 0)
    }
}

private struct MeasuredUnit {
    public let lyric: LyricRubyUnit
    public let originalWidth: CGFloat
    public let romanizationWidth: CGFloat

    public var hasRomanization: Bool {
        romanizationWidth > 0
            && !(lyric.romanizationText ?? "").isEmpty
    }
}

/// 同步构建原文逻辑行与独立注音行，注音词紧随前词顺序排布而不居中分散。
private struct RowBuilder {
    public let id: Int
    public let minimumWordSpacing: CGFloat

    private(set) var measuredUnits: [MeasuredUnit] = []
    private(set) var placements: [LyricRubyPlacementUnit] = []
    private(set) var sourceEnd: CGFloat = 0
    private(set) var romanizationEnd: CGFloat = 0
    private(set) var naturalRomanizationEnd: CGFloat = 0
    private var hasPlacedRomanization = false

    public init(
        id: Int,
        minimumWordSpacing: CGFloat
    ) {
        self.id = id
        self.minimumWordSpacing = minimumWordSpacing
    }

    public var containsContent: Bool {
        !measuredUnits.isEmpty
    }

    public var sourceOffsetForNextUnit: CGFloat? {
        let naturalSourceWidth = measuredUnits.reduce(CGFloat.zero) {
            $0 + $1.originalWidth
        }
        let offset = sourceEnd - naturalSourceWidth
        return offset > 0.001 ? offset : nil
    }

    public func canAppend(
        _ measuredUnit: MeasuredUnit,
        within maximumWidth: CGFloat
    ) -> Bool {
        guard maximumWidth.isFinite else { return true }
        var candidate = self
        candidate.append(measuredUnit)
        return candidate.mappedWidth <= maximumWidth
    }

    public func fits(within maximumWidth: CGFloat) -> Bool {
        !maximumWidth.isFinite || mappedWidth <= maximumWidth
    }

    mutating func append(_ measuredUnit: MeasuredUnit) {
        measuredUnits.append(measuredUnit)

        let mappedSourceEnd = sourceEnd + measuredUnit.originalWidth
        guard measuredUnit.hasRomanization else {
            sourceEnd = mappedSourceEnd
            return
        }

        let romanizationStart = hasPlacedRomanization
            ? romanizationEnd + minimumWordSpacing
            : 0
        let nextRomanizationEnd =
            romanizationStart + measuredUnit.romanizationWidth

        placements.append(
            LyricRubyPlacementUnit(
                lyric: measuredUnit.lyric,
                romanizationOffset:
                    romanizationStart - naturalRomanizationEnd
            )
        )
        naturalRomanizationEnd += measuredUnit.romanizationWidth
        romanizationEnd = nextRomanizationEnd
        hasPlacedRomanization = true

        if nextRomanizationEnd > mappedSourceEnd {
            // 当注音宽于原文时按溢出量加最小词距扩展原文跨度并顺移后续字符区间。
            sourceEnd = mappedSourceEnd
                + (nextRomanizationEnd - mappedSourceEnd)
                + minimumWordSpacing
        } else {
            sourceEnd = mappedSourceEnd
        }
    }

    public func makeRow() -> LyricRubyRow? {
        guard !placements.isEmpty else { return nil }

        return LyricRubyRow(
            id: id,
            width: max(mappedWidth, 1),
            romanizationText:
                LyricRubyTextBuilder.romanizationText(
                    from: placements
                ),
            plainRomanizationText: placements.compactMap {
                $0.lyric.romanizationText
            }.joined(separator: " "),
            romanizationTrailingVisualOverflow: max(
                romanizationEnd - naturalRomanizationEnd,
                0
            ),
            hasTimedContent: placements.contains {
                LyricRubyTextBuilder.hasTimedRomanization(
                    $0.lyric
                )
            }
        )
    }

    private var mappedWidth: CGFloat {
        max(sourceEnd, romanizationEnd, 1)
    }
}

@MainActor
private final class LyricRubyStringWidthCache {
    public struct Key: Hashable {
        let text: String
        let fontName: String
        let pointSize: CGFloat
    }

    private var storage: [Key: CGFloat] = [:]
    private var insertionOrder: [Key] = []
    private let capacity = 4_096

    public func width(
        for text: String,
        font: QipaoFont
    ) -> CGFloat {
        let key = Key(
            text: text,
            fontName: font.fontName,
            pointSize: font.pointSize
        )
        if let cachedWidth = storage[key] {
            return cachedWidth
        }

        let width = (text as NSString).size(
            withAttributes: [.font: font]
        ).width
        storage[key] = width
        insertionOrder.append(key)
        if insertionOrder.count > capacity {
            let expiredKey = insertionOrder.removeFirst()
            storage.removeValue(forKey: expiredKey)
        }
        return width
    }
}

@MainActor
private final class LyricRubyLayoutCache {
    public struct Key: Hashable {
        let units: [LyricRubyUnit]
        let fontSize: CGFloat
        let romanizationFontSize: CGFloat
        let primaryFontWeight: LyricsFontWeight
        let romanizationFontWeight: LyricsFontWeight
        let availableWidth: CGFloat
        let minimumWordSpacing: CGFloat
    }

    private var storage: [Key: LyricRubyLayoutPlan] = [:]
    private var insertionOrder: [Key] = []
    private let capacity = 512

    public func plan(for key: Key) -> LyricRubyLayoutPlan? {
        storage[key]
    }

    public func insert(
        _ plan: LyricRubyLayoutPlan,
        for key: Key
    ) {
        guard storage[key] == nil else { return }

        storage[key] = plan
        insertionOrder.append(key)
        if insertionOrder.count > capacity {
            let expiredKey = insertionOrder.removeFirst()
            storage.removeValue(forKey: expiredKey)
        }
    }
}
#endif
