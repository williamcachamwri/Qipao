import AppKit
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem

// MARK: - 1. Physical 33⅓ RPM Vinyl Turntable & Articulated Tonearm (`黑胶唱机模式`)

/// Physical 33⅓ RPM micro-groove vinyl turntable with world-space specular lighting,
/// phase-continuous rotation (never snaps to `0°` on pause), and groove-tracking metallic tonearm.
struct DesktopVinylTurntableView: View {
    @EnvironmentObject private var player: Player
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let track: (any Playable)?
    let stageSide: CGFloat
    let isPlaying: Bool

    @State private var accumulatedDegrees: Double = 0
    @State private var rotationAnchorDate: Date = .now

    /// 33⅓ RPM = `0.5555...` rev/s = `200°/s`.
    private static let degreesPerSecond: Double = 200.0

    private var playbackProgress: Double {
        guard player.duration > 1 else { return 0 }
        return min(max(player.clock.elapsed / player.duration, 0), 1)
    }

    /// Tonearm angle around top-right gimbal: `2°` on rest when paused; `19.5° -> 27°` tracking outer-to-inner groove when playing.
    private var tonearmDegrees: Double {
        guard isPlaying else { return 2.0 }
        return 19.5 + (playbackProgress * 7.5)
    }

    var body: some View {
        let discSide = stageSide * 0.90
        let labelSide = discSide * 0.44

        ZStack(alignment: .topLeading) {
            // Plinth soft ambient shadow
            Circle()
                .fill(.black.opacity(isPlaying ? 0.46 : 0.28))
                .frame(width: discSide, height: discSide)
                .blur(radius: 20)
                .offset(x: (stageSide - discSide) * 0.36, y: (stageSide - discSide) * 0.56 + 10)

            // Rotating Vinyl Platter + Center Album Label
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isPlaying || reduceMotion)) { context in
                let liveDegrees = currentDegrees(at: context.date)

                ZStack {
                    // 1. Matte obsidian vinyl base (fixed world-space gradient + machined rim)
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(white: 0.13),
                                    Color(white: 0.065),
                                    Color(white: 0.095),
                                    Color(white: 0.045)
                                ],
                                center: .center,
                                startRadius: labelSide * 0.48,
                                endRadius: discSide * 0.5
                            )
                        )

                    // 2. World-space dual-lobe studio light reflection across micro-grooves
                    Circle()
                        .fill(
                            AngularGradient(
                                stops: [
                                    .init(color: .white.opacity(0.00), location: 0.00),
                                    .init(color: .white.opacity(0.11), location: 0.11),
                                    .init(color: .white.opacity(0.01), location: 0.22),
                                    .init(color: .white.opacity(0.00), location: 0.50),
                                    .init(color: .white.opacity(0.10), location: 0.61),
                                    .init(color: .white.opacity(0.01), location: 0.72),
                                    .init(color: .white.opacity(0.00), location: 1.00)
                                ],
                                center: .center,
                                angle: .degrees(-32)
                            )
                        )
                        .mask {
                            Circle()
                                .inset(by: discSide * 0.03)
                        }

                    // 3. Concentric machined micro-groove hairlines
                    ForEach([0.54, 0.61, 0.68, 0.75, 0.82, 0.89, 0.95], id: \.self) { ratio in
                        Circle()
                            .strokeBorder(
                                .white.opacity(ratio == 0.75 ? 0.095 : 0.055),
                                lineWidth: 0.55
                            )
                            .frame(width: discSide * ratio, height: discSide * ratio)
                    }

                    // 4. Subtle rotating vinyl surface grain & center album artwork
                    ZStack {
                        Circle()
                            .strokeBorder(
                                AngularGradient(
                                    colors: [
                                        .white.opacity(0.06),
                                        .clear,
                                        .white.opacity(0.04),
                                        .clear
                                    ],
                                    center: .center
                                ),
                                lineWidth: discSide * 0.20
                            )
                            .frame(width: discSide * 0.84, height: discSide * 0.84)

                        Circle()
                            .fill(Color(white: 0.08))
                            .frame(width: labelSide + 10, height: labelSide + 10)
                            .overlay {
                                Circle()
                                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.6)
                            }

                        Group {
                            if let track {
                                DesktopArtworkView(track: track, side: labelSide, cornerRadius: labelSide * 0.5)
                            } else {
                                Circle().fill(Color.white.opacity(0.08))
                            }
                        }
                        .frame(width: labelSide, height: labelSide)
                        .clipShape(.circle)
                        .overlay {
                            Circle()
                                .strokeBorder(.white.opacity(0.18), lineWidth: 0.65)
                        }
                    }
                    .rotationEffect(.degrees(liveDegrees))

                    // 5. Fixed machined stainless center spindle
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.86), Color(white: 0.42)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 11, height: 11)
                            .shadow(color: .black.opacity(0.55), radius: 2, y: 1)

                        Circle()
                            .fill(Color(white: 0.12))
                            .frame(width: 3.6, height: 3.6)
                    }

                    // 6. Outer diamond-cut chamfered rim
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.24), .white.opacity(0.06), .white.opacity(0.16)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                }
                .frame(width: discSide, height: discSide)
            }
            .offset(x: (stageSide - discSide) * 0.36, y: (stageSide - discSide) * 0.50)
            .contentShape(.circle)
            .onTapGesture {
                player.toggle()
            }

            // Articulated Precision Metallic Tonearm (Top-Right Gimbal)
            DesktopTurntableTonearm(stageSide: stageSide, angleDegrees: tonearmDegrees)
                .allowsHitTesting(false)
        }
        .frame(width: stageSide, height: stageSide)
        .onAppear {
            rotationAnchorDate = .now
        }
        .onChange(of: isPlaying) { wasPlaying, nowPlaying in
            let now = Date()
            if wasPlaying, !nowPlaying {
                accumulatedDegrees = (accumulatedDegrees + max(0, now.timeIntervalSince(rotationAnchorDate)) * Self.degreesPerSecond)
                    .truncatingRemainder(dividingBy: 360.0)
            }
            rotationAnchorDate = now
        }
        .onChange(of: track?.uniqueId) { _, _ in
            accumulatedDegrees = 0
            rotationAnchorDate = .now
        }
    }

    private func currentDegrees(at date: Date) -> Double {
        guard isPlaying, !reduceMotion else { return accumulatedDegrees }
        let delta = max(0, date.timeIntervalSince(rotationAnchorDate)) * Self.degreesPerSecond
        return (accumulatedDegrees + delta).truncatingRemainder(dividingBy: 360.0)
    }
}

