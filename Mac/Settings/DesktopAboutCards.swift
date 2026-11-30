import SwiftUI
import TelegramDesignSystem

struct DesktopAboutSection: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.openURL) private var openURL

    private var version: String { AppVersion.displayName(AppVersion.current) }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            // Liquid Glass App Identity Hero Card
            HStack(alignment: .center, spacing: 18) {
                QipaoLogo(side: 62)
                    .overlay {
                        RoundedRectangle(cornerRadius: 62 * 0.225, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.6)
                    }
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)

                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("气泡音"))
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.primary)

                    Text("\(tr("软件版本")) \(version)  ·  \(tr("构建编号")) \(AppVersion.build)")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(.secondary)

                    Text(tr("macOS 原生 Swift 6 客户端 · Apple Music × Liquid Glass 视觉体系"))
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 12)

                SurfaceGlassContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button {
                            model.updater.checkForUpdates()
                        } label: {
                            Label(tr("检查更新"), systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .buttonStyle(
                            SurfaceGlassPillButtonStyle(
                                prominent: true,
                                tint: MusicTint.accent,
                                horizontalPadding: 13,
                                verticalPadding: 6,
                                minHeight: 30
                            )
                        )

                        Button {
                            openURL(SparkleUpdaterController.repositoryURL)
                        } label: {
                            Label("GitHub", systemImage: "arrow.up.right.square")
                                .font(.system(size: 12, weight: .medium))
                        }
                        .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 12, verticalPadding: 6, minHeight: 30))
                    }
                }
            }
            .padding(18)
            .surfaceLiquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), shadowRadius: 8, shadowY: 3)

            SettingsSection(title: "软件更新") {
                SettingsRow(
                    title: "检查更新…",
                    subtitle: "通过原生 Sparkle 2 (EdDSA + 固定代码签名) 自动下载、安装并无损重启",
                    action: { model.updater.checkForUpdates() }
                ) {
                    Text("v\(version)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                SettingsDivider()

                SettingsRow(
                    title: "启动时自动检查更新"
                ) {
                    Toggle("", isOn: Binding(
                        get: { model.updater.automaticallyChecksForUpdates },
                        set: { model.updater.setAutomaticallyChecksForUpdates($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                SettingsDivider()

                SettingsRow(
                    title: "自动在后台下载并安装更新"
                ) {
                    Toggle("", isOn: Binding(
                        get: { model.updater.automaticallyDownloadsUpdates },
                        set: { model.updater.setAutomaticallyDownloadsUpdates($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!model.updater.automaticallyChecksForUpdates)
                }

                SettingsDivider()

                SettingsRow(
                    title: "Sparkle Appcast 订阅源",
                    subtitle: "appcast.xml",
                    action: { openURL(SparkleUpdaterController.defaultAppcastURL) }
                ) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }

            SettingsSection(title: "原生技术架构") {
                Text(tr("基于 Swift 6 与 AppKit / SwiftUI 原生打造，融合 Liquid Glass 流体视觉体系、C++ `libMetaSecML.dylib`（`X-Helios` / `X-Medusa`）安全签名桥接、`Spade` 密钥解码以及基于 `CommonCrypto` 的内存级 ISO-BMFF `cenc` AES-128-CTR 实时解密引擎，无需外部进程即可流畅播放 256 kbps AAC、无损 FLAC 与录音室母带音源。"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 14)
            }

            SettingsSection(title: "开源组件与许可") {
                ForEach(Array(AppAbout.licences.enumerated()), id: \.element.id) { index, part in
                    if index > 0 { SettingsDivider() }
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(verbatim: part.name)
                            .font(.system(size: 13.5, weight: .regular))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 12)
                        Text(verbatim: part.licence)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 11)
                }
            }

            SettingsSection(title: "开发者") {
                SettingsRow(
                    title: AppAbout.copyright,
                    action: { openURL(SparkleUpdaterController.repositoryURL) }
                ) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}
