import AppKit
import Foundation
import Observation
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// Coordinates Qipao `好友一起听` (`mate/room`) cloud rooms, live member polling, QR/link invites, and wall-clock-compensated joining.
@MainActor
@Observable
final class ListenTogetherController {
    var isActive = false
    var roomID = ""
    var hostName = ""
    var isHost = true
    var participantCount = 1
    var members: [QipaoUserProfile] = []
    var startedAt: Date?
    var officialShareLink: String?
    var inviteLink = ""
    var qrImage: NSImage?
    var isCreatingOrJoining = false

    @ObservationIgnored private var pollTask: Task<Void, Never>?

    func startRoom(
        hostName: String,
        player: Player,
        accountService: QipaoAccountService,
        catalog: QipaoCatalogController
    ) async {
        guard !isCreatingOrJoining else { return }
        isCreatingOrJoining = true
        defer { isCreatingOrJoining = false }

        let currentTrack = player.current
        let resolvedTrackID: String = {
            if let tid = currentTrack?.uniqueId, !tid.isEmpty, !tid.hasPrefix("local:"), !tid.hasPrefix("aicreate_") {
                return tid
            }
            return catalog.feedTracks.first?.id ?? catalog.likedTracks.first?.id ?? ""
        }()
        let resolvedMediaType = currentTrack?.qipaoMediaType ?? "track"

        var createdRoom: QipaoListenTogetherRoom?
        if !resolvedTrackID.isEmpty {
            createdRoom = await accountService.createListenTogetherRoomFull(
                trackID: resolvedTrackID,
                mediaType: resolvedMediaType
            )
        }

        roomID = (createdRoom?.roomID.isEmpty == false) ? createdRoom!.roomID : Self.generateRoomCode()
        officialShareLink = createdRoom?.shareLink
        members = createdRoom?.members ?? []
        self.hostName = hostName.isEmpty ? tr("汽水音乐用户") : hostName
        isHost = true
        participantCount = max(1, members.count)
        startedAt = .now
        isActive = true
        refreshInvitePayload(player: player)
        startRoomPolling(accountService: accountService)
        catalog.showToast("已开启好友一起听房间 #\(roomID)")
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

        let baseURLString = officialShareLink ?? "https://music.douyin.com/qishui/share/mate_room"
        var comps = URLComponents(string: baseURLString) ?? URLComponents(string: "https://music.douyin.com/qishui/share/mate_room")!
        var items = (comps.queryItems ?? []).filter {
            !["mate_room_id", "lt_room", "lt_pos_ms", "lt_ts", "lt_play", "track_id", "lt_host"].contains($0.name)
        }
        items.insert(URLQueryItem(name: "mate_room_id", value: roomID), at: 0)
        items.append(URLQueryItem(name: "lt_room", value: roomID))
        items.append(URLQueryItem(name: "lt_pos_ms", value: String(max(0, posMs))))
        items.append(URLQueryItem(name: "lt_ts", value: String(nowSec)))
        items.append(URLQueryItem(name: "lt_play", value: playingFlag))
        if !trackID.isEmpty && !trackID.hasPrefix("local:") && !trackID.hasPrefix("aicreate_") {
            items.append(URLQueryItem(name: "track_id", value: trackID))
        }
        if !hostName.isEmpty {
            items.append(URLQueryItem(name: "lt_host", value: hostName))
        }
        comps.queryItems = items
        let urlString = comps.url?.absoluteString ?? "https://music.douyin.com/qishui/share/mate_room?mate_room_id=\(roomID)"
        inviteLink = urlString
        qrImage = QipaoQRCodeRenderer.makeImage(from: urlString, pixelSide: 360)
    }

