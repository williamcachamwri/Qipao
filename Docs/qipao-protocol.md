# Qipao GoAPI & MetaSecML Protocol Specification

## 1. Transport & Anti-Abuse Signing (`libMetaSecML.dylib`)

Every request to `https://api.qishui.com/luna/pc/*` carries:
- Query parameters (`TTCommonParams`): `aid=386088`, `app_name=luna_pc`, `version_name=3.7.0`, `version_code=30070000`, `channel=mac_official`, `device_platform=mac`, `device_type=MacOS`, `device_id`, `iid`, `fp`.
- Headers:
  - `User-Agent: LunaPC/3.7.0(452316191)`
  - `X-SS-STUB`: Uppercase MD5 hex digest of JSON POST body（`QipaoRequestDigest`）。
  - `X-Helios` & `X-Medusa`: 由注入的 `QipaoSignatureProvider` 生成，默认 `NativeMetaSecProvider` → `QipaoMetaSecBridge.cpp`（`o0o0` 派发表 + `MSBridgeML`）进程内调用，详见 [signing-architecture.md](signing-architecture.md)。

## 2. Core RPC Endpoints

- `GET /luna/pc/me` (`GetMyInfo`)
- `GET /luna/pc/me/playlist` (`GetMyPlaylists`)
- `GET /luna/pc/playlist/detail` (`GetPlaylistDetail`)
- `POST /luna/pc/discover` (`DiscoverView`)
- `POST /luna/pc/feed/song-tab` (`FeedSongTab`)
- `GET /luna/pc/sug` (`Sug`) & `GET /luna/pc/search/{track|playlist|album|artist}` (`Search`)
- `POST /luna/pc/track_v2` (`GetTrackV2`)
- `GET /luna/pc/comments` (`group_type=0`) & `POST /luna/pc/comments/create`
