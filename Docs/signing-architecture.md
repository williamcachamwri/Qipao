# 请求签名架构（MetaSec 与 Qishui API 解耦）

## 1. 分层

```mermaid
flowchart TD
    App["Qipao 应用层（SwiftUI / AppKit）"] --> Services["业务服务<br/>Catalog / Playlist / Comment / AudioResolver …"]
    Services --> Client["QipaoHTTPClient<br/>公共参数 · Cookie · X-SS-STUB · 端点签名策略"]
    Client --> Protocol["QipaoSignatureProvider 协议"]
    Client --> TicketGuard["QipaoTicketGuardSigner<br/>bd-ticket-guard（ree_path，会话绑定）"]
    Protocol --> Selector["QipaoSignatureBackendSelector<br/>按优先级确定性选择 · 结果缓存"]
    Selector --> Native["NativeMetaSecProvider（默认）"]
    Selector -.-> Rust["RustSignatureProvider（未来可选，尚未实现）"]
    Native --> Bridge["QipaoMetaSecBridge.cpp（C++17）"]
    Bridge --> Dylib["libMetaSecML.dylib（官方 arm64）"]
```

- `QipaoHTTPClient` 只依赖 `QipaoSignatureProvider` 协议，通过构造参数注入（默认 `QipaoSignatureBackendSelector.shared`）。
- `NativeMetaSecProvider` 在进程内直接调用桥接层：无 IPC、无 HTTP 服务、无额外序列化。
- `bd-ticket-guard` 是会话级 ECDSA 签名，与应用签名（`X-Helios` / `X-Medusa`）职责不同，保持独立。
- `MetaSecSigner` 仅保留为兼容层，新代码不应直接使用。

## 2. 协议契约

| 方法 | 语义 |
| --- | --- |
| `prepare(deviceID:)` | 初始化 **并** 实际签一次进行校验；成功后后端才视为可用；幂等、廉价 |
| `sign(_:) async throws(QipaoSignatureError)` | 线程安全；已取消时抛 `.cancelled`；绝不返回空签名冒充成功 |

`QipaoSignature.validated` 要求同时存在非空的 `X-Helios` 与 `X-Medusa`，且不含换行（防头注入）。

## 3. 错误分类

| 类别 | 类型 | 说明 |
| --- | --- | --- |
| 初始化失败 | `QipaoSignatureError.backendUnavailable` / `.noBackendAvailable` | dylib 缺失、dlopen 失败、符号缺失、派发表无效、配置失败、回调缺失（桥接层 `QipaoMetaSecInitStatus`） |
| 签名失败 | `.signingFailed` | 后端就绪但本次签名执行失败 |
| 无效签名 | `.invalidSignature` | 结果缺头或格式非法 |
| 输入非法 | `.invalidInput` | 非 HTTPS、请求头含换行 |
| 认证失败 | `QipaoAPIError.sessionExpired` | `status_code == 1000016`，与签名层无关 |
| 网络失败 | `URLError` / `QipaoAPIError.httpStatus` | 与签名层无关 |

错误描述只包含后端标识与原因，不包含 Cookie、签名值等敏感材料；日志同理。

## 4. 后端选择与回退

1. 按候选顺序调用 `prepare`，第一个通过「初始化 + 校验」的后端被选定；
2. 全部失败 → `.noBackendAvailable`，按顺序保留每个后端的原始原因；
3. 选择结果（成功或失败）在进程内缓存，不做无限重试；
4. 选定后单次签名失败 **不会** 自动切换后端，原始错误原样上抛。

## 5. 端点签名策略

官方客户端对每个 `api.qishui.com` 请求都调用 `bdms.generateHttpSignatureHeaders`，Qipao 同样对所有 GoAPI 请求尝试签名，但失败处理分两级：

| 级别 | 端点 | 签名失败时 |
| --- | --- | --- |
| `.required` | `/luna/pc/track_v2`、`/luna/pc/video_v2` | 抛 `QipaoAPIError.signingUnavailable`，**不发出请求** |
| `.bestEffort` | 其余 GoAPI 端点 | 保持历史行为：不带签名头继续，仅记录错误类别 |

依据：`sodahub-org/libresoda` 实测取流端点无应用签名时返回 `HTTP 200` + 空 body。Passport 端点（`/passport/web/*`）不使用 MetaSec，走 `msToken` + `bd-ticket-guard` 提供方头。

## 6. 引入新后端的条件

只有在满足以下全部条件后，才可把新后端（如 Rust 实现）追加到候选列表 **末尾**：

1. 能在进程内独立产出 `X-Helios` / `X-Medusa`（不依赖外部 HTTP / 子进程签名服务）；
2. 通过 `QipaoSignatureProviderTests` 同等测试与真实 API 验证；
3. `SigningBenchmark` 在同设备同输入下给出可复现数据，且优于原生后端时才考虑调整优先级。

> 现状：`libresoda` 并未用 Rust 实现 `X-Helios` / `X-Medusa`，只提供 `HttpSignature` / `CommandSignature` 等外部签名委托，因此当前不存在可用的 Rust 签名后端。

## 7. 基准测试

```bash
cd Packages/QipaoCore
QIPAO_SIGNING_BENCH=1 swift test --filter SigningBenchmark
QIPAO_SIGNING_BENCH=1 QIPAO_LIVE_BENCH=1 swift test --filter SigningBenchmark   # 追加真实 API 往返拆分
```

输出冷启动、热签名 P50/P95/P99、并发吞吐、CPU 利用率、内存占用、失败率与资源回收数据（JSON）。建议单独进程运行以测得真实冷启动。
