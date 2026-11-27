# Floating Desktop Lyrics (`DesktopFloatingLyricsController`)

Modeled directly after Qishui Music's `desktopLyrics` service, `DesktopFloatingLyricsController` manages a dedicated AppKit `NSPanel`:

- Style: `[.borderless, .nonactivatingPanel, .resizable]`
- Level: `.statusBar`
- Collection behavior: `[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]`
- Karaoke rendering: Sub-millisecond word-by-word mask fill driven by `QishuiLyricConverter` KRC `LyricSyllable` timings + optional bilingual translation subtitle.
- Controls: Play/Pause, Previous/Next, Font Size (`20–44 pt`), 5 color gradient presets, Bilingual toggle (`译`), and Click-Through Lock (`ignoresMouseEvents = true`, unlockable via `⌘⌥L` or the Dock menu).
