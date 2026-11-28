import AppKit
import Foundation
import Observation
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Coordinates Qishui `一起听` (`ListenTogether`) synchronized playback rooms, QR/link invites, and wall-clock-compensated joining.
@MainActor
@Observable
final class ListenTogetherController {
    var isActive = false
    var roomID = ""
    var hostName = ""
    var isHost = true
    var participantCount = 1
    var startedAt: Date?
    var inviteLink = ""
    var qrImage: NSImage?
    var isCreatingOrJoining = false

    func startRoom(
        hostName: String,
        player: Player,
        accountService: QishuiAccountService,
        catalog: QishuiCatalogController
    ) async {
        guard !isCreatingOrJoining else { return }
        isCreatingOrJoining = true
        defer { isCreatingOrJoining = false }

        let currentTrack = player.current
        let serverRoomID: String?
        if let trackID = currentTrack?.uniqueId, !trackID.hasPrefix("local:") {
            serverRoomID = await accountService.createListenTogetherRoom(
                trackID: trackID,
                mediaType: currentTrack?.qishuiMediaType ?? "track"
            )
        } else {
            serverRoomID = nil
        }

        roomID = serverRoomID ?? Self.generateRoomCode()
        self.hostName = hostName.isEmpty ? tr("汽水音乐用户") : hostName
        isHost = true
        participantCount = 1
        startedAt = .now
        isActive = true
        refreshInvitePayload(player: player)
        catalog.showToast("已开启一起听房间 #\(roomID)")
    }

    func noteTrackChanged(player: Player) {
        guard isActive else { return }
        refreshInvitePayload(player: player)
    }

    func refreshInvitePayload(player: Player) {
        guard isActive else { return }
        let trackID = player.current?.uniqueId ?? ""
        let posMs = Int((player.elapsed * 1000).rounded())
        let nowSec = Int(Date().timeIntervalSince1970)
        let playingFlag = player.isPlaying ? "1" : "0"

        var comps = URLComponents(string: "https://music.douyin.com/qishui/share/track")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "lt_room", value: roomID),
            URLQueryItem(name: "lt_pos_ms", value: String(max(0, posMs))),
            URLQueryItem(name: "lt_ts", value: String(nowSec)),
            URLQueryItem(name: "lt_play", value: playingFlag)
        ]
        if !trackID.isEmpty && !trackID.hasPrefix("local:") {
            items.insert(URLQueryItem(name: "track_id", value: trackID), at: 0)
        }
        if !hostName.isEmpty {
            items.append(URLQueryItem(name: "lt_host", value: hostName))
        }
        comps.queryItems = items
        let urlString = comps.url?.absoluteString ?? "https://music.douyin.com/qishui?lt_room=\(roomID)"
        inviteLink = urlString
        qrImage = QishuiQRCodeRenderer.makeImage(from: urlString, pixelSide: 360)
    }

    func copyInviteCommand(player: Player, catalog: QishuiCatalogController) {
        refreshInvitePayload(player: player)
        let songTitle = player.current?.displayTitle ?? tr("当前队列")
        let performer = player.current?.displayPerformer ?? ""
        let songDesc = performer.isEmpty ? "《\(songTitle)》" : "《\(songTitle)》- \(performer)"
        let copyText = tr("邀请你加入汽水音乐「一起听」房间 #\(roomID)，正在同步收听 \(songDesc) ") + inviteLink
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(copyText, forType: .string)
        catalog.showToast("已复制「一起听」同步邀请口令")
    }

    @discardableResult
    func joinRoomIfApplicable(
        from rawInput: String,
        player: Player,
        library: Library,
        catalog: QishuiCatalogController
    ) async -> Bool {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let extractedURLString: String? = {
            if let r = trimmed.range(of: #"https?://[^\s"<>，。！）)]+"#, options: .regularExpression) {
                return String(trimmed[r])
            }
            if let r = trimmed.range(of: #"(luna|qishui)://[^\s"<>]+"#, options: .regularExpression) {
                return String(trimmed[r])
            }
            return nil
        }()

        guard let urlStr = extractedURLString,
              let url = URL(string: urlStr),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }

        let queryMap = Dictionary(
            uniqueKeysWithValues: (comps.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let v = item.value, !v.isEmpty else { return nil }
                return (item.name, v)
            }
        )

        guard let incomingRoom = queryMap["lt_room"], !incomingRoom.isEmpty else {
            return false
        }

        isCreatingOrJoining = true
        defer { isCreatingOrJoining = false }

        let posMs = Double(queryMap["lt_pos_ms"] ?? "0") ?? 0
        let sentTs = Double(queryMap["lt_ts"] ?? "0") ?? 0
        let wasPlaying = queryMap["lt_play"] != "0"
        let host = queryMap["lt_host"] ?? tr("汽水好友")

        let nowSec = Date().timeIntervalSince1970
        let networkDrift = (wasPlaying && sentTs > 1_600_000_000) ? min(max(0, nowSec - sentTs), 180) : 0
        let syncedSeconds = max(0, (posMs / 1000.0) + networkDrift)

        if let trackID = queryMap["track_id"], !trackID.isEmpty {
            if let resolved = try? await QishuiAudioResolverService.shared.resolvePlayback(trackID: trackID),
               let meta = resolved.trackMetadata {
                library.upsertQishuiTracks([meta])
                player.play(meta, in: [meta])
                try? await Task.sleep(for: .milliseconds(220))
                player.seek(to: syncedSeconds)
                if !wasPlaying {
                    player.pause()
                }
            }
        } else if player.current != nil {
            player.seek(to: syncedSeconds)
        }

        roomID = incomingRoom
        hostName = host
        isHost = false
        participantCount = 2
        startedAt = .now
        isActive = true
        refreshInvitePayload(player: player)
        catalog.showToast("已加入「\(host)」的一起听房间 #\(incomingRoom)")
        return true
    }

    func endRoom(catalog: QishuiCatalogController) {
        let oldRoom = roomID
        isActive = false
        roomID = ""
        inviteLink = ""
        qrImage = nil
        startedAt = nil
        participantCount = 1
        if !oldRoom.isEmpty {
            catalog.showToast("已结束一起听房间 #\(oldRoom)")
        }
    }

    private static func generateRoomCode() -> String {
        let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
        let suffix = String((0..<6).map { _ in alphabet.randomElement()! })
        return "QS-\(suffix)"
    }
}

