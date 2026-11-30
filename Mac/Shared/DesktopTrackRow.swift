import QipaoCore
import SwiftUI
import TelegramDesignSystem

struct DesktopTrackRow: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    let track: any Playable
    let index: Int
    let tracks: [any Playable]
    var showsArtwork: Bool
    var source: String?
    var displayNumber: String?
    var isPicking: Bool
    var isSelected: Bool
    var onToggleSelect: (() -> Void)?
    var onRemove: ((any Playable) -> Void)?
    var onMoveToTop: (() -> Void)?
    var removeLabel: String
    var showsDivider: Bool

    @State private var isHovered = false
    @State private var isMenuHovered = false

    init(
        track: any Playable,
        index: Int,
        tracks: [any Playable],
        showsArtwork: Bool = false,
        source: String? = nil,
        displayNumber: String? = nil,
        isPicking: Bool = false,
        isSelected: Bool = false,
        onToggleSelect: (() -> Void)? = nil,
        onRemove: ((any Playable) -> Void)? = nil,
        onMoveToTop: (() -> Void)? = nil,
        removeLabel: String = "从歌单移除",
        showsDivider: Bool = true
    ) {
        self.track = track
        self.index = index
        self.tracks = tracks
        self.showsArtwork = showsArtwork
        self.source = source
        self.displayNumber = displayNumber
        self.isPicking = isPicking
        self.isSelected = isSelected
        self.onToggleSelect = onToggleSelect
        self.onRemove = onRemove
        self.onMoveToTop = onMoveToTop
        self.removeLabel = removeLabel
        self.showsDivider = showsDivider
    }

    private var isCurrent: Bool {
        player.current?.uniqueId == track.uniqueId
    }

    private var isKept: Bool {
        library.isFavorite(track.uniqueId)
    }

    private var isAuditioning: Bool {
        player.auditionTrackID == track.uniqueId
    }

    private var resolvedAlbumTitle: String? {
        if let explicitSource = source, !explicitSource.isEmpty {
            return explicitSource
        }
        if let subtitle = track.albumSubtitle, !subtitle.isEmpty {
            return subtitle
        }
        return nil
    }

    private var subtitleLine: String {
        let performer = track.displayPerformer
        guard let album = resolvedAlbumTitle, album != performer else {
            return performer
        }
        if performer.isEmpty {
            return album
        }
        return "\(performer) - \(album)"
    }

    private var dividerLeadingInset: CGFloat {
        if isPicking {
            return showsArtwork ? 96 : 50
        }
        if showsArtwork {
            return displayNumber != nil ? 94 : 64
        }
        return 50
    }

    var body: some View {
        HStack(spacing: 11) {
            leadingControlOrArtwork

            titleAndMetadataColumn

            Spacer(minLength: 10)

            trailingActionsAndDuration
        }
        .padding(.horizontal, 10)
        .padding(.vertical, showsArtwork ? 6 : 5)
        .frame(minHeight: showsArtwork ? 56 : 46)
        .background {
            rowHoverGlassBackground
        }
        .overlay(alignment: .bottom) {
            if showsDivider && !isHovered && !isSelected {
                Rectangle()
                    .fill(Color.primary.opacity(0.075))
                    .frame(height: TelegramGeometry.hairline(displayScale: displayScale))
                    .padding(.leading, dividerLeadingInset)
                    .padding(.trailing, 10)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(.rect)
        .onTapGesture(count: 2) {
            if isPicking {
                onToggleSelect?()
            } else {
                triggerPlayOrToggle()
            }
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                if isPicking {
                    onToggleSelect?()
                }
            }
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu { rowMenuContent }
    }

    @ViewBuilder
    private var leadingControlOrArtwork: some View {
        if isPicking {
            Button {
                onToggleSelect?()
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? MusicTint.accent : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(
                QipaoGlassCircleButtonStyle(
                    size: 28,
                    tint: isSelected ? MusicTint.accent : nil,
                    isSelected: isSelected,
                    showsShadow: false
                )
            )
            .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: isSelected)

            if showsArtwork {
                artworkThumbnail(allowsOverlayPlay: false)
            }
        } else if showsArtwork {
            if let displayNumber {
                Text(displayNumber)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(isCurrent ? MusicTint.accent : .secondary)
                    .contentTransition(.numericText())
                    .frame(width: 24, alignment: .center)
            }

            artworkThumbnail(allowsOverlayPlay: true)
        } else {
            Button {
                triggerPlayOrToggle()
            } label: {
                ZStack {
                    if isHovered {
                        Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(isCurrent ? MusicTint.accent : Color.primary)
                            .contentTransition(.symbolEffect(.replace))
                    } else if isCurrent {
                        QipaoPlayingWaveformView(isPlaying: player.isPlaying, height: 12)
                    } else {
                        Text(displayNumber ?? (index + 1).formatted())
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                }
                .frame(width: 28, height: 28)
                .contentShape(.rect)
            }
            .buttonStyle(QipaoTactileRowIconButtonStyle())
            .help(localized("播放《%@》", track.displayTitle))
        }
    }

    private func artworkThumbnail(allowsOverlayPlay: Bool) -> some View {
        let artSide = QipaoGlassTokens.trackRowArtworkSide
        let artRadius = QipaoGlassTokens.trackRowArtworkRadius

        return ZStack {
            DesktopArtworkView(track: track, side: artSide, cornerRadius: artRadius)
                .frame(width: artSide, height: artSide)

            if allowsOverlayPlay && isHovered {
                RoundedRectangle(cornerRadius: artRadius, style: .continuous)
                    .fill(Color.black.opacity(0.38))
                    .frame(width: artSide, height: artSide)
                    .allowsHitTesting(false)

                Button {
                    triggerPlayOrToggle()
                } label: {
                    Image(systemName: isCurrent && player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: artSide, height: artSide)
                        .contentShape(.rect)
                }
                .buttonStyle(QipaoTactileRowIconButtonStyle())
                .help(localized("播放《%@》", track.displayTitle))
            }
        }
        .frame(width: artSide, height: artSide)
    }

    private var titleAndMetadataColumn: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(track.displayTitle)
                    .font(.system(size: 13.5, weight: isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? MusicTint.accent : Color.primary)
                    .lineLimit(1)

                if isCurrent && isHovered {
                    QipaoPlayingWaveformView(isPlaying: player.isPlaying, height: 11, barWidth: 2.0, spacing: 1.6)
                }

                if track.qipaoMediaType == "mv" {
                    Text("MV")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                        .frame(height: 13.5)
                        .background(Color.primary.opacity(0.09), in: .rect(cornerRadius: 3, style: .continuous))
                }

                if track.isVIPTrack {
                    QipaoTrackVIPBadge()
                }

                if track.isAITrack {
                    QipaoTrackAIBadge()
                }
            }

            HStack(spacing: 4.5) {
                if track.isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel(Text(tr("已下载")))
                }

                Text(subtitleLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var trailingActionsAndDuration: some View {
        HStack(spacing: 8) {
            if !isPicking && (isHovered || isAuditioning) {
                Button {
                    player.toggleChorusAudition(track, in: tracks)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: isAuditioning && player.isPlaying ? "stop.fill" : "waveform")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(isAuditioning ? "\(max(1, player.auditionRemainingSeconds))s" : tr("副歌"))
                            .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .foregroundStyle(isAuditioning ? MusicTint.onAccent : Color.secondary)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 3)
                    .background(
                        isAuditioning ? AnyShapeStyle(MusicTint.accent) : AnyShapeStyle(Color.primary.opacity(0.08)),
                        in: .capsule
                    )
                }
                .buttonStyle(QipaoTactileRowIconButtonStyle())
                .help(tr(isAuditioning ? "停止副歌试听" : "试听 30 秒副歌高潮"))
            }

            if !isPicking && (isHovered || isKept) {
                Button {
                    library.toggleFavorite(track)
                } label: {
                    Image(systemName: isKept ? "heart.fill" : "heart")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isKept ? Color.primary : Color.secondary)
                        .frame(width: 24, height: 24)
                        .contentShape(.circle)
                }
                .buttonStyle(QipaoTactileRowIconButtonStyle())
                .symbolEffect(.bounce, options: reduceMotion ? .nonRepeating : .default, value: isKept)
                .help(isKept ? tr("取消喜欢") : tr("喜欢"))
            }

            if !isPicking && isHovered {
                rowMenu
            } else {
                trailingWaveformOrDuration
            }
        }
    }

    @ViewBuilder
    private var trailingWaveformOrDuration: some View {
        ZStack(alignment: .trailing) {
            if isCurrent && !isHovered && showsArtwork {
                QipaoPlayingWaveformView(isPlaying: player.isPlaying)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                Text(clock(Double(track.duration ?? 0)))
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(.secondary.opacity(0.82))
                    .contentTransition(.numericText())
            }
        }
        .frame(minWidth: 40, alignment: .trailing)
    }

    @ViewBuilder
    private var rowHoverGlassBackground: some View {
        let radius = QipaoGlassTokens.trackRowHoverRadius
        if isSelected {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.primary.opacity(0.10))
        } else if isHovered {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        } else {
            Color.clear
        }
    }

    private var rowMenu: some View {
        Menu {
            rowMenuContent
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isMenuHovered ? .primary : .secondary)
                .frame(width: 38, height: 28, alignment: .trailing)
                .contentShape(.rect)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(.primary)
        .onHover { isMenuHovered = $0 }
    }

    private func triggerPlayOrToggle() {
        if isCurrent {
            player.toggle()
        } else {
            player.play(track, in: tracks)
        }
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
                let resolvedUserID = firstArt.userInfo?.id ?? firstArt.id
                let targetID = firstArt.isPureUserCreator ? resolvedUserID : firstArt.id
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

private struct QipaoTactileRowIconButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.72 : 1.0)
            .animation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0.0), value: configuration.isPressed)
    }
}
