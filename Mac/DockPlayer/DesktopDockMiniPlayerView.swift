import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem

/// 程序坞内嵌液态玻璃迷你播放器视图，支持封面渐变流光、切歌位移动效与微胶囊控制。
struct DesktopDockMiniPlayerView: View {
    @Environment(DesktopAppModel.self) private var model
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var lyricsPrefs: LyricsPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let pillSize: CGSize
    var visibilityState: DockMiniPlayerVisibilityState? = nil
    let onOpenMainWindow: () -> Void
    let onDisableDockMode: () -> Void

    @State private var isHoveringCard = false
    @State private var specularFocus: UnitPoint = .top
    @State private var lastTrackIndex: Int = 0
    @State private var lastTrackID: String = ""
    /// 切歌方向标记，正数表示下一首，负数表示上一首。
    @State private var transitionDirection: CGFloat = 1.0

    private var isActivelyVisible: Bool {
        visibilityState?.isVisible ?? true
    }

    private var cardRadius: CGFloat {
        max(6.0, pillSize.height * 0.225)
    }

    private var isFavorite: Bool {
        player.current.map { library.isFavorite($0.uniqueId) } == true
    }

    private var trackIdentity: String {
        guard let current = player.current else { return "idle" }
        return "\(current.uniqueId):\(current.coverUniqueId ?? "")"
    }

