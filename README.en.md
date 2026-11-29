<div align="center">

<img src="Docs/qipao.png" width="108" height="108" alt="气泡音 (Qipao) App Icon" />

# 气泡音 · Qipao

**Native macOS Swift 6 & Liquid Glass Music Client for Qipao (汽水音乐)**

[![Release](https://img.shields.io/github/v/release/williamcachamwri/Qipao?label=release&color=111111)](https://github.com/williamcachamwri/Qipao/releases)
[![Platform](https://img.shields.io/badge/platform-macOS%2015.0%2B-111111)](https://github.com/williamcachamwri/Qipao)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Arch](https://img.shields.io/badge/arch-Apple%20Silicon%20(arm64)-111111?logo=apple&logoColor=white)](https://github.com/williamcachamwri/Qipao/releases)
[![CI](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml/badge.svg)](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml)
[![Sparkle](https://img.shields.io/badge/updater-Sparkle%202%20(EdDSA)-111111)](appcast.xml)
[![License](https://img.shields.io/badge/license-GPL--3.0-111111)](LICENSE)

**[简体中文](README.md)** · **[繁體中文](README.zh-TW.md)** · **English**

</div>

---

**气泡音** (`气泡音.app` / **Qipao**) is a pure native macOS desktop client built from the ground up with **Swift 6**, **AppKit**, **SwiftUI**, and **Liquid Glass**. It streams **Hi-Res Studio** and **Lossless FLAC** audio directly through an in-memory ISO-BMFF `cenc` (`AES-128-CTR`) decryption pipeline—delivering instant startup, low memory footprint, and zero Electron/WebView bloat.

---

## Screenshots

| Personalized Home & 47 Scene Radios | Multi-Scope Search, ShazamKit & AI Mix |
| :---: | :---: |
| ![Home and Scene Radios](Docs/screenshots/01-home-scenes.png) | ![Search, Song Recognizer and AI Mix](Docs/screenshots/02-search-recognize-ai.png) |
| **Now Playing & Collision-Free Comment Danmaku** | **Word-Synced KRC Lyrics & Liquid Glass Controls** |
| ![Now Playing with Danmaku](Docs/screenshots/03-now-playing-danmaku.png) | ![Now Playing Clean Stage](Docs/screenshots/04-now-playing-lyrics.png) |
| **Inline Song Comments & Photo Lightbox** | **Personal Profile, Listening Stats & Imported Playlists** |
| ![Inline Song Comments](Docs/screenshots/05-comments-lightbox.png) | ![Profile and Playlists](Docs/screenshots/06-profile-playlists.png) |

---

## Features

### Audio Engine & Studio DSP
- **In-Memory ISO-BMFF `cenc` Decryption**: Hardware-accelerated `AES-128-CTR` stream & HTTP-range video decryption via Apple `CommonCrypto`, paired with `libMetaSecML.dylib` (`X-Helios` / `X-Medusa`) request signing and `Spade` key decoding.
- **Lossless & Local Playback**: Streams **Hi-Res Studio**, **Lossless FLAC**, **320k**, and **256k AAC**, caches tracks offline, and imports local audio via drag-and-drop (`MP3`, `FLAC`, `M4A`, `ALAC`, `WAV`, `AIFF`, `OGG`).
- **Bit-Perfect Hardware Sample-Rate Switching (`原生采样率直通`)**: Pre-probes lossless audio sample rate and bit depth (`44.1 – 384 kHz` / `16–32 bit`) before `AVAudioEngine` mounts and locks wired headphones or external USB DAC clocks directly to the native rate (or synchronous integer harmonics), eliminating macOS fractional resampling while automatically protecting Bluetooth fixed-clock devices and restoring baseline rates on quit.
- **10-Band Per-Device Parametric EQ**: 10 ISO octave bands (`31 Hz – 16 kHz`, `±12 dB`), Preamp, Bass Boost, Stereo Spatial Width, 7 target curves (including Harman), and **automatic per-CoreAudio-device memory**.
- **Real-Time Karaoke Sing Mode (`K歌伴奏`)**: 2nd-order Butterworth low/high-pass sub-bass & air preservation (`150 Hz` / `7.5 kHz`) with adjustable mid-channel vocal attenuation (`0%` instrumental to `100%` guide vocal).
- **Gapless Transitions & Output Routing**: Dual-engine equal-power Crossfade (`Off / 2s / 4s / 6s / 8s`), real-time Sound Check loudness normalization, pitch-preserving playback speed (`0.75× – 2.0×`), 30-second track audition, official Qipao Spatial Audio & Sound Effects, and CoreAudio output device selection.

### Discovery, Recognition & AI Curation
- **47 Scene & Mood Radios (`听歌模式`)**: Instant switching across Familiar, Fresh, Late-Night EMO, DJ, Workout, Chill, Jazz Bar, Focus, and 40+ personalized feeds.
- **Chorus Cruise Mode (`副歌巡航`)**: Jump straight to a song's climax (`chorus_v2`) or continuously cruise chorus highlights across your feed.
- **Built-in Song Recognizer (`听歌识曲`)**: Powered by `ShazamKit` + `ScreenCaptureKit` to identify music playing directly in macOS system audio (browsers, Douyin, videos) or via microphone and match lossless catalog tracks in seconds.
- **AI Music Mix Assistant (`AI 找歌`)**: Generates instant playable mixes from natural-language mood, genre, era, or BPM prompts and saves them to cloud playlists.
- **Discover & Cinema MV**: Curated Playlist Square, Weekly Leaderboards, Artist Milestones & Radio, and centered true-aspect `16:9` MV / video playback.

### Lyrics, Turntable & Visual Craft
- **Multi-Source Word-Synced Karaoke Lyrics**: Official Qipao `KRC` word-level timing + bilingual translations, automatically falling back to `AMLL TTML`, NetEase `YRC`, QQ Music `QRC`, and `LRCLIB`, with `±5.0s` offset and `16–44pt` font sizing in Settings.
- **Embedded macOS Dock Mini-Player (`程序坞内嵌播放器`)**: Reserves native `spacer-tile` slots directly inside the macOS Dock with zero running-indicator dot (`•`), supporting multi-monitor setups, Bottom/Left/Right Dock orientations, and real-time `AXUIElement` tracking across Dock magnification and auto-hide; offers **Compact**, **Standard**, and **Wide** progressive layouts with optical lens track transitions, smoothly collapsing spacers back into a single app icon when disabled or on quit.
- **Desktop Floating Lyrics & Menu Bar Player**: Always-on-top translucent karaoke overlay across full-screen Spaces (with click-through lock) plus live lyrics and mini player controls in the macOS status bar.
- **180g Audiophile Vinyl Turntable**: 33⅓ RPM micro-groove platter with specular vinyl sheen and an articulated S-curve metallic gimbal tonearm.
- **Collision-Free Atmosphere Danmaku (`气氛弹幕`)**: Pixel-accurate multi-lane scheduler floating top song comments across Now Playing with hover-to-pause and 1-click like.
- **Lyric Poster Studio (`歌词海报工坊`)**: `@3x` high-DPI Apple Music Story blurred-pigment cards and Swiss editorial editions (`1:1`, `4:5`, `9:16`) with optional translation, timecode, and QR stamp.

### Social, Playlist Migration & Account Sync
- **External Playlist Importer**: 1-click import from **Spotify**, **Apple Music**, **NetEase Cloud Music**, **QQ Music**, or plain `Song - Artist` text lists directly into cloud playlists.
- **Full Inline Comments & Lightbox**: Unpaginated comment streaming, Hot/Newest sorting, full Douyin + Qipao emoji catalog, `scene=1` photo replies, and native zoom/rotate gallery lightbox.
- **Listen Together (`一起听`) & Share Links**: Timestamp-aligned real-time listening rooms and automatic clipboard detection for Qipao/Douyin share links.
- **Cloud Profile & Sonic Archive (`听歌报告`)**: QR login via Qipao or Douyin, `>1,500h` mobile listening-time sync, Douyin favorites/following/followers sync, privacy & blocklist management, and a monochrome editorial 24-hour acoustic wave report with `@3x` PNG export.
- **Live 3-Language UI & Native Sparkle 2 Auto-Updater**: Instant runtime switching across **Simplified Chinese (`简体中文`)**, **Traditional Chinese (`繁體中文`)**, and **English** (while keeping the canonical `气泡音.app` bundle name), plus official **Sparkle 2.10** (`EdDSA` signature verification + persistent code-signing identity preserving macOS TCC permissions across in-place updates).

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
| Liked Songs / Playlists / Profile | `⌘3` / `⌘4` / `⌘0` |
| Import Local Audio Files | `⌘I` |
| Open Qipao / Douyin Share Link | `⌘U` |
| Recognize Music (`听歌识曲`) | `⌘⇧R` |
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
1. Download the latest **`气泡音`** installer (`.dmg` or `.zip`) from [**GitHub Releases**](https://github.com/williamcachamwri/Qipao/releases).
2. Drag **`气泡音.app`** into `/Applications`.
3. Because builds are ad-hoc signed without an Apple Developer ID certificate, clear Gatekeeper quarantine once before first launch:

```bash
xattr -cr "/Applications/气泡音.app"
open "/Applications/气泡音.app"
```

### Keyless Sparkle Appcast Updates
`气泡音` checks [`appcast.xml`](appcast.xml) (`SUFeedURL`) and GitHub Releases without requiring a Developer ID certificate. Check manually anytime via **`气泡音 → Check for Updates…`** or **`Settings → About`**.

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
# Bump patch (0.1.0 -> 0.1.1), minor, major, or explicit X.Y.Z
make bump VERSION=0.1.1

# Regenerate keyless Sparkle appcast.xml for a packaged archive
./Scripts/generate-appcast.sh 0.1.1 9000101 dist/Qipao-0.1.1-macos-arm64.zip
```

---

## Project Architecture

```text
Qipao/
├── Mac/                        # AppKit + SwiftUI Liquid Glass desktop shell, Now Playing, DSP UI, Settings
├── Shared/                     # AppVersion (90XXYYZZ), keyless Sparkle Appcast updater & shared brand views
├── Packages/
│   ├── QipaoCore/             # Qipao API client, QR Passport, CENC AES-128-CTR decryptor, 10-band EQ & Sing DSP
│   ├── QipaoLyrics/             # Multi-provider KRC / TTML / YRC / QRC / LRCLIB parser & timeline resolver
│   ├── QipaoLyricsDesktop/      # NSPanel click-through Desktop Floating Karaoke Lyrics
│   ├── TelegramDesignSystem/   # Design tokens, spring motion curves & glass surface modifiers
│   └── Support/                # Live 3-language localization engine (zh-Hans / zh-Hant / en)
├── Frameworks/                 # Native arm64 libMetaSecML.dylib bridge for X-Helios / X-Medusa signing
├── Scripts/                    # SemVer bump-version.sh & keyless Sparkle generate-appcast.sh
└── appcast.xml                 # Keyless Sparkle 2.0 release feed
```

---

## Contributing

Contributions, bug reports, and pull requests are welcome! Please read [**CONTRIBUTING.md**](CONTRIBUTING.md) for Conventional Commits rules, XcodeGen setup, and code style guidelines.

## Contributors

- [@williamcachamwri](https://github.com/williamcachamwri)

## License

Released under the [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE).  
Copyright © 2026 Le Vinh Khang ([@williamcachamwri](https://github.com/williamcachamwri)).
