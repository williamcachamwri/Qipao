import SwiftUI

/// 登录鉴权、音质徽标、实时评论与桌面悬浮歌词的品牌设计令牌。
public enum QipaoBrandTokens {
    /// 自适应单色强调色（深色纯白、浅色曜石黑）。
    public static let sodaMintRGB: UInt32 = 0xFFFFFF
    public static let sodaMint = MusicTint.accent

    /// 自适应会员徽标强调色。
    public static let vipGoldRGB: UInt32 = 0xFFFFFF
    public static let vipGold = MusicTint.accent

    /// 扫码登录卡片背后的深色曜石画布底色。
    public static let loginCanvasRGB: UInt32 = 0x0B0C10
    public static let loginCanvas = Color(rgb: loginCanvasRGB)

    /// 扫码登录与会话导入弹窗的抬升深色卡片底色。
    public static let loginCardRGB: UInt32 = 0x15171E
    public static let loginCard = Color(rgb: loginCardRGB)

    /// 自适应单色高对比辅助令牌。
    public static let codaCrimsonRGB: UInt32 = 0xFFFFFF
    public static let codaCrimson = MusicTint.accent
    public static let codaCrimsonDeepRGB: UInt32 = 0x0D0E11
    public static let codaCrimsonDeep = MusicTint.onAccent
}

/// 原生扫码登录窗口的布局尺寸与弹性过渡令牌。
public enum QipaoLoginMetrics {
    public static let windowWidth: CGFloat = 396
    public static let windowHeight: CGFloat = 468
    public static let cardWidth: CGFloat = 396
    public static let cardHeight: CGFloat = 468
    public static let cardCornerRadius: CGFloat = 24
    public static let qrBoxSide: CGFloat = 232
    public static let qrImageSide: CGFloat = 202
    public static let qrCornerRadius: CGFloat = 22
    public static let columnSpacing: CGFloat = 24
    public static let cardPadding: CGFloat = 32
    public static let statusPillHeight: CGFloat = 28
    public static let stateSpring = Animation.spring(duration: 0.28, bounce: 0.08)
}

/// 桌面悬浮歌词面板的尺寸与配色预设令牌。
public enum QipaoDesktopLyricsTokens {
    public static let defaultWidth: CGFloat = 760
    public static let defaultHeight: CGFloat = 118
    public static let minWidth: CGFloat = 480
    public static let maxWidth: CGFloat = 1160
    public static let cornerRadius: CGFloat = 18
    public static let controlBarHeight: CGFloat = 32

    public enum PalettePreset: String, CaseIterable, Identifiable, Sendable, Codable {
        case classicCrimson
        case sodaEmerald
        case pearlWhite
        case warmAmber
        case skyCyan

        private static let crimsonGradient = LinearGradient(
            colors: [Color(rgb: 0xFF5E54), Color(rgb: 0xFF2D55)],
            startPoint: .top,
            endPoint: .bottom
        )
        private static let emeraldGradient = LinearGradient(
            colors: [Color(rgb: 0x2AF5B5), Color(rgb: 0x00C98D)],
            startPoint: .top,
            endPoint: .bottom
        )
        private static let pearlGradient = LinearGradient(
            colors: [Color(rgb: 0xFFFFFF), Color(rgb: 0xD9E2EC)],
            startPoint: .top,
            endPoint: .bottom
        )
        private static let amberGradient = LinearGradient(
            colors: [Color(rgb: 0xFFD479), Color(rgb: 0xFF9F1C)],
            startPoint: .top,
            endPoint: .bottom
        )
        private static let cyanGradient = LinearGradient(
            colors: [Color(rgb: 0x6BE5FF), Color(rgb: 0x2B95FF)],
            startPoint: .top,
            endPoint: .bottom
        )

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .classicCrimson: return "经典绯红"
            case .sodaEmerald: return "汽水薄荷"
            case .pearlWhite: return "珍珠纯白"
            case .warmAmber: return "暖金琥珀"
            case .skyCyan: return "冰川天青"
            }
        }

        public var activeStartRGB: UInt32 {
            switch self {
            case .classicCrimson: return 0xFF5E54
            case .sodaEmerald: return 0x2AF5B5
            case .pearlWhite: return 0xFFFFFF
            case .warmAmber: return 0xFFD479
            case .skyCyan: return 0x6BE5FF
            }
        }

        public var activeEndRGB: UInt32 {
            switch self {
            case .classicCrimson: return 0xFF2D55
            case .sodaEmerald: return 0x00C98D
            case .pearlWhite: return 0xD9E2EC
            case .warmAmber: return 0xFF9F1C
            case .skyCyan: return 0x2B95FF
            }
        }

        public var activeGradient: LinearGradient {
            switch self {
            case .classicCrimson: return Self.crimsonGradient
            case .sodaEmerald: return Self.emeraldGradient
            case .pearlWhite: return Self.pearlGradient
            case .warmAmber: return Self.amberGradient
            case .skyCyan: return Self.cyanGradient
            }
        }
    }
}

/// 根据屏幕倍率计算一物理像素宽度的极细分割线高度。
public enum QipaoGeometry {
    public static func hairline(displayScale: CGFloat) -> CGFloat { 1.0 / max(1.0, displayScale) }
}
