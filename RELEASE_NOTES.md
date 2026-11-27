# Release Notes

## 1.0.0

- Ported 100% of Doni's macOS Liquid Glass shell, design system (`TelegramDesignSystem`), typography, motion curves, and Apple Music word-synced lyrics (`DoniLyrics` + `DoniLyricsDesktop`).
- Built native Swift 6 + C++ `QishuiCore` backend integrating `libMetaSecML.dylib` HTTP signing, `Spade` key decoding, and `CommonCrypto` ISO-BMFF `cenc` AES-128-CTR decryption for AAC & Lossless FLAC playback.
- Designed modern architectural QR Code Login screen supporting both Qishui Music (`汽水音乐`) and Douyin (`抖音`) scan login, Web/SMS login fallback, and instant Cookie session import.
- Added live song Comments & Replies inspector, Audio Quality selector (`STD` / `HQ` / `SQ+` / `LOSSLESS` / `HI-RES` / `SPATIAL`), Daily Radio, Discover & Top Charts, multi-entity Search, and Floating Desktop Lyrics `NSPanel`.
