<div align="center">

<img src="Docs/qipao.png" width="108" height="108" alt="气泡音 (Qipao) 应用图标" />

# 气泡音 · Qipao

**基于 Swift 6 与 Liquid Glass 原生打造的汽水音乐 macOS 客户端**

[![Release](https://img.shields.io/github/v/release/williamcachamwri/Qipao?label=release&color=111111)](https://github.com/williamcachamwri/Qipao/releases)
[![Platform](https://img.shields.io/badge/platform-macOS%2015.0%2B-111111)](https://github.com/williamcachamwri/Qipao)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Arch](https://img.shields.io/badge/arch-Apple%20Silicon%20(arm64)-111111?logo=apple&logoColor=white)](https://github.com/williamcachamwri/Qipao/releases)
[![CI](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml/badge.svg)](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml)
[![Sparkle](https://img.shields.io/badge/updater-Sparkle%202%20(EdDSA)-111111)](appcast.xml)
[![License](https://img.shields.io/badge/license-GPL--3.0-111111)](LICENSE)

**简体中文** · **[繁體中文](README.zh-TW.md)** · **[English](README.en.md)**

</div>

---

**气泡音**（`气泡音.app` / **Qipao**）是一款采用 **Swift 6**、**AppKit**、**SwiftUI** 与 **Liquid Glass** 流体视觉体系从零构建的纯原生 macOS 音乐客户端。内置基于 `CommonCrypto` 的内存级 ISO-BMFF `cenc`（`AES-128-CTR`）实时音视频解密管线与 `libMetaSecML` 原生签名桥接，彻底告别 Electron 网页套壳，带来瞬时冷启动、极低后台占用与录音室级无损听感。

---

## 界面预览

| 个性推荐、47 种场景电台与悬浮液态玻璃底栏 | 多维度搜索、实时联想、听歌识曲与 AI 找歌 |
| :---: | :---: |
| ![推荐与听歌模式](Docs/screenshots/01-home-scenes.png) | ![搜索与听歌识曲](Docs/screenshots/02-search-recognize-ai.png) |
| **沉浸播放页、防重叠热评气氛弹幕与逐字 KRC 歌词** | **纯净全屏歌词舞台与顶部液态玻璃控制栏** |
| ![气氛弹幕播放页](Docs/screenshots/03-now-playing-danmaku.png) | ![全屏歌词播放页](Docs/screenshots/04-now-playing-lyrics.png) |
| **内嵌歌曲评论区、表情互动与多图高清灯箱** | **个人主页、1,500+ 小时同步听歌时长与外部导入歌单** |
| ![内嵌歌曲评论区](Docs/screenshots/05-comments-lightbox.png) | ![个人主页与歌单](Docs/screenshots/06-profile-playlists.png) |

---

## 功能特性一览

### 原生无损音频引擎与录音室级 DSP
- **内存级 ISO-BMFF `cenc` 实时解密**：基于 Apple `CommonCrypto` 硬件加速 `AES-128-CTR` 音频流与 HTTP Range 视频流实时解密，配合原生 `libMetaSecML.dylib`（`X-Helios` / `X-Medusa`）安全签名与 `Spade` 密钥解析。
- **无损串流与本地曲库**：支持 **Hi-Res 录音室母带**、**无损 FLAC**、**320k / 256k AAC** 在线播放、离线无损缓存下载，以及拖拽导入本机音频（`MP3`、`FLAC`、`M4A`、`ALAC`、`WAV`、`AIFF`、`OGG`）。
- **Bit-Perfect 原生采样率直通（`原生采样率直通`）**：在 `AVAudioEngine` 挂载前预解析无损音源采样率与位深（`44.1 – 384 kHz` / `16–32 bit`），自动将有线耳机或外置 USB DAC 硬件时钟精准锁定至音源原生采样率（或无损整数谐波分频），彻底消除 macOS 系统重采样损耗；自动识别蓝牙设备固定时钟，并在退出应用时无感还原初始采样率。
- **按设备自动记忆的 10 段参量均衡器**：提供 `31 Hz – 16 kHz` 十段倍频程增益（`±12 dB`）、前置增益、超低频增强、立体声声场扩展、7 款声学目标曲线（含哈曼曲线），并**按 CoreAudio 输出设备（AirPods、扬声器、外置 DAC）自动切换专属配置**。
- **实时 K歌伴奏模式（`K歌 · 伴奏消原唱`）**：二阶巴特沃斯低通/高通保真护航（完整保留 `150 Hz` 以下鼓点贝斯与 `7.5 kHz` 以上空气泛音），支持 `0%` 纯伴奏至 `100%` 导唱平滑调节。
- **无缝衔接与专业播控**：双引擎等功率无缝淡入淡出切歌（`关闭 / 2s / 4s / 6s / 8s`）、实时采样响度均衡（Sound Check）、保调倍速播放（`0.75× – 2.0×`）、30 秒精华试听、汽水官方全景声 / 音效预设及输出设备一键切换。

### 音乐探索、听歌识曲与 AI 编曲找歌
- **47 种场景与心情电台（`听歌模式`）**：涵盖熟悉模式、新鲜模式、深夜 EMO、DJ 模式、动感健身、Chill 放松、小酒馆、夜晚等全部官方场景电台。
- **副歌巡航模式（`副歌`）**：一键跳至当前歌曲高潮段落（`chorus_v2`），或开启副歌连播巡航模式快速试听海量好歌。
- **原生听歌识曲（`听歌识曲`）**：深度集成 Apple `ShazamKit` + `ScreenCaptureKit`，无需外放即可直接识别电脑正在播放的系统音频（抖音、浏览器、视频背景音乐）或环境麦克风音乐，数秒内匹配曲库无损音源。
- **AI 找歌助手（`AI 找歌`）**：输入任意心情、场景、流派、年代或 BPM 灵感词，即时甄选生成可播放的专属歌单并支持一键存为云端歌单。
- **发现页与 16:9 影院级 MV**：支持歌单广场分类浏览、每周热歌榜、歌手听歌成就与歌手电台，以及原生比例居中渲染的高清 MV 视频流。

### 沉浸播放舞台、黑胶唱机与全场景歌词
- **多源逐字卡拉 OK 歌词**：优先采用汽水音乐官方逐字 `KRC` 歌词与双语译文，缺失时自动回退匹配 `AMLL TTML`、网易云 `YRC`、QQ 音乐 `QRC` 与 `LRCLIB`，支持设置页 `16–44pt` 字号调节与 `±5.0s` 时间轴微调。
- **程序坞内嵌迷你播放器（`程序坞内嵌播放器`）**：在 macOS 程序坞（Dock）内原生预留专属槽位并无痕隐藏底部运行圆点，全面适配多显示器、底部与左右侧栏及全尺寸缩放，通过 `AXUIElement` 像素级实时跟随程序坞放大、位移与自动隐藏；提供**紧凑**、**标准**与**宽敞**三档渐进式布局及光学折射悬停与切歌动效，关闭或退出应用时自动收拢槽位并无损还原应用图标。
- **桌面悬浮歌词与菜单栏歌词**：支持跨全屏空间的置顶卡拉 OK 悬浮窗（支持鼠标点击穿透锁定），以及顶部 macOS 状态栏实时歌词与迷你播放器弹窗。
- **180g 物理微纹黑胶唱机**：33⅓ RPM 高精度动态光影唱片转盘与三维 S 型金属万向节循迹唱臂，随时一键切换经典高清方形封面。
- **零碰撞热评气氛弹幕（`气氛弹幕`）**：精确计算每条胶囊像素宽度与轨道累积间距，杜绝弹幕重叠；支持鼠标悬停驻留与一键红心点赞。
- **歌词海报工坊（`歌词海报`）**：提供 Apple Music Story 同款 `@3x` 高斯色彩萃取毛玻璃卡片与瑞士极简画报版式（`1:1`、`4:5`、`9:16`），支持双语译文、时间轴印记与分享二维码。

### 互动社区、外部歌单迁移与个人听歌档案
- **外部平台歌单无缝导入**：支持粘贴 **Spotify**、**Apple Music**、**网易云音乐**、**QQ 音乐** 公开歌单链接或 `歌名 - 歌手` 文本列表，自动匹配曲库并生成汽水云端歌单。
- **全量内嵌歌曲评论与多图灯箱**：自动流式加载全部热评与最新评论（无需繁琐点击加载更多），完整内置抖音 + 汽水全套表情包、支持发送带图评论（`scene=1`）及多图缩放旋转预览灯箱。
- **好友「一起听」与口令解析**：支持创建实时时间戳对齐的同步听歌房间，以及启动时自动识别剪贴板中的汽水/抖音分享口令（`⌘U`）。
- **个人主页与极简听歌档案（`听歌报告`）**：支持汽水音乐或抖音扫码登录、同步手机端 `1,500+` 小时真实累计听歌时长、抖音收藏/关注/粉丝双场景互通、隐私与黑名单管理，以及无 AI 廉价卡片感的黑白瑞士排版 24 小时声波听歌报告（支持导出 `@3x` 高清长图）。
- **三语实时热切换与原生 Sparkle 2 自动更新**：支持**简体中文**、**繁體中文**、**English** 界面与系统菜单栏实时无缝切换（应用包名始终保持原生 **`气泡音.app`**），并集成官方 **Sparkle 2.10**（`EdDSA` 签名校验 + 固定代码签名证书无损保留系统隐私权限）一键下载安装并重启升级。

---

## 键盘快捷键

### 应用内快捷键

| 功能操作 | 快捷键 |
| :--- | :--- |
| 播放 / 暂停 | `Space` |
| 上一首 / 下一首 | `⌘←` / `⌘→` |
| 随机播放 / 切换循环模式 | `⌘⌥S` / `⌘⌥R` |
| 跳至副歌高潮段落（`副歌`） | `⌘⌥G` |
| 开启 / 关闭 K歌伴奏模式 | `⌘⌥V` |
| 喜欢 / 取消喜欢当前歌曲 | `⌘L` |
| 展开或收起 歌词 / 评论 / 播放队列 侧栏 | `⌘⇧L` / `⌘⇧K` / `⌘⇧Q` |
| 开启关闭桌面歌词 / 锁定鼠标穿透 | `⌘⇧D` / `⌘⌥L` |
| 开启 / 关闭程序坞内嵌迷你播放器 | `⌘⌥⇧D` |
| 搜索 / 推荐 / 发现 | `⌘F` / `⌘1` / `⌘2` |
| 我喜欢的音乐 / 歌单 / 个人主页 | `⌘3` / `⌘4` / `⌘0` |
| 导入本地音频文件 | `⌘I` |
| 打开汽水或抖音分享口令 / 链接 | `⌘U` |
| 打开听歌识曲 | `⌘⇧R` |
| 页面返回 / 退出全屏播放层 | `⌘[` / `Esc` |
| 打开设置 | `⌘,` |

### 系统级全局媒体快捷键（可在「设置 → 快捷键」自定义录制）

| 全局操作（后台工作或其他应用全屏时均可触发） | 默认组合键 |
| :--- | :--- |
| 播放 / 暂停 | `⌃⌥Space` |
| 下一首 / 上一首 | `⌃⌥→` / `⌃⌥←` |
| 喜欢 / 取消喜欢当前歌曲 | `⌃⌥L` |
| 打开 / 关闭桌面悬浮歌词 | `⌃⌥D` |
| 跳至副歌高潮段落 | `⌃⌥C` |
| 打开 / 关闭顶部菜单栏歌词 | `⌃⌥M` |

---

## 安装与构建

### 下载安装包
1. 前往 [**GitHub Releases**](https://github.com/williamcachamwri/Qipao/releases) 下载最新版本的 **`气泡音`** 安装包（`.dmg` 或 `.zip`）。
2. 将 **`气泡音.app`** 拖入 `/Applications`（应用程序）文件夹。
3. 由于本项目采用开源无证书（Ad-Hoc）签名分发，首次打开前请在终端执行一次以下命令解除 Gatekeeper 隔离标记：

```bash
xattr -cr "/Applications/气泡音.app"
open "/Applications/气泡音.app"
```

### 无证书 Sparkle Appcast 更新机制
`气泡音` 通过 [`appcast.xml`](appcast.xml)（`SUFeedURL`）与 GitHub Releases 提供免 Apple Developer ID 证书的轻量级版本检测。你可随时点击左上角菜单 **`气泡音 → 检查更新…`** 或在 **`设置 → 关于`** 中查看并一键获取最新版本。

### 从源码编译

环境要求：**macOS 15.0+**、**Xcode 16.2+**（Swift 6），以及 [`xcodegen`](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

```bash
git clone https://github.com/williamcachamwri/Qipao.git
cd Qipao

# 运行全部 Swift Testing 与 XCTest 单元测试
make test

# 编译 Release 版本并安装至 /Applications/气泡音.app
make install
```

### 版本号升级与生成 Appcast

```bash
# 升级补丁号 (0.1.0 -> 0.1.1)、次版本号 (minor)、主版本号 (major) 或指定版本号
make bump VERSION=0.1.1

# 根据打包产物重新生成无证书 Sparkle appcast.xml
./Scripts/generate-appcast.sh 0.1.1 9000101 dist/Qipao-0.1.1-macos-arm64.zip
```

---

## 项目架构

```text
Qipao/
├── Mac/                        # AppKit + SwiftUI Liquid Glass 桌面主界面、播放舞台、音频工坊与设置
├── Shared/                     # AppVersion (90XXYYZZ)、无证书 Sparkle Appcast 更新服务与公共标识视图
├── Packages/
│   ├── QipaoCore/             # 汽水 API 客户端、扫码鉴权、CENC AES-128-CTR 解密、10 段 EQ 与 K歌 DSP
│   ├── QipaoLyrics/             # 多源逐字 KRC / TTML / YRC / QRC / LRCLIB 歌词解析与时间轴同步
│   ├── QipaoLyricsDesktop/      # NSPanel 跨空间鼠标穿透桌面悬浮卡拉 OK 歌词
│   ├── TelegramDesignSystem/   # 流体动画曲线、色彩令牌与液态玻璃材质修饰器
│   └── Support/                # 简 / 繁 / 英三语实时热切换本地化引擎
├── Frameworks/                 # 原生 arm64 libMetaSecML.dylib 安全签名动态库桥接
├── Scripts/                    # SemVer 版本号自增脚本与无证书 Sparkle appcast 生成器
└── appcast.xml                 # Sparkle 2.0 无证书版本发布订阅源
```

---

## 参与贡献

欢迎提交 Issue、功能建议与 Pull Request！在开始前请阅读 [**CONTRIBUTING.md**](CONTRIBUTING.md)，了解项目的 Conventional Commits 提交规范、XcodeGen 工作流与代码设计准则。

## 贡献者

- [@williamcachamwri](https://github.com/williamcachamwri)

## 开源许可

本项目基于 [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE) 协议开源。  
Copyright © 2026 Le Vinh Khang ([@williamcachamwri](https://github.com/williamcachamwri)).
