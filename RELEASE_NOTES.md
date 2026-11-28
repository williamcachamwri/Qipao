# 气泡音 (Qipao) v0.1.7 更新日志

### 新功能 (Features)
- **dock**: 新增 macOS 程序坞原生槽位内嵌迷你播放器与三档渐进布局 (`9f3a2c8`)

### 构建、测试与文档 (Build, CI & Docs)
- **appcast**: 同步 v0.1.6 自动更新源 [skip ci] (`1ed4360`)

### 自动更新与首次安装说明
- **已安装 v0.1.4+ 用户**：直接在菜单栏点击 **`气泡音 → 检查更新…`**，通过原生 **Sparkle 2** 弹窗一键下载并自动重启更新（100% 保留系统「隐私与安全性」权限）。
- **首次通过 DMG 全新安装**：将 `气泡音.app` 拖入 `/Applications` 后，若首次启动遇到系统隔离提示，可在终端执行一次：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
