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
        Button("Danh sách mới…", systemImage: "plus") {
            model.ui.playlistTarget = DesktopPlaylistTarget(track: track)
        }

        if !catalog.cloudPlaylists.isEmpty && !track.uniqueId.hasPrefix("local:") {
            ForEach(catalog.cloudPlaylists.prefix(12)) { cloudList in
                Button(localized("Thêm vào “%@” (Qishui)", cloudList.title)) {
                    let pid = cloudList.id
                    let held = track
                    let cat = catalog
                    Task { await cat.addTrack(held, toCloudPlaylist: pid) }
                }
            }
        }

        ForEach(library.playlists) { list in
            Button(localized("Thêm vào “%@”", list.name)) {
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
            Text("Danh sách mới")
                .font(.system(size: 15, weight: .semibold))

            Text(localized("“%@” sẽ là bài đầu tiên của danh sách vừa tạo.", track.displayTitle))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            TextField("Tên danh sách", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .onSubmit(create)

            HStack {
                Button("Huỷ") { dismiss() }
                Button("Tạo", action: create)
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
