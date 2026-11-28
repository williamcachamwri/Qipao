import Foundation
import Observation

enum DockMiniPlayerIconStyle: String, CaseIterable, Identifiable, Sendable {
    case albumArtwork
    case appIcon

    var id: String { rawValue }
}

/// Slot span inside `com.apple.dock` (`persistent-apps`):
/// - `.compact` (`1` spacer = `2.0` Dock tiles total): Compact blurred-artwork + `2 × 2` controls card (`⏸`, `⏭`, `♥`, `气泡音`).
/// - `.standard` (`2` spacers = `3.0` Dock tiles total): Slightly wider `2 × 2` card.
/// - `.wide` (`3` spacers = `4.0` Dock tiles total): Expanded card with scrolling/single-line song title + transport + coral waveform.
enum DockMiniPlayerWidthPreset: Int, CaseIterable, Identifiable, Sendable {
    case compact = 1
    case standard = 2
    case wide = 3

    var id: Int { rawValue }
    /// Total pure `spacer-tile` slots reserved in `com.apple.dock` (`2` tiles for `.compact`, `3` for `.standard`, `4` for `.wide`).
    var totalSlotTiles: Int { rawValue + 1 }
}

/// Persistent user preferences for the embedded macOS Dock Liquid Glass Mini-Player (`程序坞内嵌播放器`).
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
