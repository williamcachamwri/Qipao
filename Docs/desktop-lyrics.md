# 悬浮桌面歌词架构（`DesktopFloatingLyricsController`）

桌面歌词模块对齐汽水桌面端 `desktopLyrics` 能力，采用独立的原生 AppKit `NSPanel` 承载，不抢占当前活动应用焦点，并可在全屏工作空间常驻显示。

## 核心特性与窗口行为

- **面板样式**：`[.borderless, .nonactivatingPanel, .resizable]`
- **窗口层级**：`.statusBar`（始终浮于常规窗口上方，不打断键盘输入）
- **空间行为**：`[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]`（跨桌面空间跟随、兼容全屏应用）
- **逐字卡拉 OK 渲染**：由 `QipaoLyricConverter` 解析的 KRC 逐字音节时间轴（`LyricSyllable`）驱动亚毫秒级平滑渐变遮罩推进，并支持开启双语翻译副行。
- **交互控制**：支持播放/暂停、上一首/下一首、字号无级调节（`20–44 pt`）、5 套高对比度渐变配色预设（经典绯红、汽水薄荷、珍珠纯白、暖金琥珀、冰川天青）、双语开关（`译`）以及 **鼠标穿透锁定**（`ignoresMouseEvents = true`，可通过快捷键 `⌘⌥L`、菜单栏或程序坞菜单随时解锁）。