    func copyInviteCommand(player: Player, catalog: QipaoCatalogController) {
        refreshInvitePayload(player: player)
        let songTitle = player.current?.displayTitle ?? tr("当前队列")
        let performer = player.current?.displayPerformer ?? ""
        let songDesc = performer.isEmpty ? "《\(songTitle)》" : "《\(songTitle)》- \(performer)"
        let copyText = tr("邀请你加入汽水音乐「好友一起听」房间 #\(roomID)，正在同步收听 \(songDesc) ") + inviteLink
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(copyText, forType: .string)
        catalog.showToast("已复制「好友一起听」官方房间邀请口令")
    }

    @discardableResult
    func joinRoomIfApplicable(
        from rawInput: String,
        player: Player,
        library: Library,
        catalog: QipaoCatalogController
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

        var incomingRoom: String?
        var queryMap: [String: String] = [:]
        if let urlStr = extractedURLString,
           let url = URL(string: urlStr),
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            queryMap = Dictionary(
                uniqueKeysWithValues: (comps.queryItems ?? []).compactMap { item -> (String, String)? in
                    guard let v = item.value, !v.isEmpty else { return nil }
                    return (item.name, v)
                }
            )
            incomingRoom = queryMap["mate_room_id"] ?? queryMap["lt_room"] ?? queryMap["room_id"]
        } else if trimmed.allSatisfy(\.isNumber), trimmed.count >= 12 {
            incomingRoom = trimmed
        }

        guard let incomingRoom, !incomingRoom.isEmpty else {
            return false
        }

        isCreatingOrJoining = true
        defer { isCreatingOrJoining = false }

        let roomInfo = await catalog.accountService.getListenTogetherRoomInfo(roomID: incomingRoom)
        let posMs = Double(queryMap["lt_pos_ms"] ?? "0") ?? 0
        let sentTs = Double(queryMap["lt_ts"] ?? "0") ?? 0
        let wasPlaying = queryMap["lt_play"] != "0"
        let host = roomInfo?.members.first?.displayName
            ?? queryMap["lt_host"]
            ?? tr("汽水好友")

        let nowSec = Date().timeIntervalSince1970
        let networkDrift = (wasPlaying && sentTs > 1_600_000_000) ? min(max(0, nowSec - sentTs), 180) : 0
        let syncedSeconds = max(0, (posMs / 1000.0) + networkDrift)

        if let trackID = queryMap["track_id"], !trackID.isEmpty {
            if let resolved = try? await QipaoAudioResolverService.shared.resolvePlayback(trackID: trackID),
               let meta = resolved.trackMetadata {
                library.upsertQipaoTracks([meta])
                player.play(meta, in: [meta])
                try? await Task.sleep(for: .milliseconds(220))
                player.seek(to: syncedSeconds)
                if !wasPlaying {
                    player.pause()
                }
            }
        } else if syncedSeconds > 0, player.current != nil {
            player.seek(to: syncedSeconds)
        }

        roomID = incomingRoom
        officialShareLink = roomInfo?.shareLink
        members = roomInfo?.members ?? []
        hostName = host
        isHost = false
        participantCount = max(2, members.count)
        startedAt = .now
        isActive = true
        refreshInvitePayload(player: player)
        startRoomPolling(accountService: catalog.accountService)
        catalog.showToast("已加入「\(host)」的一起听房间 #\(incomingRoom)")
        return true
    }

    func endRoom(catalog: QipaoCatalogController) {
        pollTask?.cancel()
        pollTask = nil
        let oldRoom = roomID
        isActive = false
        roomID = ""
        officialShareLink = nil
        members = []
        inviteLink = ""
        qrImage = nil
        startedAt = nil
        participantCount = 1
        if !oldRoom.isEmpty {
            catalog.showToast("已结束一起听房间 #\(oldRoom)")
        }
    }

    private func startRoomPolling(accountService: QipaoAccountService) {
        pollTask?.cancel()
        let activeID = roomID
        guard !activeID.isEmpty, !activeID.hasPrefix("QS-") else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(6))
                guard !Task.isCancelled else { break }
                guard let self, self.isActive, self.roomID == activeID else { break }
                if let latest = await accountService.getListenTogetherRoomInfo(roomID: activeID) {
                    if !latest.members.isEmpty {
                        self.members = latest.members
                        self.participantCount = max(self.isHost ? 1 : 2, latest.members.count)
                    }
                    if let link = latest.shareLink, !link.isEmpty, self.officialShareLink == nil {
                        self.officialShareLink = link
                    }
                }
            }
        }
    }

    private static func generateRoomCode() -> String {
        let alphabet = Array("23456789ABCDEFGHJKLMNPQRSTUVWXYZ")
        let suffix = String((0..<6).map { _ in alphabet.randomElement()! })
        return "QS-\(suffix)"
    }
}