    private var displayTitle: String {
        guard let current = player.current else { return tr("气泡音") }
        let raw = current.displayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return tr("气泡音") }
        if raw.contains("#") {
            let stripped = raw.components(separatedBy: "#").first?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !stripped.isEmpty { return stripped }
        }
        return raw
    }

    private func triggerPrevious() {
        transitionDirection = -1.0
        player.previous()
    }

    private func triggerNext() {
        transitionDirection = 1.0
        player.next()
    }

    var body: some View {
        let prefs = model.dockPlayerPrefs

        dockSurfacedCard(prefs: prefs)
            .scaleEffect(isHoveringCard && !reduceMotion ? 1.014 : 1.0)
            .shadow(
                color: .black.opacity(isHoveringCard ? 0.30 : 0.22),
                radius: isHoveringCard ? 4.5 : 3.0,
                x: 0,
                y: isHoveringCard ? 2.0 : 1.5
            )
            .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.0), value: isHoveringCard)
            .onContinuousHover { phase in
                switch phase {
                case let .active(loc):
                    if !isHoveringCard {
                        isHoveringCard = true
                    }
                    let ux = min(max(loc.x / max(pillSize.width, 1), 0), 1)
                    let uy = min(max(loc.y / max(pillSize.height, 1), 0), 1)
                    if abs(ux - specularFocus.x) > 0.025 || abs(uy - specularFocus.y) > 0.025 {
                        specularFocus = UnitPoint(x: ux, y: uy)
                    }
                case .ended:
                    isHoveringCard = false
                }
            }
            .onChange(of: trackIdentity) { _, newID in
                guard newID != lastTrackID else { return }
                if !lastTrackID.isEmpty && player.index != lastTrackIndex {
                    transitionDirection = player.index >= lastTrackIndex ? 1.0 : -1.0
                }
                lastTrackIndex = player.index
                lastTrackID = newID
            }
            .onAppear {
                lastTrackIndex = player.index
                lastTrackID = trackIdentity
            }
            .contextMenu {
                dockContextMenu(prefs: prefs)
            }
    }

    @ViewBuilder
    private func dockSurfacedCard(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        let cardStack = ZStack {
            // 铺满卡片的低分辨率降采样高饱和模糊封面背景
            DockBlurredArtworkBackdrop(
                track: player.current,
                trackIdentity: trackIdentity,
                size: pillSize,
                reduceMotion: reduceMotion
            )

            // 紧凑两格、标准三格与宽敞四格自适应内容布局
            SurfaceGlassContainer(spacing: 2) {
                switch prefs.widthPreset {
                case .compact:
                    compactArtworkGridLayout(prefs: prefs)
                case .standard:
                    standardTitleTransportLayout(prefs: prefs)
                case .wide:
                    wideFullSuiteLayout(prefs: prefs)
                }
            }

            // 跟随光标位置的柔和光学玻璃高光晕
            if isHoveringCard && !reduceMotion {
                RadialGradient(
                    colors: [
                        Color.white.opacity(0.095),
                        Color.white.opacity(0.025),
                        Color.clear
                    ],
                    center: specularFocus,
                    startRadius: 2,
                    endRadius: max(pillSize.width * 0.62, 48)
                )
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .frame(width: pillSize.width, height: pillSize.height)
        .clipShape(RoundedRectangle(cornerRadius: cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                .strokeBorder(
                    isHoveringCard && !reduceMotion
                        ? AnyShapeStyle(
                            RadialGradient(
                                colors: [
                                    Color.white.opacity(0.56),
                                    Color.white.opacity(0.24),
                                    Color.white.opacity(0.10)
                                ],
                                center: specularFocus,
                                startRadius: 4,
                                endRadius: max(pillSize.width * 0.85, 64)
                            )
                        )
                        : AnyShapeStyle(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.28),
                                    Color.white.opacity(0.10)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        ),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
        }

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            cardStack.glassEffect(.clear, in: .rect(cornerRadius: cardRadius))
        } else {
            cardStack
        }
        #else
        cardStack
        #endif
    }

    // MARK: - 紧凑两格布局：羽化封面与二乘二控制矩阵

    @ViewBuilder
    private func compactArtworkGridLayout(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        let artWidth = min(pillSize.width * 0.56, pillSize.height * 1.12)
        let iconSize = max(7.0, min(pillSize.height * 0.235, 15.0))
        let badgeSide = max(7.5, min(pillSize.height * 0.245, 16.0))
        let cellWidth = max(11.0, (pillSize.width - artWidth * 0.84) * 0.44)
        let cellHeight = max(10.0, pillSize.height * 0.39)

        ZStack(alignment: .leading) {
            featheredLeadingCover(prefs: prefs, artWidth: artWidth)

            rightReadabilityVeil(clearUntil: 0.36)

            HStack(spacing: 0) {
                Spacer(minLength: artWidth * 0.82)

                VStack(spacing: max(1.0, pillSize.height * 0.04)) {
                    HStack(spacing: max(2.0, pillSize.width * 0.032)) {
                        DockGridIconButton(
                            symbol: player.isPlaying ? "pause.fill" : "play.fill",
                            pointSize: iconSize,
                            opacity: 0.98,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            enabled: player.current != nil || !player.queue.isEmpty,
                            helpText: tr(player.isPlaying ? "暂停" : "播放")
                        ) {
                            player.toggle()
                        }

                        DockGridIconButton(
                            symbol: "forward.end.fill",
                            pointSize: iconSize * 0.95,
                            opacity: 0.98,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            enabled: player.hasNext || player.current != nil,
                            helpText: tr("下一首"),
                            action: triggerNext
                        )
                    }

                    HStack(spacing: max(2.0, pillSize.width * 0.032)) {
                        DockFavoriteHeartButton(
                            isFavorite: isFavorite,
                            pointSize: iconSize * 0.96,
                            opacity: isFavorite ? 1.0 : 0.86,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            enabled: player.current != nil,
                            helpText: tr(isFavorite ? "取消喜欢" : "喜欢")
                        ) {
                            if let track = player.current {
                                library.toggleFavorite(track)
                            }
                        }

                        DockQipaoCutoutBadgeButton(
                            badgeSide: badgeSide,
                            cellSize: CGSize(width: cellWidth, height: cellHeight),
                            helpText: tr("打开气泡音主窗口"),
                            action: onOpenMainWindow
                        )
                    }
                }
                .padding(.trailing, max(3.5, pillSize.width * 0.058))
            }
        }
    }

    // MARK: - 标准三格布局：羽化封面、曲目名称与播放控制

    @ViewBuilder
    private func standardTitleTransportLayout(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        let artWidth = pillSize.height * 1.05
        let iconSize = max(7.5, min(pillSize.height * 0.24, 14.5))
        let cell = CGSize(
            width: max(13.0, min(pillSize.height * 0.42, 22.0)),
            height: max(11.0, pillSize.height * 0.37)
        )

        ZStack(alignment: .leading) {
            featheredLeadingCover(prefs: prefs, artWidth: artWidth)

            rightReadabilityVeil(clearUntil: 0.25)

            HStack(spacing: 0) {
                Spacer(minLength: artWidth * 0.86)

                VStack(alignment: .leading, spacing: max(1.0, pillSize.height * 0.04)) {
                    directionalAnimatedTitle(
                        fontSize: max(9.5, min(pillSize.height * 0.285, 14.5))
                    )

                    HStack(spacing: max(2.0, pillSize.width * 0.025)) {
                        DockGridIconButton(
                            symbol: "backward.end.fill",
                            pointSize: iconSize * 0.94,
                            opacity: 0.95,
                            cellSize: cell,
                            enabled: player.hasPrevious || player.current != nil,
                            helpText: tr("上一首"),
                            action: triggerPrevious
                        )

                        DockGridIconButton(
                            symbol: player.isPlaying ? "pause.fill" : "play.fill",
                            pointSize: iconSize * 1.05,
                            opacity: 0.99,
                            cellSize: cell,
                            enabled: player.current != nil || !player.queue.isEmpty,
                            helpText: tr(player.isPlaying ? "暂停" : "播放")
                        ) { player.toggle() }

                        DockGridIconButton(
                            symbol: "forward.end.fill",
                            pointSize: iconSize * 0.94,
                            opacity: 0.95,
                            cellSize: cell,
                            enabled: player.hasNext || player.current != nil,
                            helpText: tr("下一首"),
                            action: triggerNext
                        )

                        Spacer(minLength: 2)

                        DockFavoriteHeartButton(
                            isFavorite: isFavorite,
                            pointSize: iconSize * 0.95,
                            opacity: isFavorite ? 1.0 : 0.82,
                            cellSize: cell,
                            enabled: player.current != nil,
                            helpText: tr(isFavorite ? "取消喜欢" : "喜欢")
                        ) {
                            if let track = player.current {
                                library.toggleFavorite(track)
                            }
                        }
                    }
                }
                .padding(.trailing, max(5.5, pillSize.width * 0.06))
            }

            VStack {
                Spacer(minLength: 0)
                DockMiniProgressHairline(
                    clock: player.clock,
                    duration: player.duration,
                    isVisible: isActivelyVisible
                )
                    .padding(.horizontal, cardRadius * 0.75)
                    .padding(.bottom, 1.2)
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - 宽敞四格布局：曲目名称、实时计时与完整快捷操作

    @ViewBuilder
    private func wideFullSuiteLayout(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        let artWidth = pillSize.height * 1.08
        let iconSize = max(7.8, min(pillSize.height * 0.245, 15.0))
        let badgeSide = max(8.0, min(pillSize.height * 0.245, 15.0))
        let cell = CGSize(
            width: max(13.5, min(pillSize.height * 0.42, 22.0)),
            height: max(11.0, pillSize.height * 0.37)
        )
        let actionCell = CGSize(width: max(12.5, cell.width * 0.93), height: cell.height)

        ZStack(alignment: .leading) {
            featheredLeadingCover(prefs: prefs, artWidth: artWidth)

            rightReadabilityVeil(clearUntil: 0.20)

            HStack(spacing: 0) {
                Spacer(minLength: artWidth * 0.86)

                VStack(alignment: .leading, spacing: max(1.0, pillSize.height * 0.04)) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        directionalAnimatedTitle(
                            fontSize: max(9.8, min(pillSize.height * 0.29, 15.0))
                        )

                        if player.current != nil {
                            DockElapsedTimestampLabel(
                                clock: player.clock,
                                fontSize: max(8.2, min(pillSize.height * 0.23, 12.0)),
                                isVisible: isActivelyVisible,
                                reduceMotion: reduceMotion
                            )
                        }
                    }

                    HStack(spacing: 0) {
                        HStack(spacing: max(2.5, pillSize.width * 0.024)) {
                            DockGridIconButton(
                                symbol: "backward.end.fill",
                                pointSize: iconSize * 0.94,
                                opacity: 0.95,
                                cellSize: cell,
                                enabled: player.hasPrevious || player.current != nil,
                                helpText: tr("上一首"),
                                action: triggerPrevious
                            )

                            DockGridIconButton(
                                symbol: player.isPlaying ? "pause.fill" : "play.fill",
                                pointSize: iconSize * 1.06,
                                opacity: 0.99,
                                cellSize: cell,
                                enabled: player.current != nil || !player.queue.isEmpty,
                                helpText: tr(player.isPlaying ? "暂停" : "播放")
                            ) { player.toggle() }

                            DockGridIconButton(
                                symbol: "forward.end.fill",
                                pointSize: iconSize * 0.94,
                                opacity: 0.95,
                                cellSize: cell,
                                enabled: player.hasNext || player.current != nil,
                                helpText: tr("下一首"),
                                action: triggerNext
                            )
                        }

                        Spacer(minLength: 4)

                        HStack(spacing: max(2.0, pillSize.width * 0.018)) {
                            DockFavoriteHeartButton(
                                isFavorite: isFavorite,
                                pointSize: iconSize * 0.94,
                                opacity: isFavorite ? 1.0 : 0.80,
                                cellSize: actionCell,
                                enabled: player.current != nil,
                                helpText: tr(isFavorite ? "取消喜欢" : "喜欢")
                            ) {
                                if let track = player.current {
                                    library.toggleFavorite(track)
                                }
                            }

                            DockGridIconButton(
                                symbol: lyricsPrefs.desktopLyricsEnabled ? "captions.bubble.fill" : "captions.bubble",
                                pointSize: iconSize * 0.93,
                                opacity: lyricsPrefs.desktopLyricsEnabled ? 1.0 : 0.78,
                                cellSize: actionCell,
                                enabled: true,
                                helpText: tr("开启 / 关闭桌面歌词")
                            ) {
                                model.floatingLyrics.toggle()
                            }

                            DockQipaoCutoutBadgeButton(
                                badgeSide: badgeSide,
                                cellSize: actionCell,
                                helpText: tr("打开气泡音主窗口"),
                                action: onOpenMainWindow
                            )
                        }
                    }
                }
                .padding(.trailing, max(6.5, pillSize.width * 0.052))
            }

            VStack {
                Spacer(minLength: 0)
                DockMiniProgressHairline(
                    clock: player.clock,
                    duration: player.duration,
                    isVisible: isActivelyVisible
                )
                    .padding(.horizontal, cardRadius * 0.75)
                    .padding(.bottom, 1.2)
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - 方向感知封面过渡与遮罩标题滑动

    @ViewBuilder
    private func featheredLeadingCover(prefs: DesktopDockMiniPlayerPreferences, artWidth: CGFloat) -> some View {
        let dir = transitionDirection
        Button(action: onOpenMainWindow) {
            ZStack {
                if prefs.iconStyle == .albumArtwork, let track = player.current {
                    DockRawTrackCoverImage(track: track, side: max(artWidth, pillSize.height))
                        .id(trackIdentity)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .opacity
                                        .combined(with: .scale(scale: 1.09))
                                        .combined(with: .offset(x: dir * 6.5)),
                                    removal: .opacity
                                        .combined(with: .scale(scale: 0.93))
                                        .combined(with: .offset(x: -dir * 6.5))
                                )
                        )
                } else {
                    Image("QipaoMark")
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                }
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.0), value: trackIdentity)
            .frame(width: artWidth, height: pillSize.height)
            .clipped()
            .mask {
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.75),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            }
        }
        .buttonStyle(DockCoverPressStyle(reduceMotion: reduceMotion))
        .help(displayTitle + " — " + tr("打开气泡音主窗口"))
    }

    @ViewBuilder
    private func directionalAnimatedTitle(fontSize: CGFloat) -> some View {
        let dir = transitionDirection
        Button(action: onOpenMainWindow) {
            ZStack(alignment: .leading) {
                Text(displayTitle)
                    .id(trackIdentity)
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.97))
                    .shadow(color: .black.opacity(0.32), radius: 1.2, x: 0, y: 0.5)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .opacity.combined(with: .offset(x: dir * 8.0)),
                                removal: .opacity.combined(with: .offset(x: -dir * 8.0))
                            )
                    )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.0), value: trackIdentity)
            .contentShape(.rect)
        }
        .buttonStyle(DockCoverPressStyle(reduceMotion: reduceMotion))
    }

    private func rightReadabilityVeil(clearUntil: CGFloat) -> some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .clear, location: clearUntil),
                .init(color: Color.black.opacity(0.32), location: min(1.0, clearUntil + 0.28)),
                .init(color: Color.black.opacity(0.40), location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func dockContextMenu(prefs: DesktopDockMiniPlayerPreferences) -> some View {
        Button(tr("显示主窗口")) {
            onOpenMainWindow()
        }

        if let track = player.current {
            Divider()
            Button(tr(player.isPlaying ? "暂停" : "播放")) {
                player.toggle()
            }
            Button(tr("上一首"), action: triggerPrevious)
            Button(tr("下一首"), action: triggerNext)
            Button(tr(isFavorite ? "取消喜欢" : "喜欢")) {
                library.toggleFavorite(track)
            }
        }

        Divider()

        Button(tr("开启 / 关闭桌面歌词")) {
            model.floatingLyrics.toggle()
        }

        Menu(tr("胶囊宽度槽位")) {
            Button {
                prefs.widthPreset = .compact
            } label: {
                Text((prefs.widthPreset == .compact ? "✓ " : "") + tr("紧凑槽位"))
            }
            Button {
                prefs.widthPreset = .standard
            } label: {
                Text((prefs.widthPreset == .standard ? "✓ " : "") + tr("标准槽位"))
            }
            Button {
                prefs.widthPreset = .wide
            } label: {
                Text((prefs.widthPreset == .wide ? "✓ " : "") + tr("宽敞槽位"))
            }
        }

        Menu(tr("左侧图标样式")) {
            Button {
                prefs.iconStyle = .albumArtwork
            } label: {
                Text((prefs.iconStyle == .albumArtwork ? "✓ " : "") + tr("歌曲封面"))
            }
            Button {
                prefs.iconStyle = .appIcon
            } label: {
                Text((prefs.iconStyle == .appIcon ? "✓ " : "") + tr("气泡音图标"))
            }
        }

        Divider()

        Button(tr("退出程序坞内嵌模式")) {
            onDisableDockMode()
        }
    }
}

