# 气泡音 (Qipao) v0.1.2 更新日志

### 新功能 (Features)
- **dmg**: 新增极简浅色模式 Retina DMG 安装器背景与零滚动条布局 (`303d897`)
- **login**: 重构极简现代扫码登录界面并在圆角二维码中心内嵌 Qipao 徽标 (`83341d4`)

### 安装说明（无证书签名构建）
将 `气泡音.app` 拖入 `/Applications` 后，首次启动前请在终端执行一次以下命令解除 Gatekeeper 隔离属性：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
