import QipaoCore
import SwiftUI
import TelegramDesignSystem

struct DesktopTrackRow: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let track: any Playable
    let index: Int
    let tracks: [any Playable]
    var showsArtwork = false
    var source: String?
    var displayNumber: String?
    var isPicking = false
    var isSelected = false
    var onToggleSelect: (() -> Void)?
    var onRemove: ((any Playable) -> Void)?
    var onMoveToTop: (() -> Void)?
    var removeLabel: String = "从歌单移除"

    @State private var isHovered = false

    private var isCurrent: Bool {
        player.current?.uniqueId == track.uniqueId
    }

    private var isKept: Bool {
        library.isFavorite(track.uniqueId)
    }

    private var isAuditioning: Bool {
        player.auditionTrackID == track.uniqueId
    }

    var body: some View {
        HStack(spacing: 12) {
            if isPicking {
                Button {
                    onToggleSelect?()
                } label: {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSelected ? MusicTint.accent : Color.secondary)
                        .frame(width: 24)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    player.play(track, in: tracks)
                } label: {
                    ZStack {
                        if isHovered || isCurrent {
                            Image(systemName: isCurrent && player.isPlaying ? "waveform" : "play.fill")
                                .foregroundStyle(isCurrent ? MusicTint.accent : Color.primary)
                        } else {
                            Text(displayNumber ?? (index + 1).formatted())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 24)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
                }
                .buttonStyle(.plain)
                .help(localized("播放《%@》", track.displayTitle))
            }

            if showsArtwork {
                DesktopArtworkView(track: track, side: 42, cornerRadius: 6)
                    .frame(width: 42, height: 42)
                    .scaleEffect(isHovered ? 1.025 : 1)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(track.displayTitle)
                        .font(.system(size: 13.5, weight: isCurrent ? .semibold : .regular))
                        .foregroundStyle(isCurrent ? MusicTint.accent : Color.primary)
                        .lineLimit(1)

                    if track.isVideoMedia {
                        Text(track.qipaoMediaType == "mv" ? "MV" : tr("视频"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .overlay {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.75)
                            }
                    }

                    if track.isVIPTrack {
                        QipaoTrackVIPBadge()
                    }

                    if track.isAITrack {
                        QipaoTrackAIBadge()
                    } else if track.isOriginalTrack {
                        QipaoTrackOriginalBadge()
                    }
                }
                Text(track.displayPerformer)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            if let albumCol = source ?? track.albumSubtitle, !albumCol.isEmpty {
                Text(albumCol)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 190, alignment: .leading)
            }

            if track.isDownloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel(Text(tr("已下载")))
            }

            if isAuditioning || isHovered {
                Button {
                    player.toggleChorusAudition(track, in: tracks)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: isAuditioning && player.isPlaying ? "stop.fill" : "waveform")
                            .font(.system(size: 9, weight: .bold))
                        Text(isAuditioning ? "\(max(1, player.auditionRemainingSeconds))s" : tr("副歌"))
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(isAuditioning ? .white : Color.secondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(
                        isAuditioning ? AnyShapeStyle(MusicTint.accent) : AnyShapeStyle(Color.primary.opacity(0.06)),
                        in: .capsule
                    )
                }
                .buttonStyle(.plain)
                .help(tr(isAuditioning ? "停止副歌试听" : "试听 30 秒副歌高潮"))
            }

            Button {
                library.toggleFavorite(track)
            } label: {
                Image(systemName: isKept ? "heart.fill" : "heart")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isKept ? MusicTint.accent : .secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .opacity(isKept || isHovered ? 1 : 0)

            Text(clock(Double(track.duration ?? 0)))
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)

            rowMenu
                .opacity(isHovered || isCurrent ? 1 : 0.16)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: showsArtwork ? 54 : 46)
        .background(
            isSelected
                ? MusicTint.accent.opacity(0.085)
                : (isHovered ? Color.primary.opacity(0.045) : Color.clear),
            in: .rect(cornerRadius: 8)
        )
        .contentShape(.rect)
        .onTapGesture(count: 2) {
            if isPicking {
                onToggleSelect?()
            } else {
                player.play(track, in: tracks)
            }
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                if isPicking {
                    onToggleSelect?()
                }
            }
        )
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
        .contextMenu { rowMenuContent }
    }

    private var rowMenu: some View {
        Menu {
            rowMenuContent
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 28, height: 28)
                .contentShape(.circle)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder private var rowMenuContent: some View {
        Button(tr("立即播放"), systemImage: "play.fill") {
            player.play(track, in: tracks)
        }

        Button(tr(isAuditioning ? "停止副歌试听" : "试听 30 秒副歌高潮"), systemImage: "waveform") {
            player.toggleChorusAudition(track, in: tracks)
        }

        Button(tr("下一首播放"), systemImage: "text.line.first.and.arrowtriangle.forward") {
            player.playNext(track)
        }

        if !track.uniqueId.hasPrefix("local:") {
            Button(tr("开启相似歌曲漫游"), systemImage: "sparkles") {
                let held = track
                Task {
                    await model.catalog.startRelatedRadio(seedTrack: held, player: player, library: library)
                }
            }
        }

        Divider()

        Button(isKept ? tr("取消喜欢") : tr("喜欢"), systemImage: isKept ? "heart.slash" : "heart") {
            library.toggleFavorite(track)
        }

        Button(tr("不喜欢"), systemImage: "hand.thumbsdown") {
            Task { await model.catalog.dislike(track, player: player) }
        }

        if !track.isDownloaded && !track.uniqueId.hasPrefix("local:") {
            Button(tr("下载到本地"), systemImage: "arrow.down.circle") {
                let sound = player, held = track
                Task { await sound.download(held) }
            }
        }

        if let qTrack = track as? QipaoTrack {
            if let album = qTrack.album, !album.id.isEmpty {
                Button(tr("查看专辑《\(album.name)》"), systemImage: "square.stack") {
                    model.ui.navigate(to: .album(album))
                }
            }
            if let firstArtist = qTrack.artists?.first,
               (!firstArtist.id.isEmpty || firstArtist.isPureUserCreator) {
                let targetLabel = firstArtist.isPureUserCreator
                    ? tr("查看创作者「\(firstArtist.displayName)」")
                    : tr("查看歌手「\(firstArtist.displayName)」")
                Button(targetLabel, systemImage: firstArtist.isPureUserCreator ? "person.crop.circle" : "music.mic") {
                    model.catalog.navigateToArtistOrCreator(firstArtist, ui: model.ui)
                }
            }
            ForEach(Array(qTrack.extractedHashtags.prefix(2)), id: \.self) { tag in
                Button("#\(tag)", systemImage: "number") {
                    model.catalog.openHashtagTopic(tag, ui: model.ui)
                }
            }
            if let firstArt = qTrack.artists?.first {
                let targetID = firstArt.isPureUserCreator ? (firstArt.userInfo?.id ?? firstArt.id) : firstArt.id
                let targetType = firstArt.isPureUserCreator ? "user" : "artist"
                if !targetID.isEmpty {
                    let blocked = model.catalog.isEntityBlocked(targetID)
                    Button(
                        tr(blocked ? "移出黑名单" : (firstArt.isPureUserCreator ? "拉黑该创作者" : "拉黑该歌手")),
                        systemImage: blocked ? "hand.raised.slash" : "hand.raised"
                    ) {
                        let name = firstArt.displayName.isEmpty ? track.displayPerformer : firstArt.displayName
                        Task {
                            await model.catalog.setAccountBlocked(
                                id: targetID,
                                itemType: targetType,
                                name: name,
                                blocked: !blocked
                            )
                        }
                    }
                }
            }
        }

        if let onMoveToTop {
            Button(tr("置顶至歌单首位"), systemImage: "arrow.up.to.line") {
                onMoveToTop()
            }
        }

        Button(tr("查看歌曲评论"), systemImage: "bubble.left.and.bubble.right") {
            if player.current?.uniqueId != track.uniqueId {
                player.play(track, in: tracks)
            }
            model.ui.inspector = .comments
        }

        Button(tr("生成歌词海报…"), systemImage: "photo.artframe") {
            model.ui.openLyricPoster(for: track)
        }

        if !track.uniqueId.hasPrefix("local:") {
            Button(tr("复制分享口令"), systemImage: "square.and.arrow.up") {
                let held = track
                Task {
                    await model.catalog.copyShareLink(
                        itemType: "track",
                        itemID: held.uniqueId,
                        title: held.displayTitle,
                        subtitle: held.displayPerformer
                    )
                }
            }
        }

        Divider()
        DesktopPlaylistMenuItems(track: track)

        if let onRemove {
            Divider()
            Button(tr(removeLabel), systemImage: "minus.circle", role: .destructive) {
                onRemove(track)
            }
        }
    }

    private func clock(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(Int(time), 0)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
