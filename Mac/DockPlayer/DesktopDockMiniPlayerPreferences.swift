import Foundation
import Observation

enum DockMiniPlayerIconStyle: String, CaseIterable, Identifiable, Sendable {
    case albumArtwork
    case appIcon

    var id: String { rawValue }
}

/// 程序坞内嵌迷你播放器槽位宽度档位。
enum DockMiniPlayerWidthPreset: Int, CaseIterable, Identifiable, Sendable {
    case compact = 1
    case standard = 2
    case wide = 3

    var id: Int { rawValue }
    /// 在程序坞持久应用区预留的纯空白占位格总数。
    var totalSlotTiles: Int { rawValue + 1 }
}

/// 程序坞内嵌液态玻璃迷你播放器的持久化偏好设置。
@MainActor
@Observable
final class DesktopDockMiniPlayerPreferences {
    static let shared = DesktopDockMiniPlayerPreferences()

    private static let enabledKey = "qipao.dockMiniPlayer.enabled"
    private static let iconStyleKey = "qipao.dockMiniPlayer.iconStyle"
    private static let widthPresetKey = "qipao.dockMiniPlayer.slotSpanV2"

    var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            onEnabledChanged?(isEnabled)
        }
    }

    var iconStyle: DockMiniPlayerIconStyle {
        didSet {
            guard iconStyle != oldValue else { return }
            UserDefaults.standard.set(iconStyle.rawValue, forKey: Self.iconStyleKey)
            onAppearanceChanged?()
        }
    }

    var widthPreset: DockMiniPlayerWidthPreset {
        didSet {
            guard widthPreset != oldValue else { return }
            UserDefaults.standard.set(widthPreset.rawValue, forKey: Self.widthPresetKey)
            onWidthPresetChanged?(widthPreset)
        }
    }

    @ObservationIgnored var onEnabledChanged: ((Bool) -> Void)?
    @ObservationIgnored var onWidthPresetChanged: ((DockMiniPlayerWidthPreset) -> Void)?
    @ObservationIgnored var onAppearanceChanged: (() -> Void)?

    private init() {
        let defaults = UserDefaults.standard
        self.isEnabled = defaults.bool(forKey: Self.enabledKey)
        if let rawStyle = defaults.string(forKey: Self.iconStyleKey),
           let parsed = DockMiniPlayerIconStyle(rawValue: rawStyle) {
            self.iconStyle = parsed
        } else {
            self.iconStyle = .albumArtwork
        }
        let savedCount = defaults.integer(forKey: Self.widthPresetKey)
        self.widthPreset = DockMiniPlayerWidthPreset(rawValue: savedCount) ?? .compact
    }
}
