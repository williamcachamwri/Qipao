import Combine
import Observation
import QipaoCore
import SwiftUI
import QipaoDesignSystem

/// 将播放器与曲库的高频广播收敛为按属性精确追踪的轻量观察器，避免未播放行重算视图体。
@MainActor
@Observable
final class DesktopTrackRowStateObserver {
    private static var instances: [ObjectIdentifier: DesktopTrackRowStateObserver] = [:]

    static func shared(player: Player, library: Library) -> DesktopTrackRowStateObserver {
        let key = ObjectIdentifier(player)
        if let existing = instances[key] {
            return existing
        }
        let created = DesktopTrackRowStateObserver(player: player, library: library)
        instances[key] = created
        return created
    }

    private(set) var currentTrackID: String?
    private(set) var isPlaying: Bool
    private(set) var auditionTrackID: String?
    private(set) var auditionRemainingSeconds: Int
    private(set) var favoriteIDs: Set<String>

    @ObservationIgnored private var observedFavoritesVersion: UInt64
    @ObservationIgnored private var cancellables: Set<AnyCancellable> = []

    private init(player: Player, library: Library) {
        self.currentTrackID = player.current?.uniqueId
        self.isPlaying = player.isPlaying
        self.auditionTrackID = player.auditionTrackID
        self.auditionRemainingSeconds = player.auditionRemainingSeconds
        self.favoriteIDs = library.favoriteIDs
        self.observedFavoritesVersion = library.favoritesVersion

        player.$current
            .sink { [weak self] nextTrack in
                let nextID = nextTrack?.uniqueId
                if self?.currentTrackID != nextID {
                    self?.currentTrackID = nextID
                }
            }
            .store(in: &cancellables)

        player.$isPlaying
            .sink { [weak self] playing in
                if self?.isPlaying != playing {
                    self?.isPlaying = playing
                }
            }
            .store(in: &cancellables)

        player.$auditionTrackID
            .sink { [weak self] audID in
                if self?.auditionTrackID != audID {
                    self?.auditionTrackID = audID
                }
            }
            .store(in: &cancellables)

        player.$auditionRemainingSeconds
            .sink { [weak self] remaining in
                if self?.auditionRemainingSeconds != remaining {
                    self?.auditionRemainingSeconds = remaining
                }
            }
            .store(in: &cancellables)

        library.objectWillChange
            .sink { [weak self, weak library] _ in
                Task { @MainActor [weak self, weak library] in
                    guard let self, let library else { return }
                    if self.observedFavoritesVersion != library.favoritesVersion {
                        self.observedFavoritesVersion = library.favoritesVersion
                        self.favoriteIDs = library.favoriteIDs
                    }
                }
            }
            .store(in: &cancellables)
    }

    func syncFavoritesImmediately(from library: Library) {
        if observedFavoritesVersion != library.favoritesVersion {
            observedFavoritesVersion = library.favoritesVersion
            favoriteIDs = library.favoriteIDs
        }
    }
}

/// 桌面端曲目列表行，隔离播放时钟刷新并按需懒挂载悬停操作控件。
struct DesktopTrackRow: View {
    @Environment(DesktopAppModel.self) private var model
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

