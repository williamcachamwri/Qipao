import SwiftUI
import TelegramDesignSystem

struct DesktopAboutSection: View {
    @Environment(\.openURL) private var openURL

    private var version: String { AppVersion.displayName(AppVersion.current) }

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            HStack(alignment: .center, spacing: 18) {
                DoniLogo(side: 60)
                    .overlay {
                        RoundedRectangle(cornerRadius: 60 * 0.225, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                    }

                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("汽水音乐"))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text("\(tr("软件版本")) \(version)  ·  \(tr("构建编号")) \(AppVersion.build)")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(.secondary)

                    Text(tr("macOS 原生 Swift 6 客户端 · Liquid Glass 设计系统"))
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: 0)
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
                    action: { openURL(AppUpdateService.repositoryURL) }
                ) {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}
