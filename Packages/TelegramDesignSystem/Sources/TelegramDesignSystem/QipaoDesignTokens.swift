import SwiftUI

/// Design tokens extending Qipao's macOS Liquid Glass system for Qipao (`汽水音乐`)
/// authentication, audio quality badges, live comments, and floating desktop lyrics.
public enum QipaoBrandTokens {
    /// Qipao signature mint-emerald highlight used strictly on QR scan confirmation and lossless badges.
    public static let sodaMintRGB: UInt32 = 0x00E5A3
    public static let sodaMint = Color(rgb: sodaMintRGB)

    /// Warm gold tint for SVIP / Hi-Res / Spatial Audio badges.
    public static let vipGoldRGB: UInt32 = 0xF5C469
    public static let vipGold = Color(rgb: vipGoldRGB)

    /// Deep obsidian backdrop used behind the Liquid Glass QR login card.
    public static let loginCanvasRGB: UInt32 = 0x0B0C10
    public static let loginCanvas = Color(rgb: loginCanvasRGB)

    /// Elevated dark card surface for QR login and session import sheets.
    public static let loginCardRGB: UInt32 = 0x15171E
    public static let loginCard = Color(rgb: loginCardRGB)

    /// Coda v0.1.4 signature coral-crimson highlight (`#EC4949`) and deep pressed shade (`#C92929`).
    public static let codaCrimsonRGB: UInt32 = 0xEC4949
    public static let codaCrimson = Color(rgb: codaCrimsonRGB)
    public static let codaCrimsonDeepRGB: UInt32 = 0xC92929
    public static let codaCrimsonDeep = Color(rgb: codaCrimsonDeepRGB)
}

/// Layout and motion tokens for the minimalist Apple HIG native QR Code Login container.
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

/// Layout and typography tokens for the floating macOS Desktop Lyrics overlay (`NSPanel`).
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
            LinearGradient(
                colors: [Color(rgb: activeStartRGB), Color(rgb: activeEndRGB)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}
