# 气泡音 (Qipao) v0.1.6 更新日志

### 问题修复 (Bug Fixes)
- **sparkle**: 修复版本升级期间未签名 Appcast 竞态并重构 C++17 MetaSec 强类型桥接与精简 arm64 运行时 (`bb9ab42`)

### 构建、测试与文档 (Build, CI & Docs)
- **appcast**: 同步 v0.1.5 自动更新源 [skip ci] (`2658577`)

### 自动更新与首次安装说明
- **已安装 v0.1.4+ 用户**：直接在菜单栏点击 **`气泡音 → 检查更新…`**，通过原生 **Sparkle 2** 弹窗一键下载并自动重启更新（100% 保留系统「隐私与安全性」权限）。
- **首次通过 DMG 全新安装**：将 `气泡音.app` 拖入 `/Applications` 后，若首次启动遇到系统隔离提示，可在终端执行一次：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
