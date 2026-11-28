import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopPlaylistMenuItems: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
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
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    let track: any Playable
    @State private var name = ""

    var body: some View {
        VStack(spacing: 14) {
            Text(tr("新建云端歌单"))
                .font(.system(size: 15, weight: .semibold))

            Text(localized("《%@》将同步加入该汽水云端歌单。", track.displayTitle))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            TextField(tr("请输入歌单名称"), text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .onSubmit(create)

            HStack {
                Button(tr("取消")) { dismiss() }
                Button(tr("创建"), action: create)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 340)
    }

    private func create() {
        let targetName = name.trimmingCharacters(in: .whitespacesAndNewlines)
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
