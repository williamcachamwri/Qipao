# 参与贡献指南 (Contributing to 气泡音 · Qipao)

感谢你关注并参与 **气泡音（Qipao）** 的开源建设！为保证代码库的高性能、Swift 6 并发安全与统一的原生设计品质，请在提交代码前阅读以下规范。

---

## 开发环境要求

- **操作系统**：macOS 15.0 (Sequoia) 及以上（Apple Silicon `arm64`）
- **编译工具**：Xcode 16.2+（Swift 6 工具链）
- **工程生成**：[`xcodegen`](https://github.com/yonaskolb/XcodeGen)（可通过 `brew install xcodegen` 安装）

---

## 本地开发流程

1. Fork 并克隆仓库：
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
4. 编译 Release 版本并安装至 `/Applications/气泡音.app`：
   ```bash
   make install
   ```

---

## 代码与设计准则

1. **Swift 6 严格并发安全**：
   - 所有模块均开启 `SWIFT_VERSION = 6.0` 与 `SWIFT_STRICT_CONCURRENCY = complete`。
   - 视图与界面状态保持 `@MainActor` 隔离，网络与解码服务遵循 `Sendable`，CoreAudio 实时音频渲染回调严禁加锁或堆内存分配。
2. **三语实时本地化（`AppLocalization.swift`）**：
   - 新增界面文案需同时支持 **简体中文（`zh-Hans`）**、**繁體中文（`zh-Hant`）** 与 **English（`en`）**。
   - 英文译文严禁残留未翻译的中日韩字符（单元测试会自动校验）。
   - 应用包名与菜单主标题在所有语言下统一保持 **`气泡音`**（`气泡音.app`）。
3. **纯粹原生 macOS 视觉体系（拒绝 AI 模板感）**：
   - 善用字体层级、留白比例、`0.5pt` 极细分割线与原生 Liquid Glass 材质；拒绝廉价霓虹边框、冗余卡片套卡片或全属性动画。

---

## Git 提交规范（Conventional Commits）

仓库所有提交信息必须严格遵循 **[Conventional Commits](https://www.conventionalcommits.org/zh-hans/v1.0.0/)**：

```text
<类型>(<可选模块>): <简明描述>
```

常用类型：
- `feat`：新增功能或交互能力
- `fix`：修复缺陷（布局、音频链路、并发、多语言等）
- `perf`：帧率、CPU、内存、SQLite 或 DSP 性能优化
- `refactor`：内部代码重构（不改变外部行为）
- `style`：界面细节微调与排版样式优化
- `docs`：文档更新（`README.md`、`CONTRIBUTING.md`、`Docs/`）
- `ci`：GitHub Actions 工作流配置
- `build`：`project.yml`、`Package.swift` 或打包脚本调整
- `test`：新增或完善单元测试
- `chore`：日常维护与版本号更新

---

## 版本号管理与自动发布流程

`气泡音` 使用 `90XXYYZZ` 规则将语义化版本号编码进 `CFBundleVersion`（例如 `0.1.0` 对应 `9000100`）：

```bash
# 升级版本号（支持 patch / minor / major 或指定 X.Y.Z），同步更新 Info.plist、appcast.xml 与更新日志
make bump VERSION=0.1.1

# 提交并推送标签以触发 GitHub Actions 自动打包与发布
git add project.yml Mac/Info.plist appcast.xml RELEASE_NOTES.md
git commit -m "chore(release): bump version to 0.1.1"
git tag v0.1.1
git push origin main --tags
```

推送 `v*` 标签后，`.github/workflows/release.yml` 会自动运行测试、编译 `气泡音.app`（`arm64`）、打包 `.zip` 与 `.dmg`、更新无证书 Sparkle `appcast.xml`，并根据 Git 提交记录生成中文 Release Notes 与 `@` 贡献者列表。

---

## Pull Request 检查清单

- [ ] `make test` 在全部 Swift Package 中 100% 通过
- [ ] `make release` 零错误完成编译
- [ ] 新增文案已完成简 / 繁 / 英三语适配且无英文漏译或截断折行
- [ ] 提交记录符合 Conventional Commits 规范
