import AppKit
import Combine
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

// MARK: - 听歌档案与节律统计引擎

struct QipaoListeningReportSummary {
    struct TopArtistEntry: Identifiable {
        var id: String { artist.id.isEmpty ? artist.name : artist.id }
        let artist: QipaoArtist
        let trackCount: Int
        let rankWeight: Int
    }

    let totalHours: Int
    let totalMinutes: Int
    let weeklyMinutes: Int
    let heartedCount: Int
    let exploredCount: Int
    let peakHour: Int
    let hourlyCurve: [Double] // 24小时平滑归一化分布采样点
    let rawHourlyCounts: [Double]
    let personaTitleKey: String
    let personaSubtitleKey: String
    let topArtists: [TopArtistEntry]
    let topTracks: [QipaoTrack]
    let genreTags: [String]

    @MainActor
    static func build(
        session: QipaoSession,
        catalog: QipaoCatalogController,
        library: Library
    ) -> QipaoListeningReportSummary {
        let cloudEst = max(catalog.likedTracks.count, catalog.musicWallTracks.count) * 210
        let syncedSecs = session.stats?.listenDurationSeconds ?? catalog.musicWallListenSeconds
        let totalSecs = library.effectiveTotalListenSeconds(
            serverSeconds: syncedSecs,
            cloudEstimateSeconds: cloudEst
        )
        let hours = totalSecs / 3600
        let mins = (totalSecs % 3600) / 60

        let weekSecs = session.stats?.weekListenDurationSeconds ?? max(library.liveListenSeconds, library.recentlyPlayed.count * 215)
        let weekMins = max(1, weekSecs / 60)

        let hearted = max(catalog.likedTracks.count, library.favorites.count)
        var uniqueSongIDs = Set<String>()
        for t in catalog.musicWallTracks { uniqueSongIDs.insert(t.id) }
        for t in catalog.likedTracks { uniqueSongIDs.insert(t.id) }
        for t in catalog.cloudRecentTracks { uniqueSongIDs.insert(t.id) }
        for r in library.recentlyPlayed { uniqueSongIDs.insert(r.uniqueId) }
        let explored = max(uniqueSongIDs.count, library.songsHeardCount)

        var hourCounts = Array(repeating: 0.0, count: 24)
        let cal = Calendar.current
        for rec in library.recentlyPlayed where rec.date > 1_000_000_000 {
            let h = cal.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(rec.date)))
            if (0..<24).contains(h) { hourCounts[h] += 2.0 }
        }
        for fav in library.favorites where fav.createdAt > 1_000_000_000 {
            let h = cal.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(fav.createdAt)))
            if (0..<24).contains(h) { hourCounts[h] += 1.0 }
        }

        if hourCounts.reduce(0, +) < 1 {
            hourCounts = [
                0.30, 0.18, 0.09, 0.04, 0.03, 0.05, 0.12, 0.24,
                0.38, 0.45, 0.50, 0.44, 0.40, 0.46, 0.54, 0.58,
                0.63, 0.70, 0.76, 0.84, 0.93, 1.00, 0.86, 0.56
            ]
        }

        let peakHour = hourCounts.enumerated().max(by: { $0.element < $1.element })?.offset ?? 21

        var smoothed = Array(repeating: 0.0, count: 24)
        for i in 0..<24 {
            let m2 = hourCounts[(i + 22) % 24]
            let m1 = hourCounts[(i + 23) % 24]
            let c0 = hourCounts[i]
            let p1 = hourCounts[(i + 1) % 24]
            let p2 = hourCounts[(i + 2) % 24]
            smoothed[i] = m2 * 0.08 + m1 * 0.22 + c0 * 0.40 + p1 * 0.22 + p2 * 0.08
        }
        let maxSample = max(smoothed.max() ?? 1.0, 0.001)
        let normalizedCurve = smoothed.map { min(1.0, max(0.05, $0 / maxSample)) }

        let (personaKey, subtitleKey): (String, String) = {
            if peakHour >= 22 || peakHour <= 3 {
                return ("深夜漫游家", "越夜越清醒，旋律是你深夜最忠实的陪伴")
            }
            if hours >= 500 {
                return ("高解析音质控", "偏爱纯粹细腻的声学层次与丰富曲库探索")
            }
            if hearted >= 80 {
                return ("旋律收藏家", "在万千旋律中精准捕捉打动人心的好歌")
            }
            return ("全天候乐迷", "无论清晨通勤还是午后小憩，音乐始终在线")
        }()

        var artistBucket: [String: (artist: QipaoArtist, rankWeight: Int, trackIDs: Set<String>)] = [:]
        func ingest(_ tracks: [QipaoTrack], weight: Int) {
            for (idx, trk) in tracks.enumerated() {
                let rankBonus = max(1, (tracks.count - idx) / 8)
                for art in (trk.artists ?? []) {
                    let cleanName = art.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleanName.isEmpty else { continue }
                    let key = art.id.isEmpty ? cleanName.lowercased() : art.id
                    var cur = artistBucket[key] ?? (art, 0, [])
                    if cur.artist.avatarURL == nil, art.avatarURL != nil {
                        cur.artist = art
                    }
                    cur.rankWeight += weight + rankBonus
                    cur.trackIDs.insert(trk.id)
                    artistBucket[key] = cur
                }
            }
        }
        ingest(catalog.musicWallTracks, weight: 6)
        ingest(catalog.cloudRecentTracks, weight: 3)
        ingest(catalog.likedTracks, weight: 3)

        let topArtists = artistBucket.values
            .sorted {
                if $0.trackIDs.count != $1.trackIDs.count {
                    return $0.trackIDs.count > $1.trackIDs.count
                }
                return $0.rankWeight > $1.rankWeight
            }
            .prefix(5)
            .map { TopArtistEntry(artist: $0.artist, trackCount: $0.trackIDs.count, rankWeight: $0.rankWeight) }

        var seenTracks = Set<String>()
        var topTracks: [QipaoTrack] = []
        for candidate in (catalog.musicWallTracks + catalog.likedTracks + catalog.cloudRecentTracks) {
            if !candidate.isVideoMedia, seenTracks.insert(candidate.id).inserted {
                topTracks.append(candidate)
                if topTracks.count >= 5 { break }
            }
        }

        let rawTags = catalog.musicWallTags
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let tags = rawTags.isEmpty
            ? ["Pop", "Indie", "R&B", "Lossless"]
            : Array(rawTags.prefix(4))

        return QipaoListeningReportSummary(
            totalHours: hours,
            totalMinutes: mins,
            weeklyMinutes: weekMins,
            heartedCount: hearted,
            exploredCount: explored,
            peakHour: peakHour,
            hourlyCurve: normalizedCurve,
            rawHourlyCounts: hourCounts,
            personaTitleKey: personaKey,
            personaSubtitleKey: subtitleKey,
            topArtists: topArtists,
            topTracks: topTracks,
            genreTags: tags
        )
    }
}