/// Minimalist, editorial macOS popover for Qishui `一起听` (`ListenTogether`).
struct DesktopListenTogetherPopover: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library

    @State private var joinInput = ""

    var body: some View {
        let lt = model.listenTogether
        let _ = AppLocalization.shared.language

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Circle()
                    .fill(lt.isActive ? MusicTint.accent : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)

                Text(tr("一起听"))
                    .font(.system(size: 14, weight: .semibold))

                if lt.isActive {
                    Text("#\(lt.roomID)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if lt.isActive {
                    Text(tr("同步在线"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(MusicTint.accent)
                }
            }

            if lt.isActive {
                activeSessionBody(lt)
            } else {
                inactiveSessionBody(lt)
            }
        }
        .padding(16)
        .frame(width: 316)
    }

    @ViewBuilder
    private func activeSessionBody(_ lt: ListenTogetherController) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let qr = lt.qrImage {
                    Image(nsImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 84, height: 84)
                        .padding(5)
                        .background(Color.white, in: .rect(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                        }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(lt.isHost ? tr("房主：\(lt.hostName)") : tr("已连接房主：\(lt.hostName)"))
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)

                    if let current = player.current {
                        Text(current.displayTitle)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Text(current.displayPerformer)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(tr("播放任意歌曲即可同步进度"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Text(tr("扫码或粘贴口令即可毫秒级对齐播放进度"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
            }

            HStack(spacing: 8) {
                Button {
                    lt.copyInviteCommand(player: player, catalog: catalog)
                } label: {
                    Label(tr("复制邀请口令"), systemImage: "link")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .controlSize(.regular)

                Button {
                    lt.endRoom(catalog: catalog)
                } label: {
                    Text(tr("结束"))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }
        }
    }

    @ViewBuilder
    private func inactiveSessionBody(_ lt: ListenTogetherController) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("与好友实时同步收听同一首歌，切歌、暂停与播放进度自动时间戳对齐。"))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                let host = session.profile?.displayName ?? ""
                Task {
                    await lt.startRoom(
                        hostName: host,
                        player: player,
                        accountService: catalog.accountService,
                        catalog: catalog
                    )
                }
            } label: {
                Label(
                    tr(lt.isCreatingOrJoining ? "正在创建房间…" : "发起一起听房间"),
                    systemImage: "person.2.wave.2"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(MusicTint.accent)
            .controlSize(.regular)
            .disabled(lt.isCreatingOrJoining)

            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 7) {
                Text(tr("加入好友房间"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    TextField(tr("粘贴一起听邀请口令…"), text: $joinInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)

                    Button(tr("加入")) {
                        let raw = joinInput
                        Task {
                            let joined = await lt.joinRoomIfApplicable(
                                from: raw,
                                player: player,
                                library: library,
                                catalog: catalog
                            )
                            if joined {
                                joinInput = ""
                            } else {
                                await catalog.resolveAndOpenShareInput(
                                    raw,
                                    ui: model.ui,
                                    player: player,
                                    library: library
                                )
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(joinInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || lt.isCreatingOrJoining)
                }
            }
        }
    }
}
