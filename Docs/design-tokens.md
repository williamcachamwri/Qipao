# 视觉设计令牌规范（`TelegramDesignSystem`）

本文档记录 `Packages/TelegramDesignSystem` 中定义的色彩、间距、字号、圆角、液态玻璃光学参数与弹性动效令牌，供 `气泡音` 各 macOS 原生视图统一引用，避免硬编码色值或不一致的控件尺寸。所有界面代码均以原生 SwiftUI / AppKit 编写。

---

## 1. 品牌与专属功能色板（`QipaoBrandTokens` / `MusicTint`）

| 令牌 | 十六进制值 | 用途说明 |
| --- | --- | --- |
| `MusicTint.accent` | `#FF453A` | 系统动态绯红强调色：主播放控制、当前播放曲目高亮、四柱律动波形与喜欢红心 |
| `MusicTint.codaAccent` / `QipaoBrandTokens.codaCrimson` | `#EC4949` | Coda v0.1.4 珊瑚绯红强调色（深色按压态 `codaCrimsonDeep` `#C92929`） |
| `QipaoBrandTokens.sodaMint` | `#00E5A3` | 汽水标志性薄荷绿，用于扫码确认态与无损音质徽标点缀 |
| `QipaoBrandTokens.vipGold` | `#F5C469` | SVIP、Hi-Res 与空间音频徽标暖金配色 |
| `QipaoBrandTokens.loginCanvas` | `#0B0C10` | 扫码登录卡片背后的深邃曜石底色 |
| `QipaoBrandTokens.loginCard` | `#15171E` | 扫码登录与会话导入面板的抬升深色表面 |

---

## 2. Liquid Glass 液态玻璃与 Coda 控件尺度令牌（`QipaoGlassTokens`）

### 2.1 Coda 操作行与按钮几何尺度

| 令牌 | 数值 | 说明 |
| --- | --- | --- |
| `codaPlayMinWidth` × `codaPlayHeight` | `142 × 40 pt` | 歌手主页与歌单详情主「▶ 播放」反色高对比胶囊按钮基准尺寸 |
| `codaCircleSize` | `38 pt` | 关注（`✓`/`+`）、收藏（`☆`）、更多（`•••`）与顶栏设置圆形液态玻璃按钮直径 |
| `codaBackCircleSize` | `34 pt` | 页面左上角圆形液态玻璃返回按钮直径 |
| `codaActionSpacing` / `codaActionMaxWidth` | `12 pt` / `328 pt` | Coda 三键操作行间距与最大宽度约束 |
| `pillMinHeight` / `pillHorizontalPadding` | `34 pt` / `15 pt` | 通用液态玻璃胶囊按钮高度与水平内边距 |
| `chipMinHeight` / `chipHorizontalPadding` | `28 pt` / `12 pt` | 筛选标签与副歌试听胶囊高度与水平内边距 |

### 2.2 曲目行、侧边栏与悬浮播放器尺度

| 令牌 | 数值 | 说明 |
| --- | --- | --- |
| `trackRowArtworkSide` / `trackRowArtworkRadius` | `42 pt` / `8 pt` | 曲目行圆角正方形封面尺寸与连续曲率圆角 |
| `trackRowHoverRadius` | `10 pt` | 曲目行悬停与选中态液态玻璃底面圆角 |
| `sidebarPlaylistArtworkSide` / `sidebarPlaylistArtworkRadius` | `28 pt` / `6.5 pt` | 侧边栏「创建的歌单 / 收藏的歌单」缩略图尺寸与圆角 |
| `floatingSidebarInset` / `floatingSidebarRadius` | `8 pt` / `20 pt` | 悬浮液态玻璃侧边栏外边距与容器圆角 |
| `floatingPlayerHeight` / `floatingPlayerRadius` | `64 pt` / `26 pt` | 底部悬浮液态玻璃播放控制栏高度与圆角 |

### 2.3 交互缩放与 `macOS 15.0` 镜面回退光学参数

| 令牌 | 数值 | 说明 |
| --- | --- | --- |
| `buttonHoverScale` / `buttonPressedScale` | `1.02` / `0.96` | 胶囊与主操作按钮悬停微抬与按压回弹比例 |
| `iconPressedScale` | `0.94` | 圆形图标按钮按压反馈比例 |
| `chipHoverScale` / `chipPressedScale` | `1.03` / `0.95` | 筛选胶囊悬停与按压比例 |
| `cardHoverScale` / `cardPressedScale` | `1.025` / `0.985` | Apple Music 媒体卡片悬停抬升与按压比例 |
| `lightSpecularTopOpacity` / `darkSpecularTopOpacity` | `0.58` / `0.28` | 浅色与深色模式下左上镜面高光描边峰值透明度 |
| `specularStrokeWidth` | `0.85 pt` | 液态玻璃回退层镜面内描边线宽 |

