# 气泡音 (Qipao) v0.1.0 — Initial Public Release

> **气泡音 (`气泡音.app` / Qipao)** is a native **macOS 15+ Swift 6** desktop music client crafted with **Liquid Glass**, AppKit, and SwiftUI—streaming lossless Qishui Music (`汽水音乐`) with zero Electron or web-wrapper overhead.

---

## Highlights in `v0.1.0`

### Audio Engine & Studio DSP
- **In-Memory ISO-BMFF `cenc` Streaming**: Real-time `AES-128-CTR` decryption via Apple `CommonCrypto`, native `libMetaSecML.dylib` (`X-Helios` / `X-Medusa`) request signing, and `Spade` key decoding for **Hi-Res Studio**, **Lossless FLAC**, and **256/320 kbps AAC** audio plus HTTP-range **16:9 Cinema MV** video.
- **10-Band Per-Device Parametric EQ & Vocal Sing Mode (`K歌伴奏`)**: 10 ISO octave bands (`31 Hz – 16 kHz`), Preamp, Bass Boost, Stereo Spatial Width, 7 target curves (including Harman), automatic per-CoreAudio-device profile memory, and 2nd-order Butterworth real-time vocal attenuation.
- **Seamless Playback Controls**: Dual-engine equal-power Crossfade (`2s–8s`), real-time Sound Check loudness normalization, `0.75×–2.0×` pitch-preserving speed, 30s track preview audition, and CoreAudio output device switching.

### Discovery, ShazamKit Recognition & AI Curation
- **Full Qishui Discovery**: Personalized **For You (`推荐`)**, endless **Stream (`漫游`)**, **47 Mood & Scene Radios (`听歌模式`)**, **Chorus Cruise (`副歌巡航`)**, **Playlist Square**, and **Weekly Charts**.
- **Built-in Song Recognizer (`听歌识曲`)**: Identifies tracks playing in system audio (`ScreenCaptureKit`) or nearby (`Microphone` + `ShazamKit`) and matches lossless streams within seconds.
- **AI Music Mix Assistant (`AI 找歌`)**: Curates playable mixes from natural-language mood, genre, era, or BPM prompts.

### Immersive Stage, Karaoke Lyrics & Social
- **Now Playing Stage**: Liquid Glass chrome, **180g 33⅓ RPM micro-groove vinyl turntable** with articulated S-curve gimbal tonearm, and collision-free **Atmosphere Hot-Comment Danmaku (`气氛弹幕`)**.
- **Multi-Source Word-Synced Lyrics**: Official Qishui `KRC` word-by-word karaoke + bilingual translations with fallback to `AMLL TTML`, NetEase `YRC`, QQ Music `QRC`, and `LRCLIB`, alongside **Desktop Floating Lyrics** and **Menu Bar Live Lyrics**.
- **Story Lyric Poster Studio (`歌词海报工坊`)**: Exports `@3x` Apple Music Story-inspired blurred pigment cards and Swiss editorial posters (`1:1`, `4:5`, `9:16`).
- **Playlists, Social & Monochrome Sonic Archive**: Inline full comment threads with multi-photo lightbox, **Listen Together (`一起听`)** synchronized rooms, **Spotify / Apple Music / NetEase / QQ Music** external playlist importer, synced `>1,500h` mobile listening duration, and an editorial 24-hour acoustic wave **Listening Report (`听歌报告`)**.
- **Live 3-Language UI & Keyless Sparkle Appcast**: Instant switching across **Simplified Chinese**, **Traditional Chinese**, and **English**, plus certificate-free updates via `appcast.xml`.

---

## Installation Note (Ad-Hoc / Unsigned Build)

Because `气泡音.app` is distributed without a paid Apple Developer ID certificate, clear macOS Gatekeeper quarantine once after moving `气泡音.app` to `/Applications`:

```bash
xattr -cr "/Applications/气泡音.app"
```

---

## Contributors

- **[@williamcachamwri](https://github.com/williamcachamwri)** (Le Vinh Khang) — Creator, architecture, audio DSP, UI/UX & localization
