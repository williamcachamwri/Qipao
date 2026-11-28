import SwiftUI
import TelegramDesignSystem

struct DesktopAboutPage: View {
    var body: some View {
        ScrollView {
            DesktopAboutSection()
                .padding(24)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .navigationTitle(tr("关于"))
    }
}

struct DesktopAboutSection: View {
    @Environment(\.openURL) private var openURL

    private var version: String { AppVersion.displayName(AppVersion.current) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SettingsCard(title: nil) {
                VStack(spacing: 10) {
                    DoniLogo(side: 72)
                    Text(tr("汽水音乐"))
                        .font(.system(size: 17, weight: .bold))
                    Text(tr("macOS 原生 Swift 6 客户端 · Liquid Glass 设计系统"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)

                SettingsDivider()

                SettingsRow(symbol: "info.circle", title: "软件版本") {
                    SettingsValue(version)
                }

                SettingsDivider()

                SettingsRow(symbol: "number", title: "构建编号") {
                    SettingsValue(AppVersion.build)
                }
            }

            SettingsCard(title: "原生技术架构") {
                Text(tr("基于 Swift 6 与 AppKit / SwiftUI 原生打造，融合 Liquid Glass 流体视觉体系、C++ `libMetaSecML.dylib`（`X-Helios` / `X-Medusa`）安全签名桥接、`Spade` 密钥解码以及基于 `CommonCrypto` 的内存级 ISO-BMFF `cenc` AES-128-CTR 实时解密引擎，无需外部进程即可流畅播放 256 kbps AAC、无损 FLAC 与录音室母带音源。"))
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }

            SettingsCard(title: "开源组件与许可") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(AppAbout.licences.enumerated()), id: \.element.id) { index, part in
                        if index > 0 { SettingsDivider() }
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: part.name)
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer(minLength: 8)
                            Text(verbatim: part.licence)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                    }
                }
            }

            SettingsCard(title: "开发者") {
                SettingsRow(
                    symbol: "chevron.left.forwardslash.chevron.right",
                    title: AppAbout.copyright,
                    action: { openURL(AppUpdateService.repositoryURL) }
                ) {
                    Chevron()
                }
            }
        }
    }
}
