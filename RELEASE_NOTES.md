# 气泡音 (Qipao) v0.2.6 更新日志

### 性能优化 (Performance)
- eliminate main-thread SQLite blocking and UI frame drops (`945fbad`)

### 重构与视觉优化 (Refactor & Style)
- 移除遗留的 Telegram 设计系统并将设计系统包更名为 QipaoDesignSystem (`ce043bb`)

### 自动更新与首次安装说明
- **已安装 v0.1.4+ 用户**：直接在菜单栏点击 **`气泡音 → 检查更新…`**，通过原生 **Sparkle 2** 弹窗一键下载并自动重启更新（100% 保留系统「隐私与安全性」权限）。
- **首次通过 DMG 全新安装**：将 `气泡音.app` 拖入 `/Applications` 后，若首次启动遇到系统隔离提示，可在终端执行一次：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
