import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopPlaylistMenuItems: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController
    let track: any Playable

    var body: some View {
        let writableCloud = catalog.editableCloudPlaylists(myUserID: session.profile?.id)

        Button(tr("新建云端歌单并收藏…"), systemImage: "plus") {
            model.ui.playlistTarget = DesktopPlaylistTarget(track: track)
        }

        if !writableCloud.isEmpty && !track.uniqueId.hasPrefix("local:") {
            Section(tr("收藏到汽水云端歌单")) {
                ForEach(writableCloud.prefix(15)) { cloudList in
                    Button {
                        let pid = cloudList.id
                        let held = track
                        let cat = catalog
                        Task { await cat.addTrack(held, toCloudPlaylist: pid) }
                    } label: {
                        Label(
                            cloudList.localizedTitle,
                            systemImage: cloudList.isFavoritePlaylist ? "heart.fill" : "music.note.list"
                        )
                    }
                }
            }
        }

        if !library.playlists.isEmpty {
            Section(tr("本机歌单")) {
                ForEach(library.playlists) { list in
                    Button(localized("添加到「%@」", list.name), systemImage: "folder") {
                        library.add(track, to: list.id)
                    }
                }
            }
        }
    }
}

struct DesktopNewPlaylistSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QipaoCatalogController

    let track: any Playable

    @State private var name = ""
    @State private var isHoveringClose = false
    @FocusState private var isFieldFocused: Bool

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center) {
                Text(tr("新建云端歌单"))
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                closeButton
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 10) {
                DesktopArtworkView(track: track, side: 34, cornerRadius: 6.5)
                    .frame(width: 34, height: 34)
                    .overlay {
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.5)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.displayTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(localized("将同步加入新建的汽水云端歌单 · %@", track.displayPerformer))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.038), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }

            TextField(tr("请输入歌单名称"), text: $name)
                .focused($isFieldFocused)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(
                    Color.primary.opacity(isFieldFocused ? 0.065 : 0.04),
                    in: .rect(cornerRadius: 10, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            isFieldFocused ? MusicTint.accent.opacity(0.65) : Color.primary.opacity(0.11),
                            lineWidth: isFieldFocused ? 1.0 : 0.6
                        )
                }
                .onSubmit(create)

            footerButtons
        }
        .padding(22)
        .frame(width: 376)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            isFieldFocused = true
        }
    }

    @ViewBuilder
    private var footerButtons: some View {
        let row = HStack(spacing: 10) {
            Spacer()

            sheetGlassButton(
                title: tr("取消"),
                systemImage: nil,
                isProminent: false,
                isDisabled: false
            ) {
                dismiss()
            }

            sheetGlassButton(
                title: tr("创建"),
                systemImage: "plus",
                isProminent: true,
                isDisabled: trimmedName.isEmpty,
                action: create
            )
            .keyboardShortcut(.defaultAction)
        }

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 10) {
                row
            }
        } else {
            row
        }
        #else
        row
        #endif
    }

    @ViewBuilder
    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            let icon = Image(systemName: "xmark")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isHoveringClose ? Color.primary : Color.secondary)
                .frame(width: 26, height: 26)
                .contentShape(.circle)

            #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                icon
                    .background(Color.primary.opacity(isHoveringClose ? 0.08 : 0.0), in: .circle)
                    .glassEffect(.regular.interactive(), in: .circle)
            } else {
                icon
                    .background(.ultraThinMaterial, in: .circle)
                    .overlay {
                        Circle()
                            .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.56), lineWidth: 0.6)
                    }
            }
            #else
            icon
                .background(.ultraThinMaterial, in: .circle)
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(colorScheme == .dark ? 0.24 : 0.56), lineWidth: 0.6)
                }
            #endif
        }
        .buttonStyle(PlaylistMenuGlassPressStyle(reduceMotion: reduceMotion))
        .onHover { isHoveringClose = $0 }
    }

    @ViewBuilder
    private func sheetGlassButton(
        title: String,
        systemImage: String?,
        isProminent: Bool,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            if isProminent {
                Button(action: action) {
                    buttonLabel(title: title, systemImage: systemImage, prominentFallback: false)
                }
                .buttonStyle(.glassProminent)
                .tint(MusicTint.accent)
                .disabled(isDisabled)
            } else {
                Button(action: action) {
                    buttonLabel(title: title, systemImage: systemImage, prominentFallback: false)
                }
                .buttonStyle(.glass)
                .disabled(isDisabled)
            }
        } else {
            fallbackButton(
                title: title,
                systemImage: systemImage,
                isProminent: isProminent,
                isDisabled: isDisabled,
                action: action
            )
        }
        #else
        fallbackButton(
            title: title,
            systemImage: systemImage,
            isProminent: isProminent,
            isDisabled: isDisabled,
            action: action
        )
        #endif
    }

    private func buttonLabel(title: String, systemImage: String?, prominentFallback: Bool) -> some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 12.5, weight: prominentFallback ? .semibold : .medium))
        }
        .foregroundStyle(prominentFallback ? Color.white : Color.primary)
        .padding(.horizontal, 8)
        .frame(minHeight: 24)
    }

    private func fallbackButton(
        title: String,
        systemImage: String?,
        isProminent: Bool,
        isDisabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            buttonLabel(title: title, systemImage: systemImage, prominentFallback: isProminent)
                .padding(.horizontal, 7)
                .frame(height: 30)
                .background {
                    if isProminent {
                        Capsule().fill(MusicTint.accent.opacity(isDisabled ? 0.42 : 1.0))
                    } else {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay { Capsule().fill(Color.primary.opacity(0.04)) }
                    }
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            Color.white.opacity(isProminent ? 0.34 : (colorScheme == .dark ? 0.24 : 0.56)),
                            lineWidth: 0.65
                        )
                }
                .contentShape(.capsule)
        }
        .buttonStyle(PlaylistMenuGlassPressStyle(reduceMotion: reduceMotion))
        .disabled(isDisabled)
    }

    private func create() {
        let targetName = trimmedName
        guard !targetName.isEmpty else { return }
        let held = track
        let cat = catalog
        let lib = library
        Task {
            await cat.createCloudPlaylist(named: targetName, initialTrack: held, library: lib)
        }
        dismiss()
    }
}

private struct PlaylistMenuGlassPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(reduceMotion ? nil : DesktopNavigationMotion.buttonPressSpring, value: configuration.isPressed)
    }
}
