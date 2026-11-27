# Design System — QishuiMac (Doni Liquid Glass for macOS)

## 1. Accent & Semantic Palette (`Packages/TelegramDesignSystem`)

| Token | Hex / Value | Role |
| --- | --- | --- |
| `MusicTint.accent` | `#FF453A` | Global macOS chrome accent, active track title, heart icon, play disc, selected inspector |
| `QishuiBrandTokens.sodaMint` | `#00E5A3` | QR scan confirmation badge, Lossless FLAC / Hi-Res audio quality indicator |
| `QishuiBrandTokens.vipGold` | `#F5C469` | SVIP / VIP account pill and Spatial Audio indicator |
| `QishuiBrandTokens.loginCanvas` | `#0B0C10` | Deep obsidian canvas behind the architectural QR login card |
| `QishuiBrandTokens.loginCard` | `#15171E` | Elevated translucent card surface under `.glassEffect(.regular)` |

## 2. Liquid Glass Surfaces (`macOS 26.0+` with `macOS 15.0` Material Fallback)

- **Floating Bottom Player (`DesktopBottomPlayer`)**: `736 × 54 pt`, `GlassEffectContainer` + `.glassEffect(.regular, in: .rect(cornerRadius: 27))`, centered in the active content column (`tabLeadingInset` + `258 pt` trailing inspector reservation).
- **Trailing Inspector (`DesktopPlayerSidePanel`)**: `258 pt` wide (`Lyrics`, `Comments`, `Queue`); `DesktopMainWindowConfiguration` expands the `NSWindow` width by `258 pt` before mounting so track list rows never reflow.
- **Full-Window Now Playing (`DesktopNowPlayingWindow`)**: Artwork backdrop scaled `1.35×` with `GaussianBlur`, `1 / 0.74` spring-bouncing album cover on the left column, Apple Music word-synced lyrics / live comments / queue on the right midpoint, and `.glassEffect(.clear.interactive(), in: .capsule)` titlebar accessories.
- **Floating Desktop Lyrics (`DesktopFloatingLyricsController`)**: Non-activating borderless `NSPanel` (`.canJoinAllSpaces`, `.fullScreenAuxiliary`), karaoke word-by-word syllable mask fill, 5 gradient presets, bilingual translation line, and click-through mouse lock (`ignoresMouseEvents`).
