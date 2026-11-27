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
        .navigationTitle("Giới thiệu")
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
                    Text("Qishui Music · Doni Mac")
                        .font(.system(size: 17, weight: .bold))
                    Text("Native Swift 6 + Liquid Glass macOS Client for 汽水音乐")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)

                SettingsDivider()

                SettingsRow(symbol: "info.circle", title: "Phiên bản") {
                    SettingsValue(version)
                }

                SettingsDivider()

                SettingsRow(symbol: "number", title: "Bản build") {
                    SettingsValue(AppVersion.build)
                }
            }

            SettingsCard(title: "Kiến trúc kỹ thuật") {
                Text("Ứng dụng được xây dựng 100% bằng Swift 6 & AppKit/SwiftUI trên macOS dựa trên hệ thống thiết kế Liquid Glass của Doni, kết hợp cầu nối C++ `libMetaSecML.dylib` (`X-Helios` / `X-Medusa`), giải mã khoá `Spade` và giải mã luồng ISO-BMFF `cenc` AES-128-CTR trực tiếp bằng `CommonCrypto` để phát nhạc AAC 256 kbps và FLAC Lossless mượt mà không cần daemon nền hay FFmpeg ngoài.")
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
            }

            SettingsCard(title: "Mã nguồn mở & Giấy phép") {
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

            SettingsCard(title: "Tác giả") {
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
