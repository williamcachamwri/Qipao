# 气泡音 (Qipao) v0.2.3 更新日志

### 问题修复 (Bug Fixes)
- **ai-studio**: 对齐汽水移动端 GenCreationRequest 新建动作与轮询契约以修复 1000004 报错 (`5f304f8`)

### 构建、测试与文档 (Build, CI & Docs)
- 将贡献指南与 Docs 架构及设计文档全面统一为简体中文 (`adcafd0`)
- **appcast**: 同步 v0.2.2 自动更新源 [skip ci] (`454f092`)

### 自动更新与首次安装说明
- **已安装 v0.1.4+ 用户**：直接在菜单栏点击 **`气泡音 → 检查更新…`**，通过原生 **Sparkle 2** 弹窗一键下载并自动重启更新（100% 保留系统「隐私与安全性」权限）。
- **首次通过 DMG 全新安装**：将 `气泡音.app` 拖入 `/Applications` 后，若首次启动遇到系统隔离提示，可在终端执行一次：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