    private let trackID: String
    private let subtitleText: String
    private let durationText: String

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
        self.trackID = track.uniqueId
        self.subtitleText = Self.makeSubtitle(track: track, source: source)
        self.durationText = Self.formatClock(Double(track.duration ?? 0))
    }

    private var stateObserver: DesktopTrackRowStateObserver {
        DesktopTrackRowStateObserver.shared(player: model.player, library: model.library)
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
        let observer = stateObserver
        HStack(spacing: 11) {
            leadingControlOrArtwork(observer: observer)

            titleAndMetadataColumn(observer: observer)

            Spacer(minLength: 10)

            trailingActionsAndDuration(observer: observer)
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
                    .frame(height: QipaoGeometry.hairline(displayScale: displayScale))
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
            if !hovering && isMenuHovered {
                isMenuHovered = false
            }
        }
        .contextMenu { rowMenuContent }
    }

    @ViewBuilder
    private func leadingControlOrArtwork(observer: DesktopTrackRowStateObserver) -> some View {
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
                artworkThumbnail(allowsOverlayPlay: false, observer: observer)
            }
        } else if showsArtwork {
            if let displayNumber {
                TrackRowDisplayNumberLeaf(
                    displayNumber: displayNumber,
                    trackID: trackID,
                    observer: observer
                )
            }

            artworkThumbnail(allowsOverlayPlay: true, observer: observer)
        } else {
            TrackRowLeadingIndexButtonLeaf(
                trackID: trackID,
                trackTitle: track.displayTitle,
                fallbackNumber: displayNumber ?? (index + 1).formatted(),
                isHovered: isHovered,
                observer: observer,
                onActivate: triggerPlayOrToggle
            )
        }
    }

    private func artworkThumbnail(allowsOverlayPlay: Bool, observer: DesktopTrackRowStateObserver) -> some View {
        let artSide = QipaoGlassTokens.trackRowArtworkSide
        let artRadius = QipaoGlassTokens.trackRowArtworkRadius

        return ZStack {
            DesktopArtworkView(track: track, side: artSide, cornerRadius: artRadius)
                .frame(width: artSide, height: artSide)

            if allowsOverlayPlay && isHovered {
                TrackRowPlayOverlayLeaf(
                    trackID: trackID,
                    trackTitle: track.displayTitle,
                    artSide: artSide,
                    artRadius: artRadius,
                    observer: observer,
                    onActivate: triggerPlayOrToggle
                )
            }
        }
        .frame(width: artSide, height: artSide)
    }

    private func titleAndMetadataColumn(observer: DesktopTrackRowStateObserver) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                TrackRowTitleLeaf(
                    title: track.displayTitle,
                    trackID: trackID,
                    isHovered: isHovered,
                    observer: observer
                )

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
                        .equatable()
                }

                if track.isAITrack {
                    QipaoTrackAIBadge()
                        .equatable()
                }
            }

            HStack(spacing: 4.5) {
                if track.isDownloaded {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                        .accessibilityLabel(Text(tr("已下载")))
                }

                Text(subtitleText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private func trailingActionsAndDuration(observer: DesktopTrackRowStateObserver) -> some View {
        HStack(spacing: 8) {
            if !isPicking {
                TrackRowAuditionLeaf(
                    track: track,
                    trackID: trackID,
                    tracks: tracks,
                    isHovered: isHovered,
                    observer: observer,
                    player: model.player
                )

                TrackRowFavoriteLeaf(
                    track: track,
                    trackID: trackID,
                    isHovered: isHovered,
                    reduceMotion: reduceMotion,
                    observer: observer,
                    library: model.library
                )
            }

            if !isPicking && isHovered {
                rowMenu
            } else {
                TrackRowDurationOrWaveformLeaf(
                    durationText: durationText,
                    trackID: trackID,
                    showsArtwork: showsArtwork,
                    isHovered: isHovered,
                    observer: observer
                )
            }
        }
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
        let player = model.player
        if player.current?.uniqueId == trackID {
            player.toggle()
        } else {
            player.play(track, in: tracks)
        }
    }

    @ViewBuilder private var rowMenuContent: some View {
        let player = model.player
        let library = model.library
        let isAuditioning = player.auditionTrackID == trackID
        let isKept = library.isFavorite(trackID)

        Button(tr("立即播放"), systemImage: "play.fill") {
            player.play(track, in: tracks)
        }

        Button(tr(isAuditioning ? "停止副歌试听" : "试听 30 秒副歌高潮"), systemImage: "waveform") {
            player.toggleChorusAudition(track, in: tracks)
        }

        Button(tr("下一首播放"), systemImage: "text.line.first.and.arrowtriangle.forward") {
            player.playNext(track)
        }

        if !trackID.hasPrefix("local:") {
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
            stateObserver.syncFavoritesImmediately(from: library)
        }

        Button(tr("不喜欢"), systemImage: "hand.thumbsdown") {
            Task { await model.catalog.dislike(track, player: player) }
        }

        if !track.isDownloaded && !trackID.hasPrefix("local:") {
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
            if player.current?.uniqueId != trackID {
                player.play(track, in: tracks)
            }
            model.ui.inspector = .comments
        }

        Button(tr("生成歌词海报…"), systemImage: "photo.artframe") {
            model.ui.openLyricPoster(for: track)
        }

        if !trackID.hasPrefix("local:") {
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

    private static func makeSubtitle(track: any Playable, source: String?) -> String {
        let performer = track.displayPerformer
        let resolvedAlbum: String?
        if let explicitSource = source, !explicitSource.isEmpty {
            resolvedAlbum = explicitSource
        } else if let subtitle = track.albumSubtitle, !subtitle.isEmpty {
            resolvedAlbum = subtitle
        } else {
            resolvedAlbum = nil
        }
        guard let album = resolvedAlbum, album != performer else {
            return performer
        }
        if performer.isEmpty {
            return album
        }
        return "\(performer) - \(album)"
    }

    private static func formatClock(_ time: TimeInterval) -> String {
        guard time.isFinite else { return "0:00" }
        let seconds = max(Int(time), 0)
        let mins = seconds / 60
        let secs = seconds % 60
        return secs < 10 ? "\(mins):0\(secs)" : "\(mins):\(secs)"
    }
}

/// 独立观察当前曲目状态的序号叶子视图。
private struct TrackRowDisplayNumberLeaf: View {
    let displayNumber: String
    let trackID: String
    let observer: DesktopTrackRowStateObserver

    var body: some View {
        let isCurrent = observer.currentTrackID == trackID
        Text(displayNumber)
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(isCurrent ? MusicTint.accent : .secondary)
            .contentTransition(.numericText())
            .frame(width: 24, alignment: .center)
    }
}

/// 独立观察播放与悬停状态的左侧序号及播放波形按钮叶子视图。
private struct TrackRowLeadingIndexButtonLeaf: View {
    let trackID: String
    let trackTitle: String
    let fallbackNumber: String
    let isHovered: Bool
    let observer: DesktopTrackRowStateObserver
    let onActivate: () -> Void

    var body: some View {
        let isCurrent = observer.currentTrackID == trackID
        Button(action: onActivate) {
            ZStack {
                if isHovered {
                    Image(systemName: isCurrent && observer.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isCurrent ? MusicTint.accent : Color.primary)
                        .contentTransition(.symbolEffect(.replace))
                } else if isCurrent {
                    QipaoPlayingWaveformView(isPlaying: observer.isPlaying, height: 12)
                } else {
                    Text(fallbackNumber)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
            }
            .frame(width: 28, height: 28)
            .contentShape(.rect)
        }
        .buttonStyle(QipaoTactileRowIconButtonStyle())
        .help(localized("播放《%@》", trackTitle))
    }
}

/// 仅在悬停时挂载的封面遮罩播放按钮叶子视图。
private struct TrackRowPlayOverlayLeaf: View {
    let trackID: String
    let trackTitle: String
    let artSide: CGFloat
    let artRadius: CGFloat
    let observer: DesktopTrackRowStateObserver
    let onActivate: () -> Void

    var body: some View {
        let isCurrentPlaying = observer.currentTrackID == trackID && observer.isPlaying
        ZStack {
            RoundedRectangle(cornerRadius: artRadius, style: .continuous)
                .fill(Color.black.opacity(0.38))
                .frame(width: artSide, height: artSide)
                .allowsHitTesting(false)

            Button(action: onActivate) {
                Image(systemName: isCurrentPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: artSide, height: artSide)
                    .contentShape(.rect)
            }
            .buttonStyle(QipaoTactileRowIconButtonStyle())
            .help(localized("播放《%@》", trackTitle))
        }
    }
}

/// 独立观察当前曲目高亮与内联波形的标题叶子视图。
private struct TrackRowTitleLeaf: View {
    let title: String
    let trackID: String
    let isHovered: Bool
    let observer: DesktopTrackRowStateObserver

    var body: some View {
        let isCurrent = observer.currentTrackID == trackID
        Text(title)
            .font(.system(size: 13.5, weight: isCurrent ? .semibold : .medium))
            .foregroundStyle(isCurrent ? MusicTint.accent : Color.primary)
            .lineLimit(1)

        if isCurrent && isHovered {
            QipaoPlayingWaveformView(isPlaying: observer.isPlaying, height: 11, barWidth: 2.0, spacing: 1.6)
        }
    }
}

/// 仅在悬停或正在试听本行副歌时挂载并订阅倒计时的叶子视图。
private struct TrackRowAuditionLeaf: View {
    let track: any Playable
    let trackID: String
    let tracks: [any Playable]
    let isHovered: Bool
    let observer: DesktopTrackRowStateObserver
    let player: Player

    var body: some View {
        let isAuditioning = observer.auditionTrackID == trackID
        if isHovered || isAuditioning {
            let isPlayingAudition = isAuditioning && observer.isPlaying
            let labelText = isAuditioning ? "\(max(1, observer.auditionRemainingSeconds))s" : tr("副歌")
            Button {
                player.toggleChorusAudition(track, in: tracks)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: isPlayingAudition ? "stop.fill" : "waveform")
                        .font(.system(size: 8.5, weight: .bold))
                    Text(labelText)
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
    }
}

/// 仅在悬停或已收藏时挂载的心形收藏按钮叶子视图。
private struct TrackRowFavoriteLeaf: View {
    let track: any Playable
    let trackID: String
    let isHovered: Bool
    let reduceMotion: Bool
    let observer: DesktopTrackRowStateObserver
    let library: Library

    var body: some View {
        let isKept = observer.favoriteIDs.contains(trackID)
        if isHovered || isKept {
            Button {
                library.toggleFavorite(track)
                observer.syncFavoritesImmediately(from: library)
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
    }
}

/// 行尾时长标签与当前播放波形切换叶子视图。
private struct TrackRowDurationOrWaveformLeaf: View {
    let durationText: String
    let trackID: String
    let showsArtwork: Bool
    let isHovered: Bool
    let observer: DesktopTrackRowStateObserver

    var body: some View {
        ZStack(alignment: .trailing) {
            if showsArtwork && !isHovered && observer.currentTrackID == trackID {
                QipaoPlayingWaveformView(isPlaying: observer.isPlaying)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                Text(durationText)
                    .font(.system(size: 12, weight: .regular).monospacedDigit())
                    .foregroundStyle(.secondary.opacity(0.82))
                    .contentTransition(.numericText())
            }
        }
        .frame(minWidth: 40, alignment: .trailing)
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
