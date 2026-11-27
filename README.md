# QishuiMac — Native Swift 6 & Liquid Glass macOS Client for 汽水音乐

A 100% native macOS Swift 6 desktop music player combining **Doni's** Apple Music-grade Liquid Glass interface, design system, and word-synced lyrics engine with **Qishui Music (`汽水音乐` v3.7.0)**'s full cloud backend, CENC AES-128-CTR stream decryption, live comments, and QR code authentication.

## Highlights

- **100% Doni macOS UI & Liquid Glass Architecture**:
  - Native `.sidebarAdaptable` `TabView` locked with `DesktopSidebarVisibilityLock`
  - Floating `736 × 54` Liquid Glass bottom player (`GlassEffectContainer` + `.glassEffect(.regular, in: .rect(cornerRadius: 27))`)
  - Window-expanding `258 pt` trailing inspector (`Lyrics`, `Comments`, `Queue`) via `DesktopMainWindowConfiguration`
  - Full-window Now Playing experience with `NSTitlebarAccessoryViewController` glass controls and `1 / 0.74` spring artwork choreography
  - Apple Music word-synced karaoke lyrics (`DoniLyrics` + `DoniLyricsDesktop`) with distance blur, hover-to-clear, long-tone emphasis, and bilingual translations
  - Always-on-top Floating Desktop Lyrics `NSPanel` (`⌘⇧D`) across all macOS Spaces and full-screen apps with click-through lock (`⌘⌥L`)
- **Redesigned Modern QR Login (`DesktopLoginView`)**:
  - Architectural two-column Liquid Glass login card with crisp CoreImage vector QR generation (`https://bff-pc.qishui.com/light/invoke/scan_login`)
  - Offscreen `WKWebView` Passport `sdk-glue.js` bridge signing `/passport/web/get_qrcode/` and `/passport/web/check_qrconnect/`
  - Web/SMS fallback login sheet and 1-click raw `Cookie` session import stored in macOS Keychain
- **Zero-Daemon, Zero-FFmpeg Native Qishui Backend (`Packages/QishuiCore`)**:
  - C++ `QishuiNativeBridge` dynamically binding `libMetaSecML.dylib` (`X-Helios` & `X-Medusa`) and `DecodeSpadeV1` (`spade_a` -> 16-byte AES-128 key)
  - Pure Swift + `CommonCrypto` ISO-BMFF `cenc` AES-128-CTR decryptor (`CencMp4Decryptor`) playing `medium`, `higher`, `highest`, `lossless` FLAC, `hi_res`, and `spatial` `.m4a` streams natively in `AVAudioPlayer`
  - Full Qishui GoAPI coverage: Daily Radio (`FeedSongTab`), `DiscoverView` & Charts, `Sug` + multi-entity `Search`, Cloud Playlists CRUD, Liked Songs sync, Album & Artist pages, and live song `Comments` + replies.

## Build & Test

```bash
make test
make build
```
