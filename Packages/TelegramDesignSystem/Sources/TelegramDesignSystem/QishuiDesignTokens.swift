import SwiftUI

/// Design tokens extending Doni's macOS Liquid Glass system for Qishui Music (`汽水音乐`)
/// authentication, audio quality badges, live comments, and floating desktop lyrics.
public enum QishuiBrandTokens {
    /// Qishui signature mint-emerald highlight used strictly on QR scan confirmation and lossless badges.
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
}

/// Layout and motion tokens for the minimalist Apple HIG native QR Code Login container.
public enum QishuiLoginMetrics {
    public static let windowWidth: CGFloat = 376
    public static let windowHeight: CGFloat = 468
    public static let cardWidth: CGFloat = 376
    public static let cardHeight: CGFloat = 468
    public static let cardCornerRadius: CGFloat = 24
    public static let qrBoxSide: CGFloat = 220
    public static let qrImageSide: CGFloat = 184
    public static let qrCornerRadius: CGFloat = 24
    public static let columnSpacing: CGFloat = 24
    public static let cardPadding: CGFloat = 28
    public static let statusPillHeight: CGFloat = 28
    public static let stateSpring = Animation.spring(duration: 0.28, bounce: 0.08)
}

/// Layout and typography tokens for the floating macOS Desktop Lyrics overlay (`NSPanel`).
public enum QishuiDesktopLyricsTokens {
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
            case .classicCrimson: return "Crimson"
            case .sodaEmerald: return "Soda Mint"
            case .pearlWhite: return "Pearl"
            case .warmAmber: return "Amber"
            case .skyCyan: return "Glacier"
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
