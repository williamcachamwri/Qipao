<div align="center">

<img src="Docs/qipao-rounded.png" width="108" height="108" style="border-radius: 24px;" alt="气泡音 (Qipao) 应用图标" />

# 气泡音 · Qipao

**基于 Swift 6 与 Liquid Glass 原生打造的汽水音乐 macOS 客户端**

[![Release](https://img.shields.io/github/v/release/williamcachamwri/Qipao?label=release&color=111111)](https://github.com/williamcachamwri/Qipao/releases)
[![Platform](https://img.shields.io/badge/platform-macOS%2015.0%2B-111111)](https://github.com/williamcachamwri/Qipao)
[![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Arch](https://img.shields.io/badge/arch-arm64%20%7C%20x86__64-111111?logo=apple&logoColor=white)](https://github.com/williamcachamwri/Qipao/releases)
[![CI](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml/badge.svg)](https://github.com/williamcachamwri/Qipao/actions/workflows/ci.yml)
[![Sparkle](https://img.shields.io/badge/updater-Sparkle%202%20(EdDSA)-111111)](appcast.xml)
[![License](https://img.shields.io/badge/license-GPL--3.0-111111)](LICENSE)

**简体中文** · **[繁體中文](README.zh-TW.md)** · **[English](README.en.md)**

</div>

---

**气泡音**（`气泡音.app` / **Qipao**）是一款采用 **Swift 6**、**AppKit**、**SwiftUI** 与 **Liquid Glass** 流体视觉体系从零构建的纯原生 macOS 音乐客户端。内置基于 `CommonCrypto` 的内存级 ISO-BMFF `cenc`（`AES-128-CTR`）实时音视频解密管线、`libMetaSecML` 原生签名桥接与 `120Hz VSync` 单通道逐字歌词渲染引擎，针对 8GB 内存 Apple Silicon 机型深度调优，彻底告别 Electron 网页套壳，带来瞬时冷启动、超低常驻内存与录音室级无损听感。

---

## 界面预览

| 个性推荐、47 种场景电台与悬浮液态玻璃侧边栏 | 歌手艺术主页、双栏热门单曲与全量专辑书架 |
| :---: | :---: |
| ![推荐与听歌模式](Docs/screenshots/01-home-scenes.png) | ![歌手艺术主页](Docs/screenshots/02-artist-profile.png) |
| **云端歌单详情、胶囊实时检索与拖拽重排曲序** | **「听抖音」同心液态玻璃剧场、闭屏纯听与同步片单** |
| ![云端歌单详情](Docs/screenshots/03-playlist-detail.png) | ![听抖音剧场](Docs/screenshots/04-listen-douyin.png) |
| **汽水 AI 创作工坊、听歌识曲与 AI 找歌** | **多彩流体封面背景、120Hz 逐字注音歌词与气氛弹幕** |
| ![汽水 AI 创作工坊与搜索](Docs/screenshots/05-search-recognize-ai.png) | ![沉浸流体播放页与逐字歌词](Docs/screenshots/06-now-playing-danmaku.png) |
| **全量内嵌歌曲评论抽屉、表情互动与高清配图** | **个人主页、1,550+ 小时听歌档案与 AI 原创作品集** |
| ![内嵌歌曲评论区](Docs/screenshots/07-comments-audio-studio.png) | ![个人主页与歌单](Docs/screenshots/08-profile-playlists.png) |

---

## 功能特性一览

### 原生 Liquid Glass 桌面架构与 Apple Silicon 极致性能
- **全场景悬浮液态玻璃界面**：悬浮圆角玻璃侧边栏集成账号状态卡、汽水官方 SVG 会员铭牌、丝滑胶囊选中态，以及内置缩略图与实时播放声波的 **`创建的歌单`**（支持 `+` 一键新建或导入外部歌单）与 **`收藏的歌单`** 分区；搭配底部悬浮液态玻璃迷你播控条与深浅色自适应高对比单色强调体系。
- **杂志级歌手、专辑与歌单详情**：`192pt` 圆形歌手艺术肖像、双栏 **`热门单曲`** 矩阵与可展开全量专辑书架；歌单与专辑详情页内置顶栏胶囊实时筛选框（`搜索歌单内歌曲`），并支持云端歌单直接拖拽调整曲序。
- **8GB 内存 Apple Silicon 专项调优**：采用 `ImageIO` 硬件级纹理解码下采样与单飞请求合并、监听系统内存压力自动释放图像缓存、离屏光栅化多彩流体背景（降低 `96.8%` GPU 像素填充开销）、SQLite `WAL` 持久化预编译语句及播放进度高频状态叶节点隔离，日常播放常驻物理内存低至 `~95–260 MB`，主线程播放开销低于 `0.5%`。

### 原生无损音频引擎与录音室级 DSP
- **内存级 ISO-BMFF `cenc` 实时解密**：基于 Apple `CommonCrypto` 硬件加速 `AES-128-CTR` 音频流与 HTTP Range 视频流实时解密，配合原生 `libMetaSecML.dylib`（`X-Helios` / `X-Medusa`）安全签名与 `Spade` 密钥解析。
- **无损串流与本地曲库**：支持 **Hi-Res 录音室母带**、**无损 FLAC**、**320k / 256k AAC** 在线播放、离线无损缓存下载，以及拖拽导入本机音频（`MP3`、`FLAC`、`M4A`、`ALAC`、`WAV`、`AIFF`、`OGG`）。
- **Bit-Perfect 原生采样率直通（`原生采样率直通`）**：在 `AVAudioEngine` 挂载前预解析无损音源采样率与位深（`44.1 – 384 kHz` / `16–32 bit`），自动将有线耳机或外置 USB DAC 硬件时钟精准锁定至音源原生采样率（或无损整数谐波分频），彻底消除 macOS 系统重采样损耗；自动识别蓝牙设备固定时钟，并在退出应用时无感还原初始采样率。
- **按设备自动记忆的 10 段参量均衡器**：提供 `31 Hz – 16 kHz` 十段倍频程增益（`±12 dB`）、前置增益、超低频增强、立体声声场扩展、7 款声学目标曲线（含哈曼曲线），并**按 CoreAudio 输出设备（AirPods、扬声器、外置 DAC）自动切换专属配置**。
- **实时 K歌伴奏模式（`K歌 · 伴奏消原唱`）**：二阶巴特沃斯低通/高通保真护航（完整保留 `150 Hz` 以下鼓点贝斯与 `7.5 kHz` 以上空气泛音），支持 `0%` 纯伴奏至 `100%` 导唱平滑调节。
- **无缝衔接与专业播控**：双引擎等功率无缝淡入淡出切歌（`关闭 / 2s / 4s / 6s / 8s`）、实时采样响度均衡（Sound Check）、保调倍速播放（`0.75× – 2.0×`）、30 秒精华试听、汽水官方**全景声** / 音效预设及输出设备一键切换。

### 音乐探索、「听抖音」、听歌识曲与汽水 AI 创作工坊
- **「听抖音」音视频剧场（`⌘5`）**：同心圆角液态玻璃双栏剧场与实时封面呼吸光晕，支持**高清视频画面**与 **33⅓ RPM 黑胶「闭屏纯听」** 一键无感切换、长视频合集多集选集抽屉、倍速记忆，以及抖音 **我喜欢的 / 我收藏的 / 历史播放** 片单实时互通。
- **汽水 AI 创作工坊（`⌘⇧G`）**：支持 **灵感创作**（一句话描述场景情绪自动写词谱曲）与 **自定义写词** 双模式，自由选择流行、DJ、电子乐、嘻哈、R&B、国风、K-pop 曲风及男/女人声，云端生成完整人声单曲并与汽水音乐手机 App 实时双向同步。
- **47 种场景与心情电台（`听歌模式`）**：涵盖熟悉模式、新鲜模式、深夜 EMO、DJ 模式、动感健身、Chill 放松、小酒馆、夜晚等全部官方场景电台。
- **副歌巡航模式（`副歌`）**：一键跳至当前歌曲高潮段落（`chorus_v2`），或开启副歌连播巡航模式快速试听海量好歌。
- **原生听歌识曲（`听歌识曲`）**：深度集成 Apple `ShazamKit` + `ScreenCaptureKit`，无需外放即可直接识别电脑正在播放的系统音频（抖音、浏览器、视频背景音乐）或环境麦克风音乐，数秒内匹配曲库无损音源。
- **AI 找歌助手（`AI 找歌`）与发现页**：输入任意心情、流派、年代或 BPM 灵感词即时生成专属歌单；支持歌单广场分类浏览、每周热歌榜、歌手电台及原生 `16:9` 影院级 MV。

### 多彩流体播放舞台、120Hz 逐字歌词与程序坞内嵌播放器
- **多彩封面流体网格背景**：实时萃取当前专辑封面 6 组感知主色，驱动全屏播放舞台柔光流体渐变随封面意境自然流转。
- **120Hz VSync 单通道逐字注音歌词引擎**：基于行级单次图层裁切合成彻底消除逐字符离屏模糊开销，结合光学字宽时值插值、锁相音频时钟及**汉语拼音 / 日语罗马音智能注音**；优先采用汽水官方逐字 `KRC` 歌词与双语译文，自动回退匹配 `AMLL TTML`、网易云 `YRC`、QQ 音乐 `QRC` 与 `LRCLIB`，支持 `60 / 120 FPS` 刷新率、`16–44pt` 字号与 `±5.0s` 时间轴微调。
- **程序坞内嵌迷你播放器（`程序坞内嵌播放器`）**：在 macOS 程序坞（Dock）内原生预留专属槽位并无痕隐藏底部运行圆点，全面适配多显示器、底部与左右侧栏及全尺寸缩放，通过 `AXUIElement` 像素级实时跟随程序坞放大、位移与自动隐藏；提供**紧凑**、**标准**与**宽敞**三档渐进式布局，退出应用时自动收拢槽位并无损还原应用图标。
- **桌面悬浮歌词与菜单栏歌词**：支持跨全屏空间的置顶 `120Hz` 卡拉 OK 悬浮窗（支持鼠标点击穿透锁定），以及顶部 macOS 状态栏实时歌词与迷你播放器弹窗。
- **180g 物理微纹黑胶唱机、零碰撞气氛弹幕与歌词海报工坊**：33⅓ RPM 高精度唱片转盘与金属万向节唱臂一键切换方形封面；像素级多轨道防重叠热评弹幕支持悬停驻留与一键点赞；内置 `@3x` 高清毛玻璃与瑞士极简画报歌词海报导出（`1:1`、`4:5`、`9:16`）。

### 互动社区、外部歌单迁移与个人听歌档案
- **外部平台歌单无缝导入**：支持粘贴 **Spotify**、**Apple Music**、**网易云音乐**、**QQ 音乐** 公开歌单链接或 `歌名 - 歌手` 文本列表，自动匹配曲库并生成汽水云端歌单。
- **全量内嵌歌曲评论与多图灯箱**：自动流式加载全部热评与最新评论，完整内置抖音 + 汽水全套表情包、支持发送带图评论（`scene=1`）及多图缩放旋转预览灯箱。
- **好友「一起听」与口令解析**：支持创建实时时间戳对齐的同步听歌房间，以及自动识别剪贴板中的汽水/抖音歌曲、歌单、专辑、歌手分享口令（`⌘U`）。
- **个人主页与极简听歌档案（`听歌报告`）**：支持汽水音乐或抖音扫码登录、同步手机端 `1,550+` 小时真实累计听歌时长、AI 原创作品集、抖音收藏/关注/粉丝互通，以及黑白瑞士排版 24 小时声波听歌报告（支持导出 `@3x` 高清长图）。
- **三语实时热切换与原生 Sparkle 2 自动更新**：支持**简体中文**、**繁體中文**、**English** 界面与系统菜单栏实时无缝切换（应用包名始终保持原生 **`气泡音.app`**），并集成官方 **Sparkle 2.10**（`EdDSA` 签名校验 + 固定代码签名证书无损保留系统隐私权限）一键升级。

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
| 我喜欢的音乐 / 漫游 / 听抖音 / 个人主页 | `⌘3` / `⌘4` / `⌘5` / `⌘0` |
| 打开汽水 AI 创作工坊 / 听歌识曲 | `⌘⇧G` / `⌘⇧R` |
| 导入本地音频文件 | `⌘I` |
| 打开汽水或抖音分享口令 / 链接 | `⌘U` |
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
1. 前往 [**GitHub Releases**](https://github.com/williamcachamwri/Qipao/releases) 下载对应芯片架构的最新版本 **`气泡音`** 安装包（Apple Silicon 选 `macos-arm64`，Intel 芯片选 `macos-x86_64`，提供 `.dmg` 或 `.zip`）。
2. 将 **`气泡音.app`** 拖入 `/Applications`（应用程序）文件夹。
3. 由于本项目采用开源无证书（Ad-Hoc）签名分发，首次打开前请在终端执行一次以下命令解除 Gatekeeper 隔离标记：

```bash
xattr -cr "/Applications/气泡音.app"
open "/Applications/气泡音.app"
```

### Sparkle 2 自动更新机制
`气泡音` 通过 [`appcast.xml`](appcast.xml)（`SUFeedURL`）与 GitHub Releases 提供基于 `EdDSA` 公钥校验的自动版本检测。你可随时点击左上角菜单 **`气泡音 → 检查更新…`** 或在 **`设置 → 关于`** 中查看并一键获取最新版本。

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
# 升级补丁号 (patch)、次版本号 (minor)、主版本号 (major) 或指定版本号
make bump VERSION=0.2.5

# 分别构建 Apple Silicon (arm64) 与 Intel (x86_64) 独立安装包
make release

# 根据打包产物生成带 EdDSA 签名的 Sparkle appcast.xml
./Scripts/generate-appcast.sh 0.2.5 9000205 dist/Qipao-0.2.5-macos-arm64.zip "" appcast.xml
./Scripts/generate-appcast.sh 0.2.5 9000205 dist/Qipao-0.2.5-macos-x86_64.zip "" dist/appcast-x86_64.xml
```

---

## 项目架构

```text
Qipao/
├── Mac/                        # AppKit + SwiftUI Liquid Glass 桌面主界面、流体播放舞台、听抖音与音频工坊
├── Shared/                     # AppVersion (90XXYYZZ)、Sparkle 2 自动更新服务、曲库控制器与公共标识视图
├── Packages/
│   ├── QipaoCore/              # 汽水 API 客户端、扫码鉴权、AI 创作、CENC AES-128-CTR 解密、10 段 EQ 与 K歌 DSP
│   ├── QipaoLyrics/            # 多源逐字 KRC / TTML / YRC / QRC / LRCLIB 解析、拼音注音与 120Hz 单通道渲染器
│   ├── QipaoLyricsDesktop/     # NSPanel 跨空间鼠标穿透 120Hz 桌面悬浮卡拉 OK 歌词
│   ├── TelegramDesignSystem/   # 流体动画弹簧曲线、色彩令牌与液态玻璃材质修饰器
│   └── Support/                # SQLite WAL 本地曲库、图像下采样缓存与简 / 繁 / 英三语实时热切换引擎
├── Frameworks/                 # 原生通用架构 (arm64 + x86_64) libMetaSecML.dylib 安全签名动态库与 Sparkle.framework
├── Scripts/                    # SemVer 版本号自增脚本与 Sparkle EdDSA appcast 生成器
└── appcast.xml                 # Sparkle 2.0 自动更新发布订阅源
```

---

## 参与贡献

欢迎提交 Issue、功能建议与 Pull Request！在开始前请阅读 [**CONTRIBUTING.md**](CONTRIBUTING.md)，了解项目的 Conventional Commits 提交规范、XcodeGen 工作流与代码设计准则。

## 贡献者

- [@williamcachamwri](https://github.com/williamcachamwri)

## 开源许可

本项目基于 [**GNU General Public License v3.0 (GPL-3.0)**](LICENSE) 协议开源。  
Copyright © 2026 Le Vinh Khang ([@williamcachamwri](https://github.com/williamcachamwri)).