// MARK: - 24小时单调三次样条曲线几何缓存

@MainActor
private enum ListeningWaveGeometryCache {
    struct Entry {
        let samples: [Double]
        let width: Int
        let height: Int
        let points: [CGPoint]
        let curvePath: Path
        let fillPath: Path
        let guidePath: Path
    }

    private static var lastEntry: Entry?

    static func resolve(samples: [Double], in size: CGSize) -> Entry? {
        let wKey = Int((size.width * 2).rounded())
        let hKey = Int((size.height * 2).rounded())
        if let cached = lastEntry,
           cached.width == wKey,
           cached.height == hKey,
           cached.samples == samples {
            return cached
        }

        let points = DesktopListeningReportSheet.wavePoints(samples: samples, in: size)
        guard points.count == 24 else { return nil }

        let curve = DesktopListeningReportSheet.smoothWavePath(through: points)
        var fill = curve
        fill.addLine(to: CGPoint(x: points[23].x, y: size.height))
        fill.addLine(to: CGPoint(x: points[0].x, y: size.height))
        fill.closeSubpath()

        var guide = Path()
        for tick in [0, 6, 12, 18, 23] {
            let x = points[tick].x
            guide.move(to: CGPoint(x: x, y: 4))
            guide.addLine(to: CGPoint(x: x, y: size.height))
        }

        let built = Entry(
            samples: samples,
            width: wKey,
            height: hKey,
            points: points,
            curvePath: curve,
            fillPath: fill,
            guidePath: guide
        )
        lastEntry = built
        return built
    }
}

