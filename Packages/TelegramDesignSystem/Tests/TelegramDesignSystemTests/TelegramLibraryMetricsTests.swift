import SwiftUI
import Testing
@testable import TelegramDesignSystem

@Suite("TelegramLibraryMetrics")
struct TelegramLibraryMetricsTests {
    @Test("列表缩放比例在基准字号 17 下保持原值")
    func scale() {
        // 列表基准字号固定为 17，所有等比缩放系数保持整数映射。
        #expect(TelegramLibraryMetrics.base == 17)
        #expect(TelegramLibraryMetrics.scaled(16) == 16)
        #expect(TelegramLibraryMetrics.scaled(15) == 15)
        #expect(TelegramLibraryMetrics.scaled(14) == 14)
        #expect(TelegramLibraryMetrics.scaled(12) == 12)
        #expect(TelegramLibraryMetrics.scaled(20) == 20)
        #expect(TelegramLibraryMetrics.scaled(60) == 60)
        #expect(TelegramLibraryMetrics.scaled(8) == 8)
    }

    @Test("封面方块在列表行内垂直居中且文本列起点正确")
    func artTile() {
        #expect(TelegramLibraryMetrics.artSide == 60)
        // 封面在 72 行高内垂直居中，顶部偏移为 6。
        #expect(TelegramLibraryMetrics.artTop == 6)
        // 左边距、封面宽度与图文间距之和等于文本列起始坐标 86。
        #expect(TelegramLibraryMetrics.textColumnLeft == 86)
        #expect(TelegramLibraryMetrics.leading + TelegramLibraryMetrics.artSide
            + TelegramLibraryMetrics.artToText == 86)
        #expect(TelegramLibraryMetrics.artToText == 10)
    }

    @Test("列表行各纵向锚点与搜索框圆角尺寸准确")
    func anchors() {
        // 行框为 20 时总行高为 72。
        #expect(TelegramLibraryMetrics.rowHeight == 72)
        #expect(TelegramLibraryMetrics.titleTop == 8)
        #expect(TelegramLibraryMetrics.dateTop == 10)
        #expect(TelegramLibraryMetrics.titleToPreview == -2)
        #expect(TelegramLibraryMetrics.stateSide == 20)
        #expect(TelegramLibraryMetrics.stateGlyph == 12)
        // 状态胶囊贴合内容区底部锚定。
        #expect(abs(TelegramLibraryMetrics.stateTop - 35.0) < 0.01)
        #expect(TelegramLibraryMetrics.searchFieldHeight == 36)
        #expect(TelegramLibraryMetrics.searchCornerRadius == 10.5)
    }

    @Test("专辑封面暗角不透明度为四分之一标准遮罩")
    func scrim() {
        // 无悬浮按钮叠层时仅保留轻量暗角。
        #expect(TelegramLibraryMetrics.artScrim == 0.3 / 4.0)
    }
}

@Suite("TelegramShellMetrics")
struct TelegramShellMetricsTests {
    @Test("传输控制按钮尺寸固定为 64 点")
    func transport() {
        // 壳层传输控制圆框保持 64 点标准尺寸。
        #expect(TelegramShellMetrics.transportButton == 64)
    }
}

@Suite("TelegramTrackGradient")
struct TelegramTrackGradientTests {
    @Test("无封面曲目提供七组纵向渐变配色")
    func count() {
        #expect(TelegramTrackGradient.pairs.count == 7)
    }

    @Test("色组索引按数值绝对值对七取模且最小负数安全")
    func pick() {
        #expect(TelegramTrackGradient.index(for: 0) == 0)
        #expect(TelegramTrackGradient.index(for: 6) == 6)
        #expect(TelegramTrackGradient.index(for: 7) == 0)
        #expect(TelegramTrackGradient.index(for: 15) == 1)
        #expect(TelegramTrackGradient.index(for: -3) == 3)
        #expect(TelegramTrackGradient.index(for: .min) == 0)
    }

    @Test("同一曲目种子始终映射到相同的渐变色组")
    func stable() {
        for seed in [-900_000, 1, 42, 777_777] {
            let value = Int64(seed)
            #expect(TelegramTrackGradient.index(for: value) == TelegramTrackGradient.index(for: value))
        }
    }
}
