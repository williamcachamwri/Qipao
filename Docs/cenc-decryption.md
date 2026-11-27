# Native ISO-BMFF CENC AES-128-CTR Audio Decryption

Qishui Music (`汽水音乐`) delivers encrypted `.m4a` streams (`medium`, `higher`, `highest`, `spatial`, `hi_res` AAC and `lossless` FLAC) protected with ISO/IEC 23001-7 Common Encryption (`cenc`).

## Pipeline (`Packages/QishuiCore/Sources/QishuiCore/Crypto/`)

1. **`SpadeKeyDecoder`**: Decodes Base64 `encrypt_info.spade_a` using Qishui's `DecodeSpadeV1` (`v1` and `app_v2`/`web_v2` bit-popcount XOR/swap) into a 16-byte AES-128 key.
2. **`IsoBmffReader`**: Walks `moov/trak/mdia/minf/stbl` to locate:
   - `stsd/enca` sample entry and `sinf/frma` original codec FourCC (`mp4a` or `fLaC`),
   - `sinf/schi/tenc` per-sample IV size (`8` or `16` bytes),
   - `stsc`, `stsz`, and `stco`/`co64` sample byte offsets inside `mdat`,
   - `senc` per-sample IVs and optional subsample clear/encrypted byte ranges (`flags & 0x02`).
3. **`CencMp4Decryptor` + `AesCtrCryptor`**:
   - Decrypts every audio sample in-place via macOS `CommonCrypto` (`kCCModeCTR`, `kCCModeOptionCTR_BE`).
   - Restores `enca` -> `mp4a` / `fLaC` and rewrites `sinf`, `senc`, `saio`, and `saiz` box headers to `free` so chunk offsets in `stco` remain 100% valid with zero byte shifting.
   - Resulting `.m4a` opens directly in `AVAudioPlayer` with zero FFmpeg subprocesses.