// MARK: - 独立低开销播放计时与底部流光进度细线

private struct DockElapsedTimestampLabel: View {
    let clock: PlayerProgressClock
    let fontSize: CGFloat
    let isVisible: Bool
    let reduceMotion: Bool

    var body: some View {
        let totalSeconds = isVisible ? clock.elapsedSecond : 0
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        Text(String(format: "%d:%02d", mins, secs))
            .font(.system(size: fontSize, weight: .medium).monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.72))
            .shadow(color: .black.opacity(0.28), radius: 1, x: 0, y: 0.5)
            .fixedSize()
    }
}

private struct DockMiniProgressHairline: View {
    let clock: PlayerProgressClock
    let duration: TimeInterval
    let isVisible: Bool

    var body: some View {
        GeometryReader { geo in
            let progress: CGFloat = (isVisible && duration > 0.5)
                ? CGFloat(min(max(clock.elapsed / duration, 0.0), 1.0))
                : 0.0
            let barWidth = ((geo.size.width * progress) * 2.0).rounded() / 2.0
            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 1.4)

                if barWidth >= 1.5 {
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.80))
                        .frame(width: max(2.0, barWidth), height: 1.4)
                }
            }
        }
        .frame(height: 1.4)
    }
}

// MARK: - 降采样模糊封面光晕背景与缩略封面加载

