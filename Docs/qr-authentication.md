# 扫码登录架构（`QipaoPassportQRController`）

扫码登录为纯 HTTP 实现（移植自 `sodahub-org/libresoda` `qr_login.rs` 与 `sodahub-org/sodam`），不依赖 `WKWebView` 或 `sdk-glue.js`：

1. 每次会话生成 `msToken`（88 字节随机数 base64url + `==`，共 120 字符）与 `<uuid>.login` 形式的 `x-tt-passport-verify-portrait`；
2. 携带 JS-SDK `2.4.13` 公共参数请求 `GET /passport/web/get_qrcode/`，原样渲染服务端下发的 `qrcode_index_url`；
3. 轮询 `POST /passport/web/check_qrconnect/`（`x-ss-stub` = 表单体 MD5 大写），`error_code = 7` 视为限流冷却，`error_code = 2046` 通过 `QipaoSecondVerifyBridge` 完成二次验证；
4. 跟随 `redirect_url` 的每一跳都捕获 `Set-Cookie`；
5. 所有 Passport 请求附带 `bd-ticket-guard` 提供方头（`QipaoTicketGuardSigner.providerHeaders()`），以便服务端绑定会话公钥并下发 `bd-ticket-guard-server-data`。

Passport 端点 **不** 使用 MetaSec 应用签名（`X-Helios` / `X-Medusa`），详见 [signing-architecture.md](signing-architecture.md)。登录完成后 Cookie 持久化到本地加密凭据库。