private struct DesktopTurntableTonearm: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stageSide: CGFloat
    let angleDegrees: Double

    var body: some View {
        let pivotX = stageSide * 0.885
        let pivotY = stageSide * 0.135
        let armLength = stageSide * 0.56

        ZStack(alignment: .topLeading) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(white: 0.28), Color(white: 0.11)],
                            center: .topLeading,
                            startRadius: 2,
                            endRadius: 20
                        )
                    )
                    .frame(width: 34, height: 34)
                    .overlay {
                        Circle()
                            .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                    }
                    .shadow(color: .black.opacity(0.45), radius: 6, y: 3)

                Circle()
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                    .frame(width: 20, height: 20)
            }
            .position(x: pivotX, y: pivotY)

            Canvas { context, _ in
                let pivot = CGPoint(x: pivotX, y: pivotY)
                context.translateBy(x: pivot.x, y: pivot.y)
                context.rotate(by: .degrees(angleDegrees))

                let cwRect = CGRect(x: -6.5, y: -24, width: 13, height: 15)
                context.fill(
                    Path(roundedRect: cwRect, cornerRadius: 3.5),
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.62), Color(white: 0.25)]),
                        startPoint: CGPoint(x: -6.5, y: -24),
                        endPoint: CGPoint(x: 6.5, y: -9)
                    )
                )

                var shadowPath = Path()
                shadowPath.move(to: CGPoint(x: 0, y: -8))
                shadowPath.addLine(to: CGPoint(x: 0, y: armLength * 0.78))
                shadowPath.addQuadCurve(
                    to: CGPoint(x: -14, y: armLength),
                    control: CGPoint(x: -1, y: armLength * 0.90)
                )
                context.drawLayer { shadowCtx in
                    shadowCtx.addFilter(.shadow(color: .black.opacity(0.50), radius: 5, x: -2, y: 5))
                    shadowCtx.stroke(
                        shadowPath,
                        with: .linearGradient(
                            Gradient(colors: [Color(white: 0.88), Color(white: 0.52), Color(white: 0.78)]),
                            startPoint: CGPoint(x: -3, y: 0),
                            endPoint: CGPoint(x: 3, y: armLength)
                        ),
                        style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
                    )
                }

                var headshellCtx = context
                headshellCtx.translateBy(x: -14, y: armLength)
                headshellCtx.rotate(by: .degrees(22))
                let headRect = CGRect(x: -5.0, y: -4, width: 10.0, height: 18)
                headshellCtx.fill(
                    Path(roundedRect: headRect, cornerRadius: 2.2),
                    with: .color(Color(white: 0.14))
                )
                headshellCtx.stroke(
                    Path(roundedRect: headRect, cornerRadius: 2.2),
                    with: .color(.white.opacity(0.28)),
                    lineWidth: 0.6
                )
                var lift = Path()
                lift.move(to: CGPoint(x: 5.0, y: 4))
                lift.addQuadCurve(to: CGPoint(x: 10.5, y: 1.5), control: CGPoint(x: 8.5, y: 4))
                headshellCtx.stroke(lift, with: .color(Color(white: 0.78)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))

                let capRect = CGRect(x: -5.5, y: -5.5, width: 11, height: 11)
                context.fill(
                    Path(ellipseIn: capRect),
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.85), Color(white: 0.38)]),
                        startPoint: CGPoint(x: -5, y: -5),
                        endPoint: CGPoint(x: 5, y: 5)
                    )
                )
            }
            .frame(width: stageSide, height: stageSide)
            .animation(reduceMotion ? nil : .spring(duration: 0.56, bounce: 0.10), value: angleDegrees)
        }
    }
}

