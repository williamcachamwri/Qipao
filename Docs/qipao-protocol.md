# 汽水 GoAPI 与安全签名协议规范

## 1. 传输层参数与请求签名

发往 `https://api.qishui.com` 的请求统一由 `QipaoHTTPClient` 组装并附加以下参数与安全头：

- **公共查询参数（`TTCommonParams`）**：`aid=386088`、`app_name=luna_pc`、`version_name=3.7.0`、`version_code=30070000`、`channel=mac_official`、`device_platform=mac`、`device_type=MacOS`、`region=cn`、`device_id`、`iid`、`fp`。
- **基础与摘要请求头**：
  - `User-Agent: LunaPC/3.7.0(452316191)`
  - `X-SS-STUB`：非 `GET` 请求体的 MD5 十六进制大写摘要（由 `QipaoRequestDigest` 计算）。
- **应用防滥用签名（`X-Helios` & `X-Medusa`）**：
  - 由注入的 `QipaoSignatureProvider` 协议生成，默认经 `QipaoSignatureBackendSelector` 选定 `NativeMetaSecProvider` → `QipaoMetaSecBridge.cpp` → 官方 `libMetaSecML.dylib` 进程内调用，详见 [signing-architecture.md](signing-architecture.md)。
- **零信任会话守卫（`bd-ticket-guard` v2）**：
  - 针对受保护的 `ree_path` 写操作路由（收藏曲库/歌单/专辑/歌手、关注、隐私设置、评论发布/点赞/删除等），由 `QipaoTicketGuardSigner` 基于持久化的 NIST P-256 密钥对与服务端下发的 `bd_ticket_guard_server_data`（`Set-Cookie` 或响应头）对 `ticket=<ticket>&path=<规范化斜杠路径>&timestamp=<秒级时间戳>` 执行 ECDSA-SHA256 签名。

## 2. 核心业务端点一览

### 桌面端核心接口（`/luna/pc/*`）
- `GET /luna/pc/me`：当前登录账号资料、VIP 状态与听歌统计
- `GET /luna/pc/me/playlist` & `GET /luna/pc/playlist/detail`：用户自建/收藏歌单与歌单曲目分页
- `POST /luna/pc/me/collection/{media|playlist|album|artist}`：红心曲目、视频与歌单/专辑/歌手收藏同步
- `POST /luna/pc/discover` & `POST /luna/pc/feed/song-tab`：发现页模块与个性化推荐电台流
- `GET /luna/pc/sug` & `GET /luna/pc/search/{track|playlist|album|artist|video}`：搜索联想与多维检索
- `POST /luna/pc/track_v2` & `POST /luna/pc/video_v2`：无损音轨、逐字歌词与 CENC 加密视频取流（强制要求应用签名 `.required`）
- `GET /luna/pc/comments`、`POST /luna/pc/comments/create`、`POST /luna/pc/comments/action`、`POST /luna/pc/comments/delete`：歌曲/歌单评论列表、带图与原生表情回复、点赞及删除

### 移动端对齐扩展接口（`/luna/*`）
- `GET /luna/v2/feed/listen-video/module` & `POST /luna/feed/listen-video-tab`：「听抖音」视频音乐分类、长视频合集与推荐流
- `GET /luna/aweme/mix/list`：抖音合集剧集分页选集解析
- `GET /luna/hashtag/recommend` & `POST /luna/hashtag/detail`：`#话题` 社区广场与话题曲目流
- `GET /luna/ai/creation/config`、`POST /luna/ai/creation/{lyrics_enrich|gen|list|progress|get_spec|update|publish|delete}`：汽水 AI 创作工坊（流式写词润色、人声编曲合成：`action=0` 新建 / `1` 重编辑 / `2` 重试、进度轮询与作品管理）
- `POST /luna/mate/room/create` & `GET /luna/mate/room/info`：好友一起听云端房间同步
- `POST /luna/commerce/vip/redeem` & `POST /luna/commerce/v2/apply_free_vip`：每日免费 VIP 权益查询与领取
