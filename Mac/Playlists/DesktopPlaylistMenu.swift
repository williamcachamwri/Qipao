import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

struct DesktopPlaylistMenuItems: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var catalog: QishuiCatalogController
    let track: any Playable

    var body: some View {
        Button("新建歌单…", systemImage: "plus") {
            model.ui.playlistTarget = DesktopPlaylistTarget(track: track)
        }

        if !catalog.cloudPlaylists.isEmpty && !track.uniqueId.hasPrefix("local:") {
            ForEach(catalog.cloudPlaylists.prefix(12)) { cloudList in
                Button(localized("收藏到歌单「%@」", cloudList.title)) {
                    let pid = cloudList.id
                    let held = track
                    let cat = catalog
                    Task { await cat.addTrack(held, toCloudPlaylist: pid) }
                }
            }
        }

        ForEach(library.playlists) { list in
            Button(localized("添加到本机歌单「%@」", list.name)) {
                library.add(track, to: list.id)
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
            Text("新建歌单")
                .font(.system(size: 15, weight: .semibold))

            Text(localized("《%@》将作为首支歌曲加入该歌单。", track.displayTitle))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            TextField("请输入歌单名称", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .onSubmit(create)

            HStack {
                Button("取消") { dismiss() }
                Button("创建", action: create)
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