private struct DockBlurredArtworkBackdrop: View {
    let track: (any Playable)?
    let trackIdentity: String
    let size: CGSize
    let reduceMotion: Bool

    var body: some View {
        let safeWidth = max(size.width, 1)
        let safeHeight = max(size.height, 1)
        let compactHeight: CGFloat = min(safeHeight, 20)
        let scaleRatio = compactHeight / safeHeight
        let compactWidth: CGFloat = max(16, (safeWidth * scaleRatio).rounded())
        let compactBlur: CGFloat = 13.0 * scaleRatio

        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.20, green: 0.17, blue: 0.38),
                    Color(red: 0.12, green: 0.10, blue: 0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if let track {
                DockRawTrackCoverImage(track: track, side: 64)
                    .id(trackIdentity)
                    .frame(width: compactWidth, height: compactHeight)
                    .scaleEffect(1.38)
                    .saturation(1.25)
                    .blur(radius: compactBlur)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.50), value: trackIdentity)
        .frame(width: compactWidth, height: compactHeight)
        .clipped()
        .drawingGroup(opaque: true)
        .scaleEffect(
            x: safeWidth / compactWidth,
            y: safeHeight / compactHeight,
            anchor: .center
        )
        .frame(width: safeWidth, height: safeHeight)
        .clipped()
    }
}