// MARK: - 2. Collision-Free Measured 2-Lane Atmosphere Comment Danmaku (`气氛弹幕`)

private struct PreparedDanmakuEntry: Identifiable {
    let id: String
    let comment: QishuiComment
    let clippedText: String
    let isImageOnly: Bool
    let allocatedWidth: CGFloat
    let offsetInLane: CGFloat
}

private struct PreparedDanmakuLane {
    let laneIndex: Int
    let entries: [PreparedDanmakuEntry]
    let maxPillWidth: CGFloat
    let cycleLength: CGFloat
    let wrapCut: CGFloat
    let leadStartX: CGFloat
    let speed: Double
}

/// Quiet, 2-lane collision-free atmospheric comment ribbon near the top of Now Playing (`气氛弹幕`).
/// Measures every comment pill's true pixel width (`NSFont`) and schedules cumulative non-overlapping offsets
/// per lane with an `84pt` minimum gap so two comments NEVER collide or overlap at any timestamp.
struct DesktopAtmosphereDanmakuOverlay: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var catalog: QishuiCatalogController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewportWidth: CGFloat

    @State private var isHovered = false
    @State private var likedIDs: Set<String> = []
    @State private var pausedElapsed: Double = 0
    @State private var anchorDate: Date = .now

    private static let maxCommentChars = 36
    private static let interPillGap: CGFloat = 84
    private static let measureFont = NSFont.systemFont(ofSize: 12.2, weight: .semibold)
    private static let countFont = NSFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .semibold)

    private var activeComments: [QishuiComment] {
        guard let id = player.current?.uniqueId, !id.isEmpty else { return [] }
        return Array((catalog.danmakuCommentsCache[id] ?? []).prefix(24))
    }

    var body: some View {
        let width = max(viewportWidth, 640)
        let items = activeComments
        let lanes = Self.buildNonOverlappingLanes(from: items, viewportWidth: width)
        let currentTrackID = player.current?.uniqueId ?? ""

        // Concrete `ZStack` so `.task` and `.onAppear` always execute reliably!
        ZStack(alignment: .topLeading) {
            Color.clear
                .frame(width: width, height: 64)
                .allowsHitTesting(false)

            if !lanes.isEmpty {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: isHovered || reduceMotion)) { context in
                    let t = effectiveTime(at: context.date)

                    ZStack(alignment: .topLeading) {
                        ForEach(lanes, id: \.laneIndex) { lane in
                            ForEach(lane.entries) { entry in
                                let worldX = lane.leadStartX + entry.offsetInLane - CGFloat(t * lane.speed)
                                let shifted = worldX - lane.wrapCut
                                let rem = shifted.truncatingRemainder(dividingBy: lane.cycleLength)
                                let posRem = rem < 0 ? rem + lane.cycleLength : rem
                                let wrappedX = posRem + lane.wrapCut

                                if wrappedX + entry.allocatedWidth > -20 && wrappedX < width + 20 {
                                    let rightEdge = wrappedX + entry.allocatedWidth
                                    let leftFade = min(max(rightEdge / 90.0, 0), 1)
                                    let rightFade = min(max((width - wrappedX) / 90.0, 0), 1)
                                    let edgeOpacity = Double(min(leftFade, rightFade))

                                    danmakuPill(for: entry)
                                        .opacity(edgeOpacity)
                                        .offset(x: wrappedX, y: CGFloat(lane.laneIndex) * 33)
                                }
                            }
                        }
                    }
                    .frame(width: width, height: 64, alignment: .topLeading)
                }
                .frame(width: width, height: 64, alignment: .topLeading)
                .onHover { hovering in
                    let now = Date()
                    if hovering, !isHovered {
                        pausedElapsed += max(0, now.timeIntervalSince(anchorDate))
                    }
                    anchorDate = now
                    isHovered = hovering
                }
            }
        }
        .frame(width: width, height: 64, alignment: .topLeading)
        .onAppear {
            pausedElapsed = 0
            anchorDate = .now
        }
        .onChange(of: currentTrackID) { _, _ in
            likedIDs = []
            pausedElapsed = 0
            anchorDate = .now
        }
        .task(id: "\(currentTrackID)|\(player.isDanmakuEnabled)") {
            guard player.isDanmakuEnabled, let track = player.current else { return }
            await catalog.loadDanmakuCommentsIfNeeded(for: track)
        }
    }

    private func effectiveTime(at date: Date) -> Double {
        guard !isHovered, !reduceMotion else { return pausedElapsed }
        return pausedElapsed + max(0, date.timeIntervalSince(anchorDate))
    }

    // MARK: - Exact Pixel Width Measurement & Shortest-Lane Packing

    private static func buildNonOverlappingLanes(
        from comments: [QishuiComment],
        viewportWidth: CGFloat
    ) -> [PreparedDanmakuLane] {
        guard !comments.isEmpty else { return [] }

        var laneEntries: [[PreparedDanmakuEntry]] = [[], []]
        var laneCursors: [CGFloat] = [0, 0]
        var laneMaxWidths: [CGFloat] = [180, 180]

        for item in comments {
            let (clipped, isImageOnly, measuredWidth) = measureEntry(for: item)
            let targetLane = laneCursors[0] <= laneCursors[1] ? 0 : 1
            let entry = PreparedDanmakuEntry(
                id: item.id,
                comment: item,
                clippedText: clipped,
                isImageOnly: isImageOnly,
                allocatedWidth: measuredWidth,
                offsetInLane: laneCursors[targetLane]
            )
            laneEntries[targetLane].append(entry)
            laneCursors[targetLane] += measuredWidth + interPillGap
            if measuredWidth > laneMaxWidths[targetLane] {
                laneMaxWidths[targetLane] = measuredWidth
            }
        }

        var result: [PreparedDanmakuLane] = []
        for idx in 0..<2 where !laneEntries[idx].isEmpty {
            let maxW = laneMaxWidths[idx]
            let cycleLen = max(laneCursors[idx], viewportWidth + maxW + 140)
            let cut = -(maxW + 50)
            let startX = idx == 0 ? viewportWidth * 0.24 : viewportWidth * 0.44
            let speed = idx == 0 ? 45.0 : 39.0
            result.append(
                PreparedDanmakuLane(
                    laneIndex: idx,
                    entries: laneEntries[idx],
                    maxPillWidth: maxW,
                    cycleLength: cycleLen,
                    wrapCut: cut,
                    leadStartX: startX,
                    speed: speed
                )
            )
        }
        return result
    }

    private static func measureEntry(for comment: QishuiComment) -> (clipped: String, isImageOnly: Bool, width: CGFloat) {
        let rawSingle = comment.content
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let isImageOnly = rawSingle.isEmpty
        let displayString: String = {
            if isImageOnly {
                return "\(comment.authorName) · \(tr("分享了图片"))"
            }
            if rawSingle.count <= maxCommentChars {
                return rawSingle
            }
            return String(rawSingle.prefix(maxCommentChars - 1)) + "…"
        }()

        var contentWidth: CGFloat = 0
        if isImageOnly {
            contentWidth = ceil((displayString as NSString).size(withAttributes: [.font: measureFont]).width)
        } else {
            let segments = QishuiEmojiCatalog.shared.tokenize(displayString, textExtra: nil)
            for seg in segments.prefix(12) {
                switch seg {
                case let .text(str), let .mention(str, _, _):
                    contentWidth += ceil((str as NSString).size(withAttributes: [.font: measureFont]).width) + 2
                case .emoji:
                    contentWidth += 17
                }
            }
        }

        let likes = comment.countDigged + 1
        let likeStr: String = {
            if comment.countDigged <= 0 { return "" }
            if likes >= 10_000 { return String(format: "%.1fw", Double(likes) / 10_000.0) }
            if likes >= 1_000 { return String(format: "%.1fk", Double(likes) / 10_000.0) }
            return "\(likes)"
        }()
        let likeTextW = likeStr.isEmpty
            ? 0
            : ceil((likeStr as NSString).size(withAttributes: [.font: countFont]).width) + 4

        // Avatar (18) + spacings (13) + heart (12) + likeTextW + horizontal padding (15) + safety cushion (24)
        let totalWidth = min(max(18 + 13 + contentWidth + 12 + likeTextW + 15 + 24, 110), 620)
        return (displayString, isImageOnly, ceil(totalWidth))
    }

    private func danmakuPill(for entry: PreparedDanmakuEntry) -> some View {
        let comment = entry.comment
        let isLiked = likedIDs.contains(comment.id) || comment.isDigged

        return Button {
            toggleLike(comment)
        } label: {
            HStack(spacing: 6.5) {
                if let avatarURL = comment.authorAvatarURL {
                    DesktopArtworkView(url: avatarURL, side: 18, cornerRadius: 9)
                        .frame(width: 18, height: 18)
                        .clipShape(.circle)
                } else {
                    Circle()
                        .fill(.white.opacity(0.22))
                        .frame(width: 18, height: 18)
                }

                danmakuRichText(entry: entry)
                    .lineLimit(1)
                    .truncationMode(.tail)

                HStack(spacing: 2.5) {
                    Image(systemName: isLiked ? "heart.fill" : "heart")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isLiked ? MusicTint.accent : .white.opacity(0.65))

                    let totalLikes = comment.countDigged + (likedIDs.contains(comment.id) && !comment.isDigged ? 1 : 0)
                    if totalLikes > 0 {
                        Text(totalLikes >= 10_000
                             ? String(format: "%.1fw", Double(totalLikes) / 10_000.0)
                             : (totalLikes >= 1_000 ? String(format: "%.1fk", Double(totalLikes) / 10_000.0) : "\(totalLikes)"))
                            .font(.system(size: 10, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.66))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 10)
            .frame(height: 26)
            .frame(maxWidth: entry.allocatedWidth, alignment: .leading)
            .background(.black.opacity(0.48), in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(.white.opacity(0.20), lineWidth: 0.55)
            }
            .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }

    @ViewBuilder
    private func danmakuRichText(entry: PreparedDanmakuEntry) -> some View {
        if entry.isImageOnly {
            Text(entry.clippedText)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        } else {
            let segments = QishuiEmojiCatalog.shared.tokenize(entry.clippedText, textExtra: nil)
            HStack(spacing: 1.5) {
                ForEach(Array(segments.prefix(12).enumerated()), id: \.offset) { _, seg in
                    switch seg {
                    case let .text(str):
                        Text(str)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.93))
                            .lineLimit(1)
                    case let .mention(str, _, _):
                        Text(str)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    case let .emoji(name, resourceName, _):
                        if let nsImg = QishuiEmojiCatalog.shared.image(forResourceName: resourceName) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                                .frame(width: 15, height: 15)
                        } else {
                            Text("[\(name)]")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                    }
                }
            }
        }
    }

    private func toggleLike(_ comment: QishuiComment) {
        guard let track = player.current else { return }
        let currentlyLiked = likedIDs.contains(comment.id) || comment.isDigged
        if currentlyLiked {
            likedIDs.remove(comment.id)
        } else {
            likedIDs.insert(comment.id)
        }
        let service = catalog.commentService
        Task {
            try? await service.setCommentDigged(
                trackID: track.uniqueId,
                commentID: comment.id,
                digged: !currentlyLiked
            )
        }
    }
}