---

## 3. 暗色与亮色基础语义色板（`TelegramPalette`）

### 暗色模式核心令牌

| 语义角色 | 数值 | 说明 |
| --- | --- | --- |
| 主背景 / 列表底色 | `#000000` / 系统窗口背景 | 纯净暗色画布，行元素默认无冗余卡片底色 |
| 抬升容器 / 分组背景 | `#1C1C1D` | 侧栏浮层、模态抽屉与设置分组卡片底色 |
| 行悬停 / 行选中态 | `#121212` / `#191919` | 曲目行与歌单行的克制悬停反馈 |
| 主文本 / 次级文本 / 禁用文本 | `#FFFFFF` / `#98989E` / `#8F8F8F` | 三级信息对比度层级 |
| 极细分割线（Hairline） | `#545458` @ `0.55` | 全局统一的物理像素级分割线与玻璃描边基准 |
| 危险操作强调色 | `#EB5545` | 删除歌单、删除评论与退出登录等破坏性操作 |

### 亮色模式核心令牌

| 语义角色 | 数值 | 说明 |
| --- | --- | --- |
| 主背景 / 分组底色 | `#FFFFFF` / `#F7F7F7` | 高明度通透画布与次级分组底色 |
| 主文本 / 次级文本 | `#000000` / `#8E8E93` | 清晰易读的正文与副标题灰度 |
| 搜索框填充 | `#000000` @ `0.06` | 低干扰圆角搜索输入底色 |
| 分割线 | `#C8C7CC` | 列表与工具栏细分割线 |

---

## 4. 扫码登录与悬浮桌面歌词令牌（`QipaoLoginMetrics` / `QipaoDesktopLyricsTokens`）

- **扫码登录容器（`QipaoLoginMetrics`）**：卡片 `396 × 468 pt`，外框圆角 `24 pt`，二维码承载框 `232 pt`（码图 `202 pt`、圆角 `22 pt`），内边距 `32 pt`，状态切换弹性曲线 `spring(duration: 0.28, bounce: 0.08)`。
- **悬浮桌面歌词（`QipaoDesktopLyricsTokens`）**：默认 `760 × 118 pt`（支持 `480–1160 pt` 宽度调节），圆角 `18 pt`，顶部控制条 `32 pt`；内置五套渐变预设：
  - **经典绯红（`classicCrimson`）**：`#FF5E54` → `#FF2D55`
  - **汽水薄荷（`sodaEmerald`）**：`#2AF5B5` → `#00C98D`
  - **珍珠纯白（`pearlWhite`）**：`#FFFFFF` → `#D9E2EC`
  - **暖金琥珀（`warmAmber`）**：`#FFD479` → `#FF9F1C`
  - **冰川天青（`skyCyan`）**：`#6BE5FF` → `#2B95FF`

---

## 5. 物理弹性动效与性能准则（`QipaoGlassMotion` / `MusicMotion`）

1. **统一物理弹性曲线**：
   - 按钮按压 `pressSpring`：`spring(response: 0.24, dampingFraction: 0.74)`
   - 指针悬停 `hoverSpring`：`spring(response: 0.26, dampingFraction: 0.80)`
   - 卡片抬升 `cardLiftSpring`：`spring(response: 0.32, dampingFraction: 0.78)`
   - 侧栏胶囊滑动 `selectionPillSpring`：`spring(response: 0.34, dampingFraction: 0.82)`
   - 设置齿轮旋转 `gearSpinSpring`：`spring(response: 0.55, dampingFraction: 0.80)`
2. **高帧率合成优先**：四柱播放波形（`QipaoPlayingWaveformView`）、歌词滚动与黑胶/弹幕舞台仅驱动 `transform`（`scaleEffect` / `offset`）与 `opacity`，避免逐帧触发布局重算或 `AnyView` 类型擦除。
3. **无障碍兼容**：所有位移、弹性缩放与悬停微交互均通过 `QipaoGlassMotion.resolve(_:reduceMotion:)` 读取 `accessibilityReduceMotion`，并完整支持 `accessibilityReduceTransparency` 高对比度回退。
