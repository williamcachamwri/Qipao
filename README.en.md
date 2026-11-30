<div align="center">

<img src="Docs/qipao-rounded.png" width="108" height="108" style="border-radius: 24px;" alt="气泡音 (Qipao) App Icon" />

# 气泡音 · Qipao

**Native macOS Swift 6 & Liquid Glass Music Client for Qipao (汽水音乐)**

[![Release](https://img.shields.io/github/v/release/williamcachamwri/Qipao?label=release&color=111111)](https://github.com/williamcachamwri/Qipao/releases)
[![Platform](https://img.shields.io/badge/platform-macOS%2015.0%2B-111111)](https://github.com/williamcachamwri/Qipao)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Arch](https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-111111?logo=apple&logoColor=white)](https://github.com/williamcachamwri/Qipao/releases)
[![CI](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml/badge.svg)](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml)
[![Sparkle](https://img.shields.io/badge/updater-Sparkle%202%20(EdDSA)-111111)](appcast.xml)
[![License](https://img.shields.io/badge/license-GPL--3.0-111111)](LICENSE)

**[简体中文](README.md)** · **[繁體中文](README.zh-TW.md)** · **English**

</div>

---

**气泡音** (`气泡音.app` / **Qipao**) is a pure native macOS desktop client built from the ground up with **Swift 6**, **AppKit**, **SwiftUI**, and **Liquid Glass**. It streams **Hi-Res Studio** and **Lossless FLAC** audio directly through an in-memory ISO-BMFF `cenc` (`AES-128-CTR`) decryption pipeline paired with a single-pass `120Hz VSync` word-synced karaoke engine—heavily tuned for 8GB RAM Apple Silicon Macs to deliver instant startup, ultra-low memory footprint, and zero Electron/WebView bloat.

---

## Screenshots

| Personalized Home, 47 Scene Radios & Floating Liquid Glass Sidebar | Editorial Artist Profile, 2-Column Top Songs & Discography |
| :---: | :---: |
| ![Home and Scene Radios](Docs/screenshots/01-home-scenes.png) | ![Artist Profile](Docs/screenshots/02-artist-profile.png) |
| **Cloud Playlist Detail, Live Capsule Filter & Drag Reordering** | **Listen Douyin Cinema Stage, Audio-Only Vinyl & Synced Feeds** |
| ![Cloud Playlist Detail](Docs/screenshots/03-playlist-detail.png) | ![Listen Douyin Cinema Stage](Docs/screenshots/04-listen-douyin.png) |
| **AI Music Creation Studio, ShazamKit Recognizer & AI Mix** | **Fluid Cover Mesh Now Playing, 120Hz Ruby KRC & Danmaku** |
| ![AI Music Studio and Search](Docs/screenshots/05-search-recognize-ai.png) | ![Now Playing with Fluid Mesh and KRC](Docs/screenshots/06-now-playing-danmaku.png) |
| **Inline Song Comments Drawer, Emojis & Photo Replies** | **Personal Profile, 1,550+ Hours Synced Stats & AI Creations** |
| ![Inline Song Comments](Docs/screenshots/07-comments-audio-studio.png) | ![Profile and Playlists](Docs/screenshots/08-profile-playlists.png) |

---

## Features

### Native Liquid Glass Shell & Apple Silicon Efficiency
- **Floating Liquid Glass Architecture**: Floating glass sidebar with live account card, official vector SVG VIP badges, spring-animated glass selection pills, inline **Created Playlists** (`+` quick create/import) & **Collected Playlists** with artwork thumbnails and live playback waveforms, classic `758×54` floating glass mini-player, and an adaptive high-contrast monochrome accent system.
- **Editorial Artist, Album & Playlist Pages**: `192pt` circular artist portrait hero, 2-column **Top Songs** grid, and expandable album shelves; cloud playlist and album detail pages include a top capsule live filter (`Search in playlist`) and drag-and-drop cloud track reordering.
- **Extreme 8GB Apple Silicon Optimization**: Hardware `ImageIO` thumbnail downsampling with single-flight request coalescing, automatic `DispatchSource` OS memory-pressure cache eviction, offscreen-rasterized fluid artwork backdrops (`96.8%` lower GPU pixel fill-rate), SQLite `WAL` persistent prepared statements, and leaf-isolated playback progress observers—maintaining a `~95–260 MB` physical RAM footprint and `<0.5%` Main Thread playback overhead.

### Audio Engine & Studio DSP
- **In-Memory ISO-BMFF `cenc` Decryption**: Hardware-accelerated `AES-128-CTR` stream & HTTP-range video decryption via Apple `CommonCrypto`, paired with `libMetaSecML.dylib` (`X-Helios` / `X-Medusa`) request signing and `Spade` key decoding.
- **Lossless & Local Playback**: Streams **Hi-Res Studio**, **Lossless FLAC**, **320k**, and **256k AAC**, caches tracks offline, and imports local audio via drag-and-drop (`MP3`, `FLAC`, `M4A`, `ALAC`, `WAV`, `AIFF`, `OGG`).
- **Bit-Perfect Hardware Sample-Rate Switching (`原生采样率直通`)**: Pre-probes lossless audio sample rate and bit depth (`44.1 – 384 kHz` / `16–32 bit`) before `AVAudioEngine` mounts and locks wired headphones or external USB DAC clocks directly to the native rate (or synchronous integer harmonics), eliminating macOS fractional resampling while protecting Bluetooth fixed-clock devices and restoring baseline rates on quit.
- **10-Band Per-Device Parametric EQ**: 10 ISO octave bands (`31 Hz – 16 kHz`, `±12 dB`), Preamp, Bass Boost, Stereo Spatial Width, 7 target curves (including Harman), and **automatic per-CoreAudio-device memory**.
- **Real-Time Karaoke Sing Mode (`K歌伴奏`)**: 2nd-order Butterworth low/high-pass sub-bass & air preservation (`150 Hz` / `7.5 kHz`) with adjustable mid-channel vocal attenuation (`0%` instrumental to `100%` guide vocal).
- **Gapless Transitions & Output Routing**: Dual-engine equal-power Crossfade (`Off / 2s / 4s / 6s / 8s`), real-time Sound Check loudness normalization, pitch-preserving playback speed (`0.75× – 2.0×`), 30-second track audition, official Qipao **Spatial Audio** & Sound Effects, and CoreAudio output device selection.

### Discovery, Listen Douyin, Recognition & AI Music Studio
- **Listen Douyin Cinema Stage (`听抖音`, `⌘5`)**: Concentric Liquid Glass two-column theater with living cover aura, instant switching between **HD Video** and **33⅓ RPM Vinyl Audio-Only** playback (`闭屏纯听`), multi-episode series drawer, playback speed memory, and synced Douyin **Liked / Collected / History** feeds.
- **AI Music Creation Studio (`汽水 AI 创作工坊`, `⌘⇧G`)**: Dual **Inspiration Prompt** & **Custom Lyrics** modes with Pop, DJ, Electronic, Hip-Hop, R&B, Guofeng, and K-pop genre & male/female vocal synthesis—generating full cloud vocal tracks synced bidirectionally with the Qipao mobile app.
- **47 Scene & Mood Radios (`听歌模式`)**: Instant switching across Familiar, Fresh, Late-Night EMO, DJ, Workout, Chill, Jazz Bar, Focus, and 40+ personalized feeds.
- **Chorus Cruise Mode (`副歌巡航`)**: Jump straight to a song's climax (`chorus_v2`) or continuously cruise chorus highlights across your feed.
- **Built-in Song Recognizer (`听歌识曲`)**: Powered by `ShazamKit` + `ScreenCaptureKit` to identify music playing directly in macOS system audio (browsers, Douyin, videos) or via microphone and match lossless catalog tracks in seconds.
- **AI Music Mix (`AI 找歌`) & Discover**: Instant playable mixes from natural-language mood, genre, era, or BPM prompts, plus Curated Playlist Square, Weekly Leaderboards, Artist Radio, and `16:9` MV streaming.

### Fluid Artwork Stage, 120Hz Word-Synced Lyrics & Dock Mini-Player
- **Living Multi-Color Fluid Mesh Backdrop**: Extracts 6 perceptual dominant pigments from the current album cover to drive a smooth, GPU-composited multi-color `MeshGradient` stage.
- **120Hz VSync Single-Pass Ruby Karaoke Engine**: Line-level `clipToLayer` compositing eliminates per-glyph offscreen blurs, paired with optical glyph-width timing interpolation, phase-locked audio clock sync, and **Pinyin / Romaji ruby annotations**; supports official Qipao `KRC`, `AMLL TTML`, NetEase `YRC`, QQ Music `QRC`, and `LRCLIB`, with `60 / 120 FPS` refresh rates, `16–44pt` sizing, and `±5.0s` offset.
- **Embedded macOS Dock Mini-Player (`程序坞内嵌播放器`)**: Reserves native `spacer-tile` slots directly inside the macOS Dock with zero running-indicator dot (`•`), supporting multi-monitor setups, Bottom/Left/Right Dock orientations, and real-time `AXUIElement` tracking across Dock magnification and auto-hide; offers **Compact**, **Standard**, and **Wide** progressive layouts and cleanly restores your Dock on quit.
- **Desktop Floating Lyrics & Menu Bar Player**: Always-on-top `120Hz` translucent karaoke overlay across full-screen Spaces (with click-through lock) plus live lyrics and mini player controls in the macOS status bar.
- **180g Vinyl Turntable, Collision-Free Danmaku & Lyric Poster Studio**: 33⅓ RPM micro-groove platter with articulated S-curve tonearm; pixel-accurate multi-lane comment Danmaku with hover-to-pause and 1-click like; `@3x` Apple Music Story & Swiss editorial poster export (`1:1`, `4:5`, `9:16`).

### Social, Playlist Migration & Account Sync
- **External Playlist Importer**: 1-click import from **Spotify**, **Apple Music**, **NetEase Cloud Music**, **QQ Music**, or plain `Song - Artist` text lists directly into cloud playlists.
- **Full Inline Comments & Lightbox**: Unpaginated comment streaming, Hot/Newest sorting, full Douyin + Qipao emoji catalog, `scene=1` photo replies, and native zoom/rotate gallery lightbox.
- **Listen Together (`一起听`) & Share Links**: Timestamp-aligned real-time listening rooms and automatic clipboard/link resolution (`⌘U`) for Qipao/Douyin tracks, playlists, albums, and artists.
- **Cloud Profile & Sonic Archive (`听歌报告`)**: QR login via Qipao or Douyin, `1,550+` hours mobile listening-time sync, AI original song portfolio, Douyin social sync, and a monochrome Swiss editorial 24-hour acoustic wave report with `@3x` PNG export.
- **Live 3-Language UI & Native Sparkle 2 Auto-Updater**: Instant runtime switching across **Simplified Chinese (`简体中文`)**, **Traditional Chinese (`繁體中文`)**, and **English** (keeping the canonical `气泡音.app` bundle name), plus official **Sparkle 2.10** (`EdDSA` verification + persistent code-signing identity preserving macOS TCC permissions).

---

## Keyboard Shortcuts

### In-App Shortcuts

| Action | Shortcut |
| :--- | :--- |
| Play / Pause | `Space` |
| Previous / Next Track | `⌘←` / `⌘→` |
| Toggle Shuffle / Cycle Repeat | `⌘⌥S` / `⌘⌥R` |
| Jump to Chorus Climax (`副歌`) | `⌘⌥G` |
| Toggle Karaoke Sing Mode (`K歌伴奏`) | `⌘⌥V` |
| Like / Unlike Current Song | `⌘L` |
| Toggle Lyrics / Comments / Queue Side Panel | `⌘⇧L` / `⌘⇧K` / `⌘⇧Q` |
| Toggle / Lock Desktop Floating Lyrics | `⌘⇧D` / `⌘⌥L` |
| Toggle Embedded Dock Mini-Player | `⌘⌥⇧D` |
| Search / For You / Discover | `⌘F` / `⌘1` / `⌘2` |
| Liked Songs / Stream / Listen Douyin / Profile | `⌘3` / `⌘4` / `⌘5` / `⌘0` |
| AI Music Creation Studio / Song Recognizer | `⌘⇧G` / `⌘⇧R` |
| Import Local Audio Files | `⌘I` |
| Open Qipao / Douyin Share Link | `⌘U` |
| Navigate Back / Close Overlay | `⌘[` / `Esc` |
| Settings | `⌘,` |

### System-Wide Global Media Hotkeys (Customizable in Settings)

| Global Action (Works in Background & Full-Screen Apps) | Default Shortcut |
| :--- | :--- |
| Play / Pause | `⌃⌥Space` |
| Next / Previous Track | `⌃⌥→` / `⌃⌥←` |
| Like / Unlike Current Song | `⌃⌥L` |
| Show / Hide Desktop Floating Lyrics | `⌃⌥D` |
| Jump to Chorus Climax | `⌃⌥C` |
| Show / Hide Menu Bar Live Lyrics | `⌃⌥M` |

---

## Installation

### Download Release
1. Download the latest **`气泡音`** installer matching your Mac (`macos-arm64` for Apple Silicon or `macos-x86_64` for Intel, available as `.dmg` or `.zip`) from [**GitHub Releases**](https://github.com/williamcachamwri/Qipao/releases).
2. Drag **`气泡音.app`** into `/Applications`.
3. Because builds are ad-hoc signed without an Apple Developer ID certificate, clear Gatekeeper quarantine once before first launch:

```bash
xattr -cr "/Applications/气泡音.app"
open "/Applications/气泡音.app"
```

### Sparkle 2 Auto-Updates
`气泡音` checks [`appcast.xml`](appcast.xml) (`SUFeedURL`) and GitHub Releases with `EdDSA` signature verification. Check manually anytime via **`气泡音 → Check for Updates…`** or **`Settings → About`**.

### Build from Source

Requirements: **macOS 15.0+**, **Xcode 16.2+** (Swift 6), and [`xcodegen`](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/williamcachamwri/Qipao.git
cd Qipao

# Run Swift Testing & XCTest suites
make test

# Build & install /Applications/气泡音.app
make install
```

### Version Bumping & Appcast Generation

```bash
# Bump patch, minor, major, or explicit X.Y.Z
make bump VERSION=0.2.5

# Build standalone Apple Silicon (arm64) & Intel (x86_64) release packages
make release

# Generate EdDSA-signed Sparkle appcasts for both architectures
./Scripts/generate-appcast.sh 0.2.5 9000205 dist/Qipao-0.2.5-macos-arm64.zip "" appcast.xml
./Scripts/generate-appcast.sh 0.2.5 9000205 dist/Qipao-0.2.5-macos-x86_64.zip "" dist/appcast-x86_64.xml
```

---

## Project Architecture

```text
Qipao/
├── Mac/                        # AppKit + SwiftUI Liquid Glass desktop shell, Fluid Now Playing, Listen Douyin, DSP UI
├── Shared/                     # AppVersion (90XXYYZZ), Sparkle 2 updater, catalog controller & shared brand views
├── Packages/
│   ├── QipaoCore/              # Qipao API client, QR Passport, AI Studio, CENC AES-128-CTR decryptor, EQ & Sing DSP
│   ├── QipaoLyrics/            # Multi-provider KRC / TTML / YRC / QRC / LRCLIB parser, Pinyin ruby & 120Hz renderer
│   ├── QipaoLyricsDesktop/     # NSPanel click-through 120Hz Desktop Floating Karaoke Lyrics
│   ├── TelegramDesignSystem/   # Design tokens, spring motion curves & Liquid Glass surface modifiers
│   └── Support/                # SQLite WAL store, ImageIO downsampled cache & live 3-language localization engine
├── Frameworks/                 # Universal (arm64 + x86_64) libMetaSecML.dylib bridge & Sparkle.framework
├── Scripts/                    # SemVer bump-version.sh & EdDSA Sparkle generate-appcast.sh
└── appcast.xml                 # Sparkle 2.0 release feed
```

---

## Contributing

Contributions, bug reports, and pull requests are welcome! Please read [**CONTRIBUTING.md**](CONTRIBUTING.md) for Conventional Commits rules, XcodeGen setup, and code style guidelines.

## Contributors

- [@williamcachamwri](https://github.com/williamcachamwri)

## License

Released under the [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE).  
Copyright © 2026 Le Vinh Khang ([@williamcachamwri](https://github.com/williamcachamwri)).
