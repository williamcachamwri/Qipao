# 设计系统规范 — 气泡音（macOS Liquid Glass 液态玻璃与 Coda 美学体系）

本文档定义 **气泡音（Qipao）** 在 macOS 平台上的原生视觉工程体系，融合 **macOS 26 Tahoe 原生 Liquid Glass（液态玻璃）** 光学材质、**Apple Music** 物理弹性交互以及 **Coda v0.1.4** 桌面音乐编辑排版规范。所有令牌与通用组件统一收敛于 `Packages/TelegramDesignSystem` 与 `Mac/Shared`。

---

## 1. 品牌与语义色彩体系（`TelegramDesignSystem`）

| 设计令牌 | 十六进制色值 | 角色与语义用途 |
| --- | --- | --- |
| `MusicTint.accent` | `#FF453A` | 全局系统级动态绯红强调色：当前播放曲目名、四柱律动波形、喜欢红心、悬浮播放圆钮与选中态胶囊 |
| `QipaoBrandTokens.codaCrimson` | `#EC4949` | Coda v0.1.4 珊瑚绯红伴随强调色（深按压态 `codaCrimsonDeep` `#C92929`） |
| `QipaoBrandTokens.sodaMint` | `#00E5A3` | 汽水音乐标志性薄荷绿：扫码确认态、无损 FLAC / Hi-Res 音质徽标与 AI 创作角标 |
| `QipaoBrandTokens.vipGold` | `#F5C469` | SVIP 超级会员流光胶囊与空间音频徽标暖金点缀 |
| `QipaoBrandTokens.loginCanvas` | `#0B0C10` | 扫码登录容器背后的深邃黑曜石画布 |
| `QipaoBrandTokens.loginCard` | `#15171E` | 扫码登录与会话导入浮层的高对比度深色基底 |

### 色彩与明暗模式准则
- **语义文本三级层次**：严格采用 `.primary`、`.secondary`、`.tertiary`，禁止在导航栏或列表中硬编码纯白/纯黑字色。
- **高对比度反色主操作按钮**：Coda 标志性主播放胶囊（`QipaoCodaPrimaryPlayButtonStyle`）在浅色模式下采用深邃曜石底（`#0D0E11`）配纯白字标，在深色模式下自动切换为珍珠亮白底（`#F5F6F8`）配深墨字标，并叠加顶部液态玻璃高光膜。
- **窗口失焦联动**：所有自定义液态玻璃表面均读取 `@Environment(\.appearsActive)`，当窗口处于非活动状态时自动收敛阴影与不透明度。

---

## 2. Liquid Glass 液态玻璃原语（`LiquidGlassComponents.swift`）

### 2.1 双轨光学渲染策略（`macOS 26.0+` 原生与 `macOS 15.0` 拟真回退）
- **`macOS 26.0+` 原生路径**：
  - 通过 `#available(macOS 26.0, *)` 调用 SwiftUI 原生 `.glassEffect(_:in:)`（支持 `.capsule`、`.circle`、`.rect(cornerRadius:)`）、`.buttonStyle(.glass)`、`.buttonStyle(.glassProminent)`。
  - 相邻的多个液态玻璃控件统一包裹于 `QipaoGlassCluster`（内部映射为 `GlassEffectContainer(spacing:)`），实现单通道光学融合与形变过渡。
  - 仅在可交互控件（按钮、筛选胶囊、更多菜单）上启用 `.interactive()`。
- **`macOS 15.0` 光学高光回退路径**：
  - 底层采用 `.ultraThinMaterial` 超薄毛玻璃与明暗自适应面色（浅色 `white @ 0.10`，深色 `black @ 0.14`）。
  - 叠加左上至右下对角镜面光泽（`topLeading -> bottomTrailing` 线性微光渐变）。
  - 叠加 `0.85pt` 左上高光内描边（浅色顶部 `0.58`、深色顶部 `0.28` 平滑衰减至右下 `0.06`）与柔和环境投影。
- **无障碍降低透明度支持**：开启系统「降低透明度」（`accessibilityReduceTransparency`）时，自动切换为高对比度不透明语义底色与清晰细边框。

### 2.2 四大核心液态玻璃按钮样式
1. **`QipaoCodaPrimaryPlayButtonStyle`（`.qipaoCodaPrimaryPlay`）**：
   - Coda 标志性宽胶囊主播放按钮（默认最小宽度 `142pt`、高度 `40pt`），反色高对比度填充 + 液态玻璃镜面光泽 + 悬停 `1.02` / 按压 `0.96` 物理回弹。
