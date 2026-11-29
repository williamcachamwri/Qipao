# 气泡音 (Qipao) v0.1.9 更新日志

### 性能优化 (Performance)
- **mac**: 全面优化 Apple Silicon M1 渲染管线、全景声硬件空间音频直通与零弹窗 AES-GCM 凭证保险库 (`f576baa`)

### 自动更新与首次安装说明
- **已安装 v0.1.4+ 用户**：直接在菜单栏点击 **`气泡音 → 检查更新…`**，通过原生 **Sparkle 2** 弹窗一键下载并自动重启更新（100% 保留系统「隐私与安全性」权限）。
- **首次通过 DMG 全新安装**：将 `气泡音.app` 拖入 `/Applications` 后，若首次启动遇到系统隔离提示，可在终端执行一次：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