// MARK: - 音乐基因与听歌报告弹窗视图

struct DesktopListeningReportSheet: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var artwork: CoverArtwork

    @State private var avatarImage: NSImage?
    @State private var cachedSummary: QipaoListeningReportSummary?

    private static let decimalFormatter: NumberFormatter = {
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        return fmt
    }()

    private var summaryFingerprint: String {
        "\(session.stats?.listenDurationSeconds ?? -1)|\(session.stats?.weekListenDurationSeconds ?? -1)|\(catalog.musicWallListenSeconds ?? -1)|\(catalog.musicWallTracks.count)|\(catalog.likedTracks.count)|\(catalog.cloudRecentTracks.count)|\(library.favorites.count)|\(library.recentlyPlayed.count)|\(library.liveListenSeconds)"
    }

    private var activeSummary: QipaoListeningReportSummary {
        if let cachedSummary {
            return cachedSummary
        }
        return QipaoListeningReportSummary.build(
            session: session,
            catalog: catalog,
            library: library
        )
    }

    var body: some View {
        let lang = AppLocalization.shared.language
        let summary = activeSummary

        VStack(spacing: 0) {
            editorialTopBar(summary: summary, language: lang)

            hairline

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    editorialHeroSection(summary: summary, language: lang)
                        .padding(.top, 26)
                        .padding(.bottom, 24)

                    hairline

                    ListeningReportWaveHorizonSection(
                        hourlyCurve: summary.hourlyCurve,
                        peakHour: summary.peakHour
                    )
                    .padding(.top, 20)
                    .padding(.bottom, 22)

                    hairline

                    editorialIndexColumns(summary: summary)
                        .padding(.top, 22)
                        .padding(.bottom, 26)
                }
                .padding(.horizontal, 34)
            }
        }
        .frame(width: 848, height: 656)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            cachedSummary = QipaoListeningReportSummary.build(
                session: session,
                catalog: catalog,
                library: library
            )
        }
        .onChange(of: summaryFingerprint) { _, _ in
            cachedSummary = QipaoListeningReportSummary.build(
                session: session,
                catalog: catalog,
                library: library
            )
        }
        .task {
            if let avatarURL = session.profile?.bestAvatarURL {
                avatarImage = await artwork.load(url: avatarURL, side: 160)
            }
        }
    }

    private var hairline: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.085))
            .frame(height: 0.5)
    }

    // MARK: - 顶部报告标题与导出操作栏

    private func editorialTopBar(summary: QipaoListeningReportSummary, language: AppLanguage) -> some View {
        HStack(spacing: 10) {
            DesktopAccountMark(size: 28)

            Text(session.profile?.displayName ?? tr("汽水音乐用户"))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text("·")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(.tertiary)

            Text(tr("我的音乐基因与听歌报告"))
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 16)

            SurfaceGlassContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        copyReportCard(summary: summary, language: language)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(tr("复制报告卡片"))
                                .font(.system(size: 11.5, weight: .medium))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(SurfaceGlassPillButtonStyle(horizontalPadding: 12, verticalPadding: 5.5, minHeight: 29))

                    Button {
                        saveReportCard(summary: summary, language: language)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(tr("保存报告 PNG…"))
                                .font(.system(size: 11.5, weight: .semibold))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(SurfaceCodaPrimaryPlayButtonStyle(minWidth: 126, height: 29))

                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(SurfaceGlassCircleButtonStyle(size: 29))
                }
            }
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 14)
    }

    // MARK: - 累计聆听时长与音乐人格概览区

    private func editorialHeroSection(summary: QipaoListeningReportSummary, language: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 28) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("累计聆听"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(Self.formattedInteger(summary.totalHours))
                            .font(.system(size: 54, weight: .semibold).monospacedDigit())
                            .kerning(-2.0)
                            .foregroundStyle(.primary)

                        Text("h")
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 6)

                        Text("\(summary.totalMinutes)")
                            .font(.system(size: 34, weight: .regular).monospacedDigit())
                            .kerning(-1.0)
                            .foregroundStyle(.primary.opacity(0.86))

                        Text("m")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 20)

                VStack(alignment: .trailing, spacing: 8) {
                    Text(tr("音乐人格"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.tertiary)

                    Text(tr(summary.personaTitleKey))
                        .font(.system(size: 24, weight: .bold))
                        .kerning(-0.4)
                        .foregroundStyle(.primary)

                    Text(tr(summary.personaSubtitleKey))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 320, alignment: .trailing)

                    HStack(spacing: 6) {
                        ForEach(summary.genreTags, id: \.self) { rawTag in
                            let label = language == .zhHant ? QipaoL10n.toTraditionalChinese(rawTag) : tr(rawTag)
                            Text(label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 9.5)
                                .padding(.vertical, 3.5)
                                .surfaceLiquidGlass(in: Capsule(), shadowRadius: 3, shadowY: 1)
                        }
                    }
                    .padding(.top, 3)
                }
            }

            HStack(spacing: 24) {
                inlineMetric(
                    label: tr("我红心收藏"),
                    value: tr("\(summary.heartedCount) 首")
                )

                verticalHairline

                inlineMetric(
                    label: tr("听过作品"),
                    value: tr("\(summary.exploredCount) 首")
                )

                verticalHairline

                inlineMetric(
                    label: tr("黄金听歌时段"),
                    value: String(format: "%02d:00 – %02d:00", summary.peakHour, (summary.peakHour + 2) % 24)
                )

                Spacer(minLength: 0)
            }
        }
    }

    private var verticalHairline: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.10))
            .frame(width: 0.5, height: 24)
    }

    private func inlineMetric(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            Text(value)
                .font(.system(size: 14.5, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - 双栏挚爱歌手与常听单曲榜单

    private func editorialIndexColumns(summary: QipaoListeningReportSummary) -> some View {
        let maxCount = max(summary.topArtists.first?.trackCount ?? 1, 1)

        return HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("挚爱歌手 Top 5"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                ForEach(Array(summary.topArtists.enumerated()), id: \.element.id) { idx, entry in
                    let ratio = CGFloat(entry.trackCount) / CGFloat(maxCount)

                    Button {
                        guard !entry.artist.id.isEmpty else { return }
                        let targetArtist = entry.artist
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(200))
                            model.ui.navigate(to: .artist(targetArtist))
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", idx + 1))
                                .font(.system(size: 11.5, weight: idx == 0 ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(idx == 0 ? MusicTint.accent : Color.secondary.opacity(0.65))
                                .frame(width: 20, alignment: .leading)

                            DesktopArtworkView(url: entry.artist.avatarURL, side: 38, cornerRadius: 19)
                                .frame(width: 38, height: 38)
                                .clipShape(.circle)
                                .overlay {
                                    Circle().strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                                }

                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(entry.artist.name)
                                        .font(.system(size: 13.5, weight: idx == 0 ? .semibold : .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)

                                    Spacer(minLength: 8)

                                    Text(tr("\(entry.trackCount) 首"))
                                        .font(.system(size: 11.5, weight: .regular).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                GeometryReader { barGeo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.07))
                                            .frame(height: 2.5)

                                        Capsule()
                                            .fill(idx == 0 ? MusicTint.accent : Color.primary.opacity(0.38))
                                            .frame(width: max(8, barGeo.size.width * ratio), height: 2.5)
                                    }
                                }
                                .frame(height: 2.5)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(.rect)
                    }
                    .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 9))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(Color.primary.opacity(0.085))
                .frame(width: 0.5)

            VStack(alignment: .leading, spacing: 10) {
                Text(tr("常听单曲 Top 5"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                ForEach(Array(summary.topTracks.enumerated()), id: \.element.id) { idx, track in
                    ListeningReportTopTrackRow(
                        index: idx,
                        track: track,
                        player: model.player,
                        reduceMotion: reduceMotion
                    ) {
                        library.upsertQipaoTracks(summary.topTracks)
                        model.player.play(track, in: summary.topTracks)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - 曲线采样与格式化辅助方法

    fileprivate static func formattedInteger(_ value: Int) -> String {
        decimalFormatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    fileprivate static func wavePoints(samples: [Double], in size: CGSize) -> [CGPoint] {
        guard samples.count >= 2 else { return [] }
        let topPad: CGFloat = 14
        let bottomPad: CGFloat = 8
        let usableH = max(16, size.height - topPad - bottomPad)
        return samples.enumerated().map { idx, val in
            let x = CGFloat(idx) / CGFloat(samples.count - 1) * size.width
            let y = topPad + usableH * (1.0 - CGFloat(min(max(val, 0), 1)))
            return CGPoint(x: x, y: y)
        }
    }

    fileprivate static func smoothWavePath(through points: [CGPoint]) -> Path {
        var path = Path()
        let n = points.count
        guard n > 0 else { return path }
        path.move(to: points[0])
        if n == 1 { return path }
        if n == 2 {
            path.addLine(to: points[1])
            return path
        }

        var dx = Array(repeating: CGFloat(0), count: n - 1)
        var delta = Array(repeating: CGFloat(0), count: n - 1)
        for i in 0..<(n - 1) {
            let h = max(points[i + 1].x - points[i].x, 0.0001)
            dx[i] = h
            delta[i] = (points[i + 1].y - points[i].y) / h
        }

        var m = Array(repeating: CGFloat(0), count: n)
        m[0] = delta[0]
        m[n - 1] = delta[n - 2]
        for i in 1..<(n - 1) {
            if delta[i - 1] * delta[i] <= 0 {
                m[i] = 0
            } else {
                m[i] = (delta[i - 1] + delta[i]) * 0.5
            }
        }

        for i in 0..<(n - 1) {
            if abs(delta[i]) < 1e-6 {
                m[i] = 0
                m[i + 1] = 0
            } else {
                let alpha = m[i] / delta[i]
                let beta = m[i + 1] / delta[i]
                let hyp = hypot(alpha, beta)
                if hyp > 3.0 {
                    let tau = 3.0 / hyp
                    m[i] = tau * alpha * delta[i]
                    m[i + 1] = tau * beta * delta[i]
                }
            }
        }

        for i in 0..<(n - 1) {
            let p1 = points[i]
            let p2 = points[i + 1]
            let h = dx[i]
            let cp1 = CGPoint(x: p1.x + h / 3.0, y: p1.y + m[i] * h / 3.0)
            let cp2 = CGPoint(x: p2.x - h / 3.0, y: p2.y - m[i + 1] * h / 3.0)
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        return path
    }

    // MARK: - 高清分享卡片渲染与导出

    private func renderShareCard(summary: QipaoListeningReportSummary, language: AppLanguage) -> (NSImage, Data)? {
        let card = SonicAuraExportCard(
            nickname: session.profile?.displayName ?? QipaoL10n.s("汽水音乐用户", language: language),
            avatarImage: avatarImage,
            summary: summary,
            language: language
        )
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0
        guard let nsImg = renderer.nsImage,
              let tiff = nsImg.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            return nil
        }
        return (nsImg, png)
    }

    private func copyReportCard(summary: QipaoListeningReportSummary, language: AppLanguage) {
        guard let (img, png) = renderShareCard(summary: summary, language: language) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        pb.writeObjects([img])
        catalog.showToast("已复制 @3x 高清听歌报告卡片到剪贴板")
    }

    private func saveReportCard(summary: QipaoListeningReportSummary, language: AppLanguage) {
        guard let (_, png) = renderShareCard(summary: summary, language: language) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "气泡音 - \(QipaoL10n.s("听歌报告", language: language)).png"
        if panel.runModal() == .OK, let url = panel.url {
            try? png.write(to: url, options: .atomic)
            catalog.showToast("已保存高清听歌报告图片")
        }
    }
}

private struct SonicAuraExportCard: View {
    let nickname: String
    let avatarImage: NSImage?
    let summary: QipaoListeningReportSummary
    let language: AppLanguage

    var body: some View {
        ZStack {
            Color(red: 0.045, green: 0.045, blue: 0.05)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if let avatarImage {
                        Image(nsImage: avatarImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 34, height: 34)
                            .clipShape(.circle)
                    } else {
                        Circle()
                            .fill(.white.opacity(0.12))
                            .frame(width: 34, height: 34)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(nickname)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(QipaoL10n.s("听歌报告", language: language))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.50))
                    }

                    Spacer()

                    Text(QipaoL10n.s("气泡音", language: language))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                }
                .padding(.bottom, 18)

                exportHairline

                VStack(alignment: .leading, spacing: 6) {
                    Text(QipaoL10n.s("累计聆听", language: language))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.48))

                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(DesktopListeningReportSheet.formattedInteger(summary.totalHours))
                            .font(.system(size: 46, weight: .semibold).monospacedDigit())
                            .kerning(-1.8)
                            .foregroundStyle(.white)
                        Text("h")
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(.white.opacity(0.55))
                            .padding(.trailing, 4)
                        Text("\(summary.totalMinutes)")
                            .font(.system(size: 28, weight: .regular).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.88))
                        Text("m")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(.white.opacity(0.55))
                    }

                    Text(QipaoL10n.s(summary.personaTitleKey, language: language))
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.94))
                        .padding(.top, 4)

                    Text("\(QipaoL10n.s("\(summary.heartedCount) 首", language: language)) · \(QipaoL10n.s("\(summary.exploredCount) 首", language: language)) · \(String(format: "%02d:00", summary.peakHour))")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.50))
                }
                .padding(.vertical, 18)

                exportHairline

                Canvas { context, size in
                    let pts = DesktopListeningReportSheet.wavePoints(samples: summary.hourlyCurve, in: size)
                    guard pts.count == 24 else { return }
                    let wave = DesktopListeningReportSheet.smoothWavePath(through: pts)
                    var fill = wave
                    fill.addLine(to: CGPoint(x: pts[23].x, y: size.height))
                    fill.addLine(to: CGPoint(x: pts[0].x, y: size.height))
                    fill.closeSubpath()
                    context.fill(
                        fill,
                        with: .linearGradient(
                            Gradient(colors: [.white.opacity(0.16), .white.opacity(0.0)]),
                            startPoint: CGPoint(x: size.width * 0.5, y: 0),
                            endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                        )
                    )
                    context.stroke(wave, with: .color(.white.opacity(0.82)), lineWidth: 1.2)
                }
                .frame(height: 46)
                .padding(.vertical, 14)

                exportHairline

                VStack(alignment: .leading, spacing: 7) {
                    Text(QipaoL10n.s("挚爱歌手 Top 5", language: language))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.46))

                    ForEach(Array(summary.topArtists.prefix(3).enumerated()), id: \.offset) { idx, item in
                        HStack {
                            Text(String(format: "%02d  %@", idx + 1, item.artist.name))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                                .lineLimit(1)
                            Spacer()
                            Text(QipaoL10n.s("\(item.trackCount) 首", language: language))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.48))
                        }
                    }
                }
                .padding(.top, 16)

                VStack(alignment: .leading, spacing: 7) {
                    Text(QipaoL10n.s("常听单曲 Top 5", language: language))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.46))

                    ForEach(Array(summary.topTracks.prefix(3).enumerated()), id: \.offset) { idx, track in
                        Text(String(format: "%02d  %@ — %@", idx + 1, track.name, track.artistDisplayName))
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                }
                .padding(.top, 14)

                Spacer(minLength: 0)
            }
            .padding(28)
        }
        .overlay {
            Rectangle().strokeBorder(.white.opacity(0.10), lineWidth: 0.5)
        }
        .frame(width: 380, height: 560)
    }

    private var exportHairline: some View {
        Rectangle()
            .fill(.white.opacity(0.10))
            .frame(height: 0.5)
    }
}