2. **`QipaoGlassCircleButtonStyle`（`.qipaoGlassCircle`）**：
   - Coda 操作行与工具栏圆形液态玻璃图标按钮（默认 `38×38pt`，紧凑行内 `28×28pt`，返回按钮 `34×34pt`），用于关注（`✓`/`+`）、收藏（`☆`）、更多菜单（`•••`）、设置齿轮与曲目行快捷操作。
3. **`QipaoGlassPillButtonStyle`（`.qipaoGlassPill`）**：
   - 通用胶囊液态玻璃按钮（最小高度 `34pt`，水平内边距 `15pt`），适用于次级操作、工具栏胶囊按钮与弹窗操作。
4. **`QipaoGlassChipButtonStyle`（`.qipaoGlassChip`）**：
   - 紧凑型液态玻璃筛选标签与副歌试听胶囊（最小高度 `28pt`，悬停 `1.03` / 按压 `0.95`），选中态点亮强调色液态玻璃。

---

## 3. 共享音乐视图组件规范（`Mac/Shared`）

### 3.1 曲目行（`DesktopTrackRow`）
- **封面缩略图**：固定 `42 × 42 pt` 连续曲率圆角矩形（`cornerRadius: 8`），外覆物理像素级镜面内描边（`qipaoArtworkSpecularRim`），确保纯白专辑封面在浅色画布上、纯黑封面在深色画布上均边缘锐利；悬停封面时浮现半透遮罩与液态玻璃快捷播放/暂停按钮。
- **双行排版与当前播放态**：主标题 `13.5pt`（当前播放曲目切换为 `semibold` 并渲染 `MusicTint.accent` 绯红高亮），副标题 `11.5pt` 合并展示「歌手 - 专辑」以兼容双列热门单曲网格与宽屏歌单列表。
- **四柱动态均衡器波形（`QipaoPlayingWaveformView`）**：当前播放曲目在右侧时长槽位展示四柱圆角绯红律动波形，基于 `TimelineView` 与纯合成层 `scaleEffect(y:anchor:)` 驱动，零布局重算开销。
- **悬停液态玻璃面与快捷操作簇**：指针移入时以弹性曲线浮现 `10pt` 圆角液态玻璃底面，并展开 `QipaoGlassCluster` 包裹的播放、30 秒副歌试听（数字倒计时采用 `.contentTransition(.numericText())`）、红心收藏与更多菜单按钮；未悬停时底部绘制与文字左对齐的物理像素极细分割线（Hairline）。

### 3.2 媒体卡片与封面视图（`DesktopMediaCard` / `DesktopArtworkView` / `QipaoVipBadges`）
- **Apple Music 悬停抬升**：媒体卡片悬停时平滑放大至 `1.025×`（按压回缩 `0.985×`），伴随柔和环境阴影扩散（半径 `5pt -> 16pt`），并在右下角（圆形歌手卡为居中）以非对称缩放淡入 `40×40pt` 绯红液态玻璃播放浮钮。
- **防闪烁封面加载**：`DesktopArtworkView` 严格校验 `taskIdentity` 与内存缓存，命中缓存时零延迟直出，网络异步加载完成时以 `0.18s` 柔和淡入，杜绝切歌时的旧封面残影。
- **会员与音质徽标**：`QipaoProfileVIPBadge`、`QipaoTrackVIPBadge`、`QipaoTrackAIBadge` 与 `QipaoTrackOriginalBadge` 均配备高光渐变描边与明暗双模对比度调校。

---

## 4. 物理弹性动效与无障碍准则（`QipaoGlassMotion`）

| 动效令牌 | 曲线参数 | 适用场景 |
| --- | --- | --- |
| `QipaoGlassMotion.pressSpring` | `spring(response: 0.24, dampingFraction: 0.74)` | 按钮与图标按压回弹（`0.94–0.96`） |
| `QipaoGlassMotion.hoverSpring` | `spring(response: 0.26, dampingFraction: 0.80)` | 曲目行与胶囊按钮指针悬停高亮 |
| `QipaoGlassMotion.cardLiftSpring` | `spring(response: 0.32, dampingFraction: 0.78)` | 专辑/歌单卡片悬停抬升与播放浮钮入场 |
| `QipaoGlassMotion.selectionPillSpring` | `spring(response: 0.34, dampingFraction: 0.82)` | 侧边栏选中胶囊 `matchedGeometryEffect` 滑动 |
| `QipaoGlassMotion.morphSpring` | `spring(response: 0.38, dampingFraction: 0.80)` | 页面切换与液态玻璃容器形变 |

- **严格尊重减弱动态效果**：所有弹性动画与悬停缩放均通过 `QipaoGlassMotion.resolve(_:reduceMotion:)` 与 `interactiveScale(...)` 门控；当用户开启系统 `accessibilityReduceMotion` 时，空间缩放固定为 `1.0`，均衡器波形静止于优雅和弦高度。
