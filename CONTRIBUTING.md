# 参与贡献指南

感谢你关注并参与 **气泡音** 的开源建设！为保证代码库的高性能、Swift 6 并发安全与统一的原生设计品质，请在提交代码前阅读以下规范。

---

## 开发环境要求

- **操作系统**：macOS 15.0 及以上（Apple Silicon `arm64`）
- **编译工具**：Xcode 16.2 及以上（Swift 6 工具链；支持 macOS 26 原生液态玻璃 API）
- **工程生成**：[`xcodegen`](https://github.com/yonaskolb/XcodeGen)（可通过 `brew install xcodegen` 安装）

---

## 本地开发流程

1. 派生并克隆仓库：
   ```bash
   git clone https://github.com/<你的用户名>/Qipao.git
   cd Qipao
   ```
2. 通过 `project.yml` 生成 `Qipao.xcodeproj`（请勿手动修改并提交 `.xcodeproj`，所有配置与 `Info.plist` 字段均以 `project.yml` 为准）：
   ```bash
   make project
   ```
3. 运行全部 Swift Package 单元测试，确保零回归：
   ```bash
   make test
   ```
4. 编译正式版并安装至 `/Applications/气泡音.app`：
   ```bash
   make install
   ```

---

## 代码与设计准则

1. **Swift 6 严格并发安全**：
   - 所有模块均开启 `SWIFT_VERSION = 6.0` 与 `SWIFT_STRICT_CONCURRENCY = complete`。
   - 视图与界面状态保持 `@MainActor` 隔离，网络与解码服务遵循 `Sendable`，CoreAudio 实时音频渲染回调严禁加锁或堆内存分配。
2. **三语实时本地化（`AppLocalization.swift`）**：
   - 新增界面文案需同时支持 **简体中文（`zh-Hans`）**、**繁體中文（`zh-Hant`）** 与 **英文（`en`）**。
   - 英文译文严禁残留未翻译的中日韩字符（单元测试会自动校验）。
   - 应用包名与菜单栏主标题在所有语言下统一保持 **`气泡音`**（`气泡音.app`）。
3. **纯粹原生 macOS 视觉体系**：
   - 善用字体层级、留白比例、`0.5pt` 极细分割线与原生液态玻璃材质；拒绝廉价霓虹边框、冗余嵌套卡片或无意义的全属性动画。
4. **代码注释与技术文档语言**：
   - 仓库内面向开发者的文档、代码注释、测试套件说明与提交记录统一使用 **简体中文**。

---

## Git 提交规范

仓库所有提交信息必须严格遵循 **[约定式提交规范](https://www.conventionalcommits.org/zh-hans/v1.0.0/)**，并使用简体中文描述：

```text
<类型>(<可选模块>): <简体中文简明描述>
```

常用类型：
- `feat`：新增功能或交互能力
- `fix`：修复缺陷（布局、音频链路、接口协议、并发、多语言等）
- `perf`：帧率、CPU、内存、SQLite 或 DSP 性能优化
- `refactor`：内部代码重构（不改变外部行为）
- `style`：界面细节微调与排版样式优化
- `docs`：文档更新（`README.md`、`CONTRIBUTING.md`、`Docs/`）
- `ci`：持续集成与发布工作流配置
- `build`：`project.yml`、`Package.swift` 或打包脚本调整
- `test`：新增或完善单元测试
- `chore`：日常维护与版本号发布

---

## 版本号管理与自动发布流程

`气泡音` 使用 `90XXYYZZ` 规则将语义化版本号编码进 `CFBundleVersion`（例如 `0.2.3` 对应 `9000203`）：

```bash
# 升级版本号（支持 patch / minor / major 或指定 X.Y.Z），自动更新 project.yml 与 RELEASE_NOTES.md
./Scripts/bump-version.sh 0.2.3

# 提交并推送标签以触发 GitHub Actions 自动构建、签名与发布
git add project.yml RELEASE_NOTES.md
git commit -m "chore(release): 发布 v0.2.3"
git tag -a v0.2.3 -m "气泡音 (Qipao) v0.2.3"
git push origin main
git push origin v0.2.3
```

> 注意：本地升级版本时请勿手动改写 `appcast.xml`。推送 `v*` 标签后，`.github/workflows/release.yml` 会自动运行全量测试、编译并签名 `气泡音.app`（`arm64`）、打包 `.zip` 与 `.dmg`、生成带 EdDSA 签名的 Sparkle `appcast.xml`，并将其自动同步回 `main` 分支。

---

## 合并请求检查清单

- [ ] `make test` 在全部 Swift Package 中 100% 通过
- [ ] `make release` 零错误完成编译
- [ ] 新增界面文案已完成简 / 繁 / 英三语适配且无英文漏译或截断折行
- [ ] 提交记录与文档注释符合简体中文约定式提交规范
