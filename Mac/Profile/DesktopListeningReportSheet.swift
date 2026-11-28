import AppKit
import QipaoCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

// MARK: - Listening Archive & Acoustic Rhythm Engine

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
    let hourlyCurve: [Double] // 24 smooth normalized samples (0..1)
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
        let totalSecs = library.effectiveTotalListenSeconds(
            serverSeconds: session.stats?.listenDurationSeconds ?? catalog.musicWallListenSeconds,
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

        // Compute 24-hour listening density from timestamps (`recentlyPlayed` + `favorites`)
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

        // Circular 5-tap Gaussian smoothing so discrete play timestamps form a calm, organic wave
        // while preserving exact peak hour prominence.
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

        // Editorial Persona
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

        // Aggregate Top 5 Artists across Music Wall, Cloud Recent, and Liked Songs.
        // Sort strictly by unique track count first (with rankWeight as tie-breaker) so #1 always has >= #2 >= #3 tracks.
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

        // Top 5 Signature Tracks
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

// MARK: - Monochrome Swiss Editorial Listening Report Sheet (`听歌报告`)

struct DesktopListeningReportSheet: View {
    @Environment(DesktopAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var session: QipaoSession
    @EnvironmentObject private var catalog: QipaoCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var artwork: CoverArtwork

    @State private var avatarImage: NSImage?
    @State private var hoveredHour: Int?
    @State private var hoveredArtistID: String?
    @State private var hoveredTrackID: String?
    @State private var isCopyHovered = false
    @State private var isSaveHovered = false
    @State private var isCloseHovered = false

    var body: some View {
        let lang = AppLocalization.shared.language
        let summary = QipaoListeningReportSummary.build(
            session: session,
            catalog: catalog,
            library: library
        )

        VStack(spacing: 0) {
            editorialTopBar(summary: summary, language: lang)

            hairline

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    editorialHeroSection(summary: summary, language: lang)
                        .padding(.top, 26)
                        .padding(.bottom, 24)

                    hairline

                    acousticHorizonSection(summary: summary)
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
        .frame(width: 840, height: 650)
        .background(Color(nsColor: .windowBackgroundColor))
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

    // MARK: - Quiet Minimalist Top Bar

    private func editorialTopBar(summary: QipaoListeningReportSummary, language: AppLanguage) -> some View {
        HStack(spacing: 10) {
            DesktopAccountMark(size: 26)

            Text(session.profile?.displayName ?? tr("汽水音乐用户"))
                .font(.system(size: 13, weight: .semibold))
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

            Button {
                copyReportCard(summary: summary, language: language)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10.5, weight: .medium))
                    Text(tr("复制报告卡片"))
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(isCopyHovered ? .primary : .secondary)
                .padding(.horizontal, 11)
                .frame(height: 27)
                .background(Color.primary.opacity(isCopyHovered ? 0.08 : 0.035), in: .capsule)
                .overlay {
                    Capsule().strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.5)
                }
            }
            .buttonStyle(.plain)
            .onHover { isCopyHovered = $0 }

            Button {
                saveReportCard(summary: summary, language: language)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.down.to.line")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(tr("保存报告 PNG…"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                .padding(.horizontal, 12)
                .frame(height: 27)
                .background(Color.primary.opacity(isSaveHovered ? 0.84 : 0.94), in: .capsule)
            }
            .buttonStyle(.plain)
            .onHover { isSaveHovered = $0 }

            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isCloseHovered ? .primary : .secondary)
                    .frame(width: 27, height: 27)
                    .background(Color.primary.opacity(isCloseHovered ? 0.09 : 0.04), in: .circle)
                    .overlay {
                        Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    }
            }
            .buttonStyle(.plain)
            .onHover { isCloseHovered = $0 }
            .padding(.leading, 2)
        }
        .padding(.horizontal, 34)
        .padding(.vertical, 15)
    }

    // MARK: - Monumental Editorial Hero & Inline Telemetry Ledger

    private func editorialHeroSection(summary: QipaoListeningReportSummary, language: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 28) {
                // Left: Monumental Tabular Listening Duration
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

                // Right: Architectural Persona & Dashed Monochrome Genre Tags
                VStack(alignment: .trailing, spacing: 8) {
                    Text(tr("音乐人格"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.tertiary)

                    Text(tr(summary.personaTitleKey))
                        .font(.system(size: 24, weight: .semibold))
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
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8.5)
                                .padding(.vertical, 3.5)
                                .overlay {
                                    Capsule()
                                        .strokeBorder(
                                            Color.primary.opacity(0.18),
                                            style: StrokeStyle(lineWidth: 0.6, dash: [3, 2.5])
                                        )
                                }
                        }
                    }
                    .padding(.top, 3)
                }
            }

            // Inline Typographic Telemetry Strip (Zero Boxes)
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

    // MARK: - Continuous 24-Hour Catmull-Rom Acoustic Wave

    private func acousticHorizonSection(summary: QipaoListeningReportSummary) -> some View {
        let activeHour = hoveredHour ?? summary.peakHour
        let activeDensity = Int((summary.hourlyCurve[activeHour] * 100).rounded())

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr("24 小时听歌节律"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Text(String(format: "%02d:00  ·  %d%%", activeHour, activeDensity))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.82))
            }

            GeometryReader { geo in
                let width = max(geo.size.width, 200)
                let height: CGFloat = 88

                Canvas { context, size in
                    let points = Self.wavePoints(samples: summary.hourlyCurve, in: size)
                    guard points.count == 24 else { return }

                    // Subtle vertical quarter-day guide lines (00, 06, 12, 18, 23)
                    for tick in [0, 6, 12, 18, 23] {
                        let x = points[tick].x
                        var guide = Path()
                        guide.move(to: CGPoint(x: x, y: 4))
                        guide.addLine(to: CGPoint(x: x, y: size.height))
                        context.stroke(
                            guide,
                            with: .color(.primary.opacity(0.055)),
                            style: StrokeStyle(lineWidth: 0.5, dash: [2, 3])
                        )
                    }

                    let curvePath = Self.smoothWavePath(through: points)
                    var fillPath = curvePath
                    fillPath.addLine(to: CGPoint(x: points[23].x, y: size.height))
                    fillPath.addLine(to: CGPoint(x: points[0].x, y: size.height))
                    fillPath.closeSubpath()

                    context.fill(
                        fillPath,
                        with: .linearGradient(
                            Gradient(colors: [
                                Color.primary.opacity(0.15),
                                Color.primary.opacity(0.04),
                                Color.primary.opacity(0.0)
                            ]),
                            startPoint: CGPoint(x: size.width * 0.5, y: 0),
                            endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                        )
                    )

                    context.stroke(
                        curvePath,
                        with: .color(.primary.opacity(0.78)),
                        style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round)
                    )

                    // Active / Peak marker
                    let focusPt = points[activeHour]
                    var stem = Path()
                    stem.move(to: CGPoint(x: focusPt.x, y: focusPt.y + 4))
                    stem.addLine(to: CGPoint(x: focusPt.x, y: size.height))
                    context.stroke(
                        stem,
                        with: .color(.primary.opacity(0.24)),
                        style: StrokeStyle(lineWidth: 0.6)
                    )

                    let haloRect = CGRect(x: focusPt.x - 5.5, y: focusPt.y - 5.5, width: 11, height: 11)
                    context.fill(Path(ellipseIn: haloRect), with: .color(.primary.opacity(0.14)))

                    let dotRect = CGRect(x: focusPt.x - 2.75, y: focusPt.y - 2.75, width: 5.5, height: 5.5)
                    context.fill(Path(ellipseIn: dotRect), with: .color(.primary))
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

    // MARK: - Borderless Two-Column Editorial Index (`挚爱歌手` | `常听单曲`)

    private func editorialIndexColumns(summary: QipaoListeningReportSummary) -> some View {
        let maxCount = max(summary.topArtists.first?.trackCount ?? 1, 1)

        return HStack(alignment: .top, spacing: 28) {
            // Left Column: Top 5 Artists (Strictly ordered by song count, clickable)
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("挚爱歌手 Top 5"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                ForEach(Array(summary.topArtists.enumerated()), id: \.element.id) { idx, entry in
                    let isHovered = hoveredArtistID == entry.id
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
                                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(idx == 0 ? .primary : .tertiary)
                                .frame(width: 20, alignment: .leading)

                            DesktopArtworkView(url: entry.artist.avatarURL, side: 36, cornerRadius: 18)
                                .frame(width: 36, height: 36)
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
                                            .fill(Color.primary.opacity(0.06))
                                            .frame(height: 2)

                                        Capsule()
                                            .fill(Color.primary.opacity(idx == 0 ? 0.78 : 0.34))
                                            .frame(width: max(8, barGeo.size.width * ratio), height: 2)
                                    }
                                }
                                .frame(height: 2)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            Color.primary.opacity(isHovered ? 0.055 : 0),
                            in: .rect(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            hoveredArtistID = hovering ? entry.id : (hoveredArtistID == entry.id ? nil : hoveredArtistID)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(Color.primary.opacity(0.085))
                .frame(width: 0.5)

            // Right Column: Top 5 Signature Tracks (Click to play immediately)
            VStack(alignment: .leading, spacing: 10) {
                Text(tr("常听单曲 Top 5"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 2)

                ForEach(Array(summary.topTracks.enumerated()), id: \.element.id) { idx, track in
                    let isHovered = hoveredTrackID == track.id
                    let isCurrent = player.current?.uniqueId == track.uniqueId

                    Button {
                        library.upsertQipaoTracks(summary.topTracks)
                        player.play(track, in: summary.topTracks)
                    } label: {
                        HStack(spacing: 12) {
                            Text(String(format: "%02d", idx + 1))
                                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(idx == 0 || isCurrent ? .primary : .tertiary)
                                .frame(width: 20, alignment: .leading)

                            DesktopArtworkView(track: track, side: 36, cornerRadius: 6)
                                .frame(width: 36, height: 36)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5)
                                }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.name)
                                    .font(.system(size: 13.5, weight: idx == 0 || isCurrent ? .semibold : .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Text(track.artistDisplayName)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 8)

                            if isCurrent {
                                Image(systemName: "waveform")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.primary)
                            } else if isHovered {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(.primary.opacity(0.75))
                            } else if let secs = track.durationSeconds, secs > 0 {
                                Text(String(format: "%d:%02d", secs / 60, secs % 60))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            Color.primary.opacity(isHovered || isCurrent ? 0.055 : 0),
                            in: .rect(cornerRadius: 8, style: .continuous)
                        )
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                            hoveredTrackID = hovering ? track.id : (hoveredTrackID == track.id ? nil : hoveredTrackID)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Wave Geometry Helpers

    fileprivate static func formattedInteger(_ value: Int) -> String {
        let fmt = NumberFormatter()
        fmt.numberStyle = .decimal
        return fmt.string(from: NSNumber(value: value)) ?? "\(value)"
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

    /// Fritsch–Carlson monotonic cubic Hermite spline: guarantees zero vertical overshoot (never clips at peak)
    /// and zero spurious ringing ripples across flat hours.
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

    // MARK: - @3x Monochrome Swiss Darkroom Export Card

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
                // Header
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

                    Text("气泡音")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.68))
                }
                .padding(.bottom, 18)

                exportHairline

                // Monumental Hours + Persona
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

                // Mini 24h Wave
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

                // Top 3 Artists & Top 3 Tracks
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