private struct DockRawTrackCoverImage: View {
    let track: any Playable
    let side: CGFloat

    @State private var loadedImage: QipaoImage?
    @State private var loadedKey: String = ""

    private var identityKey: String {
        "\(track.uniqueId):\(track.coverUniqueId ?? "")"
    }

    var body: some View {
        let cached = CoverArtwork.shared.cachedImage(for: track, side: side)
        let activeImage = cached ?? (loadedKey == identityKey ? loadedImage : nil)

        ZStack {
            if let activeImage {
                Image(qipao: activeImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.26, green: 0.21, blue: 0.48),
                        Color(red: 0.15, green: 0.12, blue: 0.29)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: max(11, side * 0.30), weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
            }
        }
        .task(id: identityKey) {
            if let hit = CoverArtwork.shared.cachedImage(for: track, side: side) {
                loadedImage = hit
                loadedKey = identityKey
                return
            }
            if let fetched = await CoverArtwork.shared.load(track: track, side: max(side, 64)) {
                guard !Task.isCancelled else { return }
                loadedImage = fetched
                loadedKey = identityKey
            }
        }
    }
}

// MARK: - 液态玻璃微胶囊按钮与图标交互样式

private struct DockGridIconButton: View {
    let symbol: String
    let pointSize: CGFloat
    var opacity: Double = 0.96
    var tint: Color = .white
    let cellSize: CGSize
    let enabled: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            dockMicroGlassCell(active: isHovered && enabled) {
                Image(systemName: symbol)
                    .font(.system(size: pointSize, weight: .bold))
                    .foregroundStyle(tint.opacity(enabled ? (isHovered ? 1.0 : opacity) : 0.36))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace.downUp.byLayer))
                    .shadow(color: .black.opacity(0.28), radius: 1.2, x: 0, y: 0.5)
            }
            .frame(width: cellSize.width, height: cellSize.height)
            .contentShape(.rect)
            .scaleEffect(isHovered && enabled && !reduceMotion ? 1.05 : 1.0)
            .animation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0.0), value: isHovered)
        }
        .buttonStyle(DockPressScaleButtonStyle(reduceMotion: reduceMotion))
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

