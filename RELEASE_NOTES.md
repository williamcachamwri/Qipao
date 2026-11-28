# 气泡音 (Qipao) v0.1.1 更新日志

### 问题修复 (Bug Fixes)
- **ci**: simplify multi-key optional decoding for Swift 6.0 type-checker (`63b1f33`)
- **profile,report**: prevent profile header text wrapping and fix Sonic Report monotonic wave spline (`3b06206`)

### 重构与视觉优化 (Refactor & Style)
- **qipao,ci**: rename all legacy packages and identifiers to Qipao, fix Xcode 16 CI tests, and localize CONTRIBUTING (`40c6f57`)

### 构建、测试与文档 (Build, CI & Docs)
- **macos**: generate AppIcon.appiconset on macOS 15 runners where actool lacks IconComposer CoreMedia symbols (`15feb20`)
- **release**: update v0.1.1 release notes and keyless Sparkle appcast (`a8110fb`)
- **release**: bump version to 0.1.1 (`cc89f7a`)

### 安装说明（无证书签名构建）
将 `气泡音.app` 拖入 `/Applications` 后，首次启动前请在终端执行一次以下命令解除 Gatekeeper 隔离属性：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