// MARK: - 独立24小时听歌节律曲线与单曲行叶子组件

private struct ListeningReportWaveHorizonSection: View {
    let hourlyCurve: [Double]
    let peakHour: Int

    @State private var hoveredHour: Int?

    var body: some View {
        let safePeak = min(max(0, peakHour), max(0, hourlyCurve.count - 1))
        let activeHour = min(max(0, hoveredHour ?? safePeak), max(0, hourlyCurve.count - 1))
        let activeDensity = hourlyCurve.indices.contains(activeHour)
            ? Int((hourlyCurve[activeHour] * 100).rounded())
            : 0

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("24 小时听歌节律"))
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Text(String(format: "%02d:00  ·  %d%%", activeHour, activeDensity))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(MusicTint.accent)
            }

            GeometryReader { geo in
                let width = max(geo.size.width, 200)
                let height: CGFloat = 88

                Canvas { context, size in
                    guard let cached = ListeningWaveGeometryCache.resolve(samples: hourlyCurve, in: size) else {
                        return
                    }

                    context.stroke(
                        cached.guidePath,
                        with: .color(.primary.opacity(0.055)),
                        style: StrokeStyle(lineWidth: 0.5, dash: [2, 3])
                    )

                    context.fill(
                        cached.fillPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                MusicTint.accent.opacity(0.20),
                                MusicTint.accent.opacity(0.05),
                                Color.clear
                            ]),
                            startPoint: CGPoint(x: size.width * 0.5, y: 0),
                            endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                        )
                    )

                    context.stroke(
                        cached.curvePath,
                        with: .color(MusicTint.accent.opacity(0.88)),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                    )

                    let focusPt = cached.points[activeHour]
                    var stem = Path()
                    stem.move(to: CGPoint(x: focusPt.x, y: focusPt.y + 4))
                    stem.addLine(to: CGPoint(x: focusPt.x, y: size.height))
                    context.stroke(
                        stem,
                        with: .color(MusicTint.accent.opacity(0.32)),
                        style: StrokeStyle(lineWidth: 0.7)
                    )

                    let haloRect = CGRect(x: focusPt.x - 6, y: focusPt.y - 6, width: 12, height: 12)
                    context.fill(Path(ellipseIn: haloRect), with: .color(MusicTint.accent.opacity(0.22)))

                    let dotRect = CGRect(x: focusPt.x - 3, y: focusPt.y - 3, width: 6, height: 6)
                    context.fill(Path(ellipseIn: dotRect), with: .color(MusicTint.accent))
                }
                .frame(width: width, height: height)
                .contentShape(.rect)
                .onContinuousHover { phase in
                    switch phase {
                    case let .active(loc):
                        let clamped = min(max(0, loc.x / max(width, 1)), 1)
                        let idx = min(23, max(0, Int((clamped * 23.0).rounded())))
                        if hoveredHour != idx {
                            hoveredHour = idx
                        }
                    case .ended:
                        hoveredHour = nil
                    }
                }
            }
            .frame(height: 88)

            HStack {
                ForEach([0, 6, 12, 18, 23], id: \.self) { tick in
                    Text(String(format: "%02d:00", tick))
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(.tertiary)
                    if tick != 23 {
                        Spacer()
                    }
                }
            }
        }
    }
}

