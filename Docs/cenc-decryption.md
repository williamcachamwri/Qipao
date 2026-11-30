# 原生 ISO-BMFF CENC AES-128-CTR 音视频解密管线

气泡音接收的加密 `.m4a` / `.mp4` 媒体流（涵盖 `medium`、`higher`、`highest`、`spatial`、`hi_res` AAC、`lossless` FLAC 以及加密音乐视频流）采用 ISO/IEC 23001-7 通用加密标准（`cenc`）保护。所有解密均在本地内存中以原生 Swift + `CommonCrypto` 完成，无需调用外部 `ffmpeg` 子进程。

## 解密流水线（`Packages/QipaoCore/Sources/QipaoCore/Crypto/`）

1. **`SpadeKeyDecoder`（密钥解包）**：
   - 解析接口返回的 Base64 `encrypt_info.spade_a` 令牌，通过线程安全静态解码表与位计数（popcount）异或置换算法（兼容 `v1`、`app_v2` 与 `web_v2`）还原出 16 字节 AES-128 原始密钥。
2. **`IsoBmffReader`（容器结构解析与边界校验）**：
   - 遍历 `moov/trak/mdia/minf/stbl`（以及分片流 `moof/traf`）定位：
     - `stsd/enca`（或 `encv`）加密样本描述与 `sinf/frma` 原始编码标识（`mp4a`、`fLaC`、`avc1`、`hvc1`）；
     - `sinf/schi/tenc` 单样本初始化向量（IV）长度（`8` 或 `16` 字节）；
     - `stsc`、`stsz` 与 `stco`/`co64` 在 `mdat` 中的精确样本字节偏移（内置单轨样本数上限校验，拒绝畸形超大分配）；
     - `senc` 逐样本 IV 列表与可选的明文/密文子样本区间（`flags & 0x02`），并在 `senc` 记录数少于样本数时立即报错拦截，避免静默产出损坏音频。
3. **`CencMp4Decryptor` + `AesCtrCryptor`（原位解密与容器头部修复）**：
   - 复用单次 `KeystreamContext`（macOS `CommonCrypto` `kCCModeCTR` + `kCCModeOptionCTR_BE`）对每个加密样本或子样本区间执行零额外堆分配的原位解密，正确处理跨块偏移与 64 位计数器进位。
   - 将加密编码标识 `enca` / `encv` 还原为原始编码标识（如 `mp4a` / `fLaC`），并将 `sinf`、`senc`、`saio`、`saiz` 原子盒头部覆写为等长 `free` 盒，使 `stco` / `co64` 偏移保持 100% 有效而无需移动任何媒体字节。
   - 解密后的媒体数据可直接交由 `AVAudioEngine` / `AVPlayer` 原生硬解与无损采样率匹配播放。
