<div align="center">

<img src="Docs/qipao.png" width="108" height="108" alt="气泡音 (Qipao) 應用程式圖示" />

# 气泡音 · Qipao

**基於 Swift 6 與 Liquid Glass 原生打造的汽水音樂 macOS 用戶端**

[![Release](https://img.shields.io/github/v/release/williamcachamwri/Qipao?label=release&color=111111)](https://github.com/williamcachamwri/Qipao/releases)
[![Platform](https://img.shields.io/badge/platform-macOS%2015.0%2B-111111)](https://github.com/williamcachamwri/Qipao)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Arch](https://img.shields.io/badge/arch-Apple%20Silicon%20(arm64)-111111?logo=apple&logoColor=white)](https://github.com/williamcachamwri/Qipao/releases)
[![CI](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml/badge.svg)](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml)
[![Sparkle](https://img.shields.io/badge/updater-Sparkle%202%20(EdDSA)-111111)](appcast.xml)
[![License](https://img.shields.io/badge/license-GPL--3.0-111111)](LICENSE)

**[简体中文](README.md)** · **繁體中文** · **[English](README.en.md)**

</div>

---

**气泡音**（`气泡音.app` / **Qipao**）是一款採用 **Swift 6**、**AppKit**、**SwiftUI** 與 **Liquid Glass** 流體視覺體系從零建構的純原生 macOS 音樂用戶端。內建基於 `CommonCrypto` 的記憶體級 ISO-BMFF `cenc`（`AES-128-CTR`）即時音視訊解密管線與 `libMetaSecML` 原生簽章橋接，徹底告別 Electron 網頁封裝，帶來瞬時冷啟動、極低背景資源佔用與錄音室級無損聽感。

---

## 介面預覽

| 個性推薦、47 種場景電台與懸浮液態玻璃底欄 | 多維度搜尋、即時聯想、聽歌識曲與 AI 找歌 |
| :---: | :---: |
| ![推薦與聽歌模式](Docs/screenshots/01-home-scenes.png) | ![搜尋與聽歌識曲](Docs/screenshots/02-search-recognize-ai.png) |
| **沉浸播放頁、防重疊熱評氣氛彈幕與逐字 KRC 歌詞** | **純淨全螢幕歌詞舞台與頂部液態玻璃控制列** |
| ![氣氛彈幕播放頁](Docs/screenshots/03-now-playing-danmaku.png) | ![全螢幕歌詞播放頁](Docs/screenshots/04-now-playing-lyrics.png) |
| **內嵌歌曲評論區、表情互動與多圖高畫質燈箱** | **個人主頁、1,500+ 小時同步聽歌時長與外部匯入歌單** |
| ![內嵌歌曲評論區](Docs/screenshots/05-comments-lightbox.png) | ![個人主頁與歌單](Docs/screenshots/06-profile-playlists.png) |

---

## 功能特性一覽

### 原生無損音訊引擎與錄音室級 DSP
- **記憶體級 ISO-BMFF `cenc` 即時解密**：基於 Apple `CommonCrypto` 硬體加速 `AES-128-CTR` 音訊串流與 HTTP Range 影片串流即時解密，搭配原生 `libMetaSecML.dylib`（`X-Helios` / `X-Medusa`）安全簽章與 `Spade` 金鑰解析。
- **無損串流與本機曲庫**：支援 **Hi-Res 錄音室母帶**、**無損 FLAC**、**320k / 256k AAC** 線上播放、離線無損快取下載，以及拖放匯入本機音訊（`MP3`、`FLAC`、`M4A`、`ALAC`、`WAV`、`AIFF`、`OGG`）。
- **Bit-Perfect 原生取樣率直通（`原生取樣率直通`）**：在 `AVAudioEngine` 掛載前預先解析無損音源取樣率與位元深度（`44.1 – 384 kHz` / `16–32 bit`），自動將有線耳機或外接 USB DAC 硬體時脈精準鎖定至音源原生取樣率（或無損整數諧波分頻），徹底消除 macOS 系統重取樣損耗；自動辨識藍牙裝置固定時脈，並在結束應用程式時無感還原初始取樣率。
- **依裝置自動記憶的 10 段參量等化器**：提供 `31 Hz – 16 kHz` 十段倍頻程增益（`±12 dB`）、前置增益、超低頻增強、立體聲聲場擴展、7 款聲學目標曲線（含哈曼曲線），並**依 CoreAudio 輸出裝置（AirPods、揚聲器、外接 DAC）自動切換專屬設定**。
- **即時 K歌伴奏模式（`K歌 · 伴奏消原唱`）**：二階巴特沃斯低通/高通保真護航（完整保留 `150 Hz` 以下鼓點貝斯與 `7.5 kHz` 以上空氣泛音），支援 `0%` 純伴奏至 `100%` 導唱平滑調節。
- **無縫銜接與專業播控**：雙引擎等功率無縫淡入淡出切歌（`關閉 / 2s / 4s / 6s / 8s`）、即時取樣響度均衡（Sound Check）、保調倍速播放（`0.75× – 2.0×`）、30 秒精華試聽、汽水官方全景聲 / 音效預設及輸出裝置一鍵切換。

### 音樂探索、聽歌識曲與 AI 編曲找歌
- **47 種場景與心情電台（`聽歌模式`）**：涵蓋熟悉模式、新鮮模式、深夜 EMO、DJ 模式、動感健身、Chill 放鬆、小酒館、夜晚等全部官方場景電台。
- **副歌巡航模式（`副歌`）**：一鍵跳至目前歌曲高潮段落（`chorus_v2`），或開啟副歌連播巡航模式快速試聽海量好歌。
- **原生聽歌識曲（`聽歌識曲`）**：深度整合 Apple `ShazamKit` + `ScreenCaptureKit`，無需外放即可直接辨識電腦正在播放的系統音訊（抖音、瀏覽器、影片背景音樂）或環境麥克風音樂，數秒內比對曲庫無損音源。
- **AI 找歌助手（`AI 找歌`）**：輸入任意心情、場景、流派、年代或 BPM 靈感詞，即時甄選產生可播放的專屬歌單並支援一鍵存為雲端歌單。
- **發現頁與 16:9 劇院級 MV**：支援歌單廣場分類瀏覽、每週熱歌榜、歌手聽歌成就與歌手電台，以及原生比例置中算繪的高畫質 MV 影片串流。

### 沉浸播放舞台、黑膠唱機與全場景歌詞
- **多源逐字卡拉 OK 歌詞**：優先採用汽水音樂官方逐字 `KRC` 歌詞與雙語譯文，缺失時自動回退比對 `AMLL TTML`、網易雲 `YRC`、QQ 音樂 `QRC` 與 `LRCLIB`，支援設定頁 `16–44pt` 字級調節與 `±5.0s` 時間軸微調。
- **Dock 內嵌迷你播放器（`Dock 內嵌播放器`）**：在 macOS Dock 內原生預留專屬槽位並無痕隱藏底部執行圓點，全面適配多顯示器、底部與左右側欄及全尺寸縮放，透過 `AXUIElement` 像素級即時跟隨 Dock 放大、位移與自動隱藏；提供**緊湊**、**標準**與**寬敞**三檔漸進式佈局及光學折射懸停與切歌動效，關閉或結束應用程式時自動收攏槽位並無損還原應用圖示。
- **桌面懸浮歌詞與選單列歌詞**：支援跨全螢幕空間的置頂卡拉 OK 懸浮窗（支援滑鼠點擊穿透鎖定），以及頂部 macOS 狀態列即時歌詞與迷你播放器彈窗。
- **180g 實體微紋黑膠唱機**：33⅓ RPM 高精度動態光影唱片轉盤與三維 S 型金屬萬向節循跡唱臂，隨時一鍵切換經典高畫質方形封面。
- **零碰撞熱評氣氛彈幕（`氣氛彈幕`）**：精確計算每條膠囊像素寬度與軌道累積間距，杜絕彈幕重疊；支援滑鼠懸停駐留與一鍵按讚。
- **歌詞海報工坊（`歌詞海報`）**：提供 Apple Music Story 同款 `@3x` 高斯色彩萃取毛玻璃卡片與瑞士極簡畫報版式（`1:1`、`4:5`、`9:16`），支援雙語譯文、時間軸印記與分享 QR Code。

### 互動社群、外部歌單遷移與個人聽歌檔案
- **外部平台歌單無縫匯入**：支援貼上 **Spotify**、**Apple Music**、**網易雲音樂**、**QQ 音樂** 公開歌單連結或 `歌名 - 歌手` 文字清單，自動比對曲庫並建立汽水雲端歌單。
- **全量內嵌歌曲評論與多圖燈箱**：自動串流載入全部熱評與最新評論（無需繁瑣點擊載入更多），完整內建抖音 + 汽水全套表情包、支援傳送附圖評論（`scene=1`）及多圖縮放旋轉預覽燈箱。
- **好友「一起聽」與口令解析**：支援建立即時時間戳記對齊的同步聽歌房間，以及啟動時自動辨識剪貼簿中的汽水/抖音分享口令（`⌘U`）。
- **個人主頁與極簡聽歌檔案（`聽歌報告`）**：支援汽水音樂或抖音掃碼登入、同步手機端 `1,500+` 小時真實累計聽歌時長、抖音收藏/關注/粉絲雙場景互通、隱私與黑名單管理，以及無 AI 廉價卡片感的黑白瑞士排版 24 小時聲波聽歌報告（支援匯出 `@3x` 高畫質長圖）。
- **三語即時熱切換與原生 Sparkle 2 自動更新**：支援**简体中文**、**繁體中文**、**English** 介面與系統選單列即時無縫切換（應用程式套件名稱始終保持原生 **`气泡音.app`**），並整合官方 **Sparkle 2.10**（`EdDSA` 簽章驗證 + 固定程式碼簽章憑證無損保留系統隱私權限）一鍵下載安裝並重啟升級。

---

## 鍵盤快速鍵

### 應用程式內快速鍵

| 功能操作 | 快速鍵 |
| :--- | :--- |
| 播放 / 暫停 | `Space` |
| 上一首 / 下一首 | `⌘←` / `⌘→` |
| 隨機播放 / 切換循環模式 | `⌘⌥S` / `⌘⌥R` |
| 跳至副歌高潮段落（`副歌`） | `⌘⌥G` |
| 開啟 / 關閉 K歌伴奏模式 | `⌘⌥V` |
| 喜歡 / 取消喜歡目前歌曲 | `⌘L` |
| 展開或收起 歌詞 / 評論 / 播放佇列 側欄 | `⌘⇧L` / `⌘⇧K` / `⌘⇧Q` |
| 開啟關閉桌面歌詞 / 鎖定滑鼠穿透 | `⌘⇧D` / `⌘⌥L` |
| 開啟 / 關閉 Dock 內嵌迷你播放器 | `⌘⌥⇧D` |
| 搜尋 / 推薦 / 發現 | `⌘F` / `⌘1` / `⌘2` |
| 我喜歡的音樂 / 歌單 / 個人主頁 | `⌘3` / `⌘4` / `⌘0` |
| 匯入本機音訊檔案 | `⌘I` |
| 打開汽水或抖音分享口令 / 連結 | `⌘U` |
| 打開聽歌識曲 | `⌘⇧R` |
| 頁面返回 / 離開全螢幕播放層 | `⌘[` / `Esc` |
| 打開設定 | `⌘,` |

### 系統級全域媒體快速鍵（可在「設定 → 快速鍵」自訂錄製）

| 全域操作（背景工作或其他應用程式全螢幕時均可觸發） | 預設組合鍵 |
| :--- | :--- |
| 播放 / 暫停 | `⌃⌥Space` |
| 下一首 / 上一首 | `⌃⌥→` / `⌃⌥←` |
| 喜歡 / 取消喜歡目前歌曲 | `⌃⌥L` |
| 打開 / 關閉桌面懸浮歌詞 | `⌃⌥D` |
| 跳至副歌高潮段落 | `⌃⌥C` |
| 打開 / 關閉頂部選單列歌詞 | `⌃⌥M` |

---

## 安裝與建置

### 下載安裝套件
1. 前往 [**GitHub Releases**](https://github.com/williamcachamwri/Qipao/releases) 下載最新版本的 **`气泡音`** 安裝套件（`.dmg` 或 `.zip`）。
2. 將 **`气泡音.app`** 拖入 `/Applications`（應用程式）資料夾。
3. 由於本專案採用開源免憑證（Ad-Hoc）簽章散佈，首次開啟前請在終端機執行一次以下指令解除 Gatekeeper 隔離標記：

```bash
xattr -cr "/Applications/气泡音.app"
open "/Applications/气泡音.app"
```

### 免憑證 Sparkle Appcast 更新機制
`气泡音` 透過 [`appcast.xml`](appcast.xml)（`SUFeedURL`）與 GitHub Releases 提供免 Apple Developer ID 憑證的輕量級版本偵測。你可隨時點擊左上角選單 **`气泡音 → 檢查更新…`** 或在 **`設定 → 關於`** 中查看並一鍵取得最新版本。

### 從原始碼編譯

環境需求：**macOS 15.0+**、**Xcode 16.2+**（Swift 6），以及 [`xcodegen`](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

```bash
git clone https://github.com/williamcachamwri/Qipao.git
cd Qipao

# 執行全部 Swift Testing 與 XCTest 單元測試
make test

# 編譯 Release 版本並安裝至 /Applications/气泡音.app
make install
```

### 版本號升級與產生 Appcast

```bash
# 升級修訂號 (0.1.0 -> 0.1.1)、次版本號 (minor)、主版本號 (major) 或指定版本號
make bump VERSION=0.1.1

# 依據打包產物重新產生免憑證 Sparkle appcast.xml
./Scripts/generate-appcast.sh 0.1.1 9000101 dist/Qipao-0.1.1-macos-arm64.zip
```

---

## 參與貢獻

歡迎提交 Issue、功能建議與 Pull Request！在開始前請閱讀 [**CONTRIBUTING.md**](CONTRIBUTING.md)，瞭解專案的 Conventional Commits 提交規範、XcodeGen 工作流與程式碼設計準則。

## 貢獻者

- [@williamcachamwri](https://github.com/williamcachamwri)

## 開源授權

本專案基於 [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE) 授權條款開源。  
Copyright © 2026 Le Vinh Khang ([@williamcachamwri](https://github.com/williamcachamwri)).