private struct ListeningReportTopTrackRow: View {
    let index: Int
    let track: QipaoTrack
    let player: Player
    let reduceMotion: Bool
    let onPlay: () -> Void

    @State private var isHovered = false
    @State private var isCurrent = false
    @State private var isPlaying = false

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                Text(String(format: "%02d", index + 1))
                    .font(.system(size: 11.5, weight: index == 0 || isCurrent ? .semibold : .regular, design: .monospaced))
                    .foregroundStyle(index == 0 || isCurrent ? MusicTint.accent : Color.secondary.opacity(0.65))
                    .frame(width: 20, alignment: .leading)

                DesktopArtworkView(track: track, side: 38, cornerRadius: 7)
                    .frame(width: 38, height: 38)
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                    }

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.name)
                        .font(.system(size: 13.5, weight: index == 0 || isCurrent ? .semibold : .medium))
                        .foregroundStyle(isCurrent ? MusicTint.accent : .primary)
                        .lineLimit(1)

                    Text(track.artistDisplayName)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if isCurrent {
                    AIWaveformShimmerBars(isActive: isPlaying, reduceMotion: reduceMotion)
                } else if isHovered {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(MusicTint.accent)
                } else if let secs = track.durationSeconds, secs > 0 {
                    Text(String(format: "%d:%02d", secs / 60, secs % 60))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(SurfaceGlassRowButtonStyle(cornerRadius: 9))
        .onHover { isHovered = $0 }
        .onAppear {
            isCurrent = (player.current?.uniqueId == track.uniqueId)
            isPlaying = player.isPlaying
        }
        .onReceive(player.$current) { nextCurrent in
            let match = (nextCurrent?.uniqueId == track.uniqueId)
            if isCurrent != match {
                isCurrent = match
            }
        }
        .onReceive(player.$isPlaying.removeDuplicates()) { nextPlaying in
            if isPlaying != nextPlaying {
                isPlaying = nextPlaying
            }
        }
    }
}