/// Minimalist, editorial macOS popover for Qipao `好友一起听` (`ListenTogether`).
struct DesktopListenTogetherPopover: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library

    @State private var joinInput = ""

    var body: some View {
        let lt = model.listenTogether
        let _ = AppLocalization.shared.language

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                Text(tr("好友一起听"))
                    .font(.system(size: 14, weight: .semibold))

                if lt.isActive {
                    Text("#\(lt.roomID.suffix(8))")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if lt.isActive {
                    Text(tr("\(lt.participantCount) 人在线"))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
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
        .frame(width: 326)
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

                    if !lt.members.isEmpty {
                        HStack(spacing: -5) {
                            ForEach(lt.members.prefix(5)) { member in
                                DesktopArtworkView(url: member.bestAvatarURL, side: 20, cornerRadius: 10)
                                    .frame(width: 20, height: 20)
                                    .clipShape(.circle)
                                    .overlay {
                                        Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5)
                                    }
                            }
                        }
                        .padding(.top, 2)
                    } else {
                        Text(tr("使用汽水音乐手机端扫码或粘贴口令加入"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                            .lineLimit(2)
                    }
                }
            }

            PlayerLiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        lt.copyInviteCommand(player: player, catalog: catalog)
                    } label: {
                        Label(tr("复制邀请口令"), systemImage: "link")
                            .font(.system(size: 12.5, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(
                        PlayerGlassCapsuleButtonStyle(
                            tint: MusicTint.accent,
                            isProminent: true,
                            horizontalPadding: 14,
                            verticalPadding: 7
                        )
                    )

                    Button {
                        lt.endRoom(catalog: catalog)
                    } label: {
                        Text(tr("结束"))
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .buttonStyle(
                        PlayerGlassCapsuleButtonStyle(
                            horizontalPadding: 14,
                            verticalPadding: 7
                        )
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func inactiveSessionBody(_ lt: ListenTogetherController) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("创建汽水音乐官方云端房间，支持手机端扫码加入或桌面端粘贴口令毫秒级同步收听。"))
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
                    tr(lt.isCreatingOrJoining ? "正在创建云端房间…" : "发起好友一起听房间"),
                    systemImage: "person.2.wave.2"
                )
                .font(.system(size: 13, weight: .semibold))
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(
                PlayerGlassCapsuleButtonStyle(
                    tint: MusicTint.accent,
                    isProminent: true,
                    horizontalPadding: 14,
                    verticalPadding: 8
                )
            )
            .disabled(lt.isCreatingOrJoining)

            Divider().opacity(0.6)

            VStack(alignment: .leading, spacing: 7) {
                Text(tr("加入好友房间"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    TextField(tr("粘贴 mate_room 链接或房间号…"), text: $joinInput)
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
                                    library: library,
                                    listenTogether: lt
                                )
                            }
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .buttonStyle(
                        PlayerGlassCapsuleButtonStyle(
                            tint: MusicTint.accent,
                            horizontalPadding: 11,
                            verticalPadding: 4.5
                        )
                    )
                    .disabled(joinInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || lt.isCreatingOrJoining)
                }
            }
        }
    }
}
