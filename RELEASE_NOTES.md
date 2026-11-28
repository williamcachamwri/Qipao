# 气泡音 (Qipao) v0.1.3 更新日志

### 问题修复 (Bug Fixes)
- **player**: 兼容 Swift 6.0 nonisolated deinit 观察者释放 (`a6449e2`)
- **player**: 修复暂停静置与连续切换播放暂停时进度条倍增跳秒的问题 (`9cfae13`)

### 构建、测试与文档 (Build, CI & Docs)
- **release**: 发布 v0.1.3 版本 (`5f4bee3`)

### 安装说明（无证书签名构建）
将 `气泡音.app` 拖入 `/Applications` 后，首次启动前请在终端执行一次以下命令解除 Gatekeeper 隔离属性：
```bash
xattr -cr "/Applications/气泡音.app"
```

### 贡献者
- @williamcachamwri