private struct DockFavoriteHeartButton: View {
    let isFavorite: Bool
    let pointSize: CGFloat
    let opacity: Double
    let cellSize: CGSize
    let enabled: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            dockMicroGlassCell(active: isHovered && enabled) {
                Image(systemName: isFavorite ? "heart.fill" : "heart")
                    .font(.system(size: pointSize, weight: .bold))
                    .foregroundStyle((isFavorite ? MusicTint.accent : Color.white).opacity(enabled ? (isHovered ? 1.0 : opacity) : 0.36))
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                    .symbolEffect(.bounce.up.byLayer, options: .speed(1.4), value: isFavorite)
                    .shadow(color: .black.opacity(0.28), radius: 1.2, x: 0, y: 0.5)
            }
            .frame(width: cellSize.width, height: cellSize.height)
            .contentShape(.rect)
            .scaleEffect(isHovered && enabled && !reduceMotion ? 1.05 : 1.0)
            .animation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0.0), value: isHovered)
        }
        .buttonStyle(DockPressScaleButtonStyle(reduceMotion: reduceMotion))
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

private struct DockQipaoCutoutBadgeButton: View {
    let badgeSide: CGFloat
    let cellSize: CGSize
    let helpText: String
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            dockMicroGlassCell(active: isHovered) {
                Color.white
                    .opacity(isHovered ? 1.0 : 0.95)
                    .frame(width: badgeSide, height: badgeSide)
                    .mask {
                        Image("QipaoMark")
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .scaleEffect(1.16)
                            .frame(width: badgeSide, height: badgeSide)
                            .clipShape(Circle())
                            .luminanceToAlpha()
                    }
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.28), radius: 1.2, x: 0, y: 0.5)
            }
            .frame(width: cellSize.width, height: cellSize.height)
            .contentShape(.rect)
            .scaleEffect(isHovered && !reduceMotion ? 1.06 : 1.0)
            .animation(reduceMotion ? nil : .spring(duration: 0.16, bounce: 0.0), value: isHovered)
        }
        .buttonStyle(DockPressScaleButtonStyle(reduceMotion: reduceMotion))
        .onHover { isHovered = $0 }
        .help(helpText)
    }
}

@ViewBuilder
private func dockMicroGlassCell<Content: View>(
    active: Bool,
    @ViewBuilder content: () -> Content
) -> some View {
    let base = ZStack {
        RoundedRectangle(cornerRadius: 5.0, style: .continuous)
            .fill(Color.white.opacity(active ? 0.16 : 0.0))
        content()
    }
    #if compiler(>=6.2)
    if #available(macOS 26.0, *), active {
        base.glassEffect(.clear, in: .rect(cornerRadius: 5.0))
    } else {
        base
    }
    #else
    base
    #endif
}

private struct DockPressScaleButtonStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.87 : 1.0)
            .animation(reduceMotion ? nil : .spring(duration: 0.13, bounce: 0.14), value: configuration.isPressed)
    }
}

private struct DockCoverPressStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.06 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
