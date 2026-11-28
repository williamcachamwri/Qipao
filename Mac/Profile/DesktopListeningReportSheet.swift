import AppKit
import QishuiCore
import Support
import SwiftUI
import TelegramDesignSystem
import UniformTypeIdentifiers

// MARK: - Listening Report & Sonic Aura Analytics Engine

struct QishuiListeningReportSummary {
    struct TopArtistEntry: Identifiable {
        var id: String { artist.id.isEmpty ? artist.name : artist.id }
        let artist: QishuiArtist
        let trackCount: Int
        let score: Int
    }

    let totalHours: Int
    let totalMinutes: Int
    let weeklyMinutes: Int
    let heartedCount: Int
    let exploredCount: Int
    let peakHour: Int
    let hourlyDistribution: [Double] // 24 normalized bars (0..1)
    let personaTitleKey: String
    let personaSubtitleKey: String
    let topArtists: [TopArtistEntry]
    let topTracks: [QishuiTrack]
    let genreTags: [String]

    @MainActor
    static func build(
        session: QishuiSession,
        catalog: QishuiCatalogController,
        library: Library
    ) -> QishuiListeningReportSummary {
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

        // Compute 24-hour listening rhythm from local timestamps (`recentlyPlayed` + `favorites`)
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
            // Smooth evening curve when fresh install has only cloud history without per-play local timestamps
            let defaultCurve: [Double] = [
                0.35, 0.22, 0.10, 0.05, 0.04, 0.06, 0.14, 0.28,
                0.42, 0.48, 0.52, 0.46, 0.40, 0.45, 0.54, 0.58,
                0.62, 0.68, 0.74, 0.82, 0.92, 1.00, 0.88, 0.60
            ]
            hourCounts = defaultCurve
        }
        let maxBucket = max(hourCounts.max() ?? 1.0, 0.001)
        let normalizedHours = hourCounts.map { max(0.08, $0 / maxBucket) }
        let peakHour = hourCounts.enumerated().max(by: { $0.element < $1.element })?.offset ?? 21

        // Compute Persona from Peak Hour & Library Depth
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

        // Aggregate Top 5 Artists across Music Wall (3x weight), Cloud Recent (2x), and Liked Songs (1.5x)
        var artistBucket: [String: (artist: QishuiArtist, score: Int, trackIDs: Set<String>)] = [:]
        func ingest(_ tracks: [QishuiTrack], weight: Int) {
            for (idx, trk) in tracks.enumerated() {
                let rankBonus = max(1, (tracks.count - idx) / 6)
                for art in (trk.artists ?? []) where !art.name.isEmpty {
                    let key = art.id.isEmpty ? art.name : art.id
                    var cur = artistBucket[key] ?? (art, 0, [])
                    if cur.artist.avatarURL == nil, art.avatarURL != nil {
                        cur.artist = art
                    }
                    cur.score += weight + rankBonus
                    cur.trackIDs.insert(trk.id)
                    artistBucket[key] = cur
                }
            }
        }
        ingest(catalog.musicWallTracks, weight: 8)
        ingest(catalog.cloudRecentTracks, weight: 4)
        ingest(catalog.likedTracks, weight: 3)

        let topArtists = artistBucket.values
            .sorted { $0.score > $1.score }
            .prefix(5)
            .map { TopArtistEntry(artist: $0.artist, trackCount: $0.trackIDs.count, score: $0.score) }

        // Top 5 Signature Songs
        var seenTracks = Set<String>()
        var topTracks: [QishuiTrack] = []
        for candidate in (catalog.musicWallTracks + catalog.likedTracks + catalog.cloudRecentTracks) {
            if !candidate.isVideoMedia, seenTracks.insert(candidate.id).inserted {
                topTracks.append(candidate)
                if topTracks.count >= 5 { break }
            }
        }

        let rawTags = catalog.musicWallTags.filter { !$0.isEmpty }
        let tags = rawTags.isEmpty
            ? ["Pop", "Indie", "R&B", "Mandopop", "Lossless Audio"]
            : Array(rawTags.prefix(8))

        return QishuiListeningReportSummary(
            totalHours: hours,
            totalMinutes: mins,
            weeklyMinutes: weekMins,
            heartedCount: hearted,
            exploredCount: explored,
            peakHour: peakHour,
            hourlyDistribution: normalizedHours,
            personaTitleKey: personaKey,
            personaSubtitleKey: subtitleKey,
            topArtists: topArtists,
            topTracks: topTracks,
            genreTags: tags
        )
    }
}

// MARK: - Interactive Listening Report & Sonic Aura Sheet (`听歌报告`)

struct DesktopListeningReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var session: QishuiSession
    @EnvironmentObject private var catalog: QishuiCatalogController
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var artwork: CoverArtwork

    @State private var avatarImage: NSImage?

    var body: some View {
        let lang = AppLocalization.shared.language
        let summary = QishuiListeningReportSummary.build(
            session: session,
            catalog: catalog,
            library: library
        )

        VStack(spacing: 0) {
            // Top Sheet Bar
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("我的音乐基因与听歌报告"))
                        .font(.system(size: 18, weight: .bold))
                    Text("\(session.profile?.displayName ?? tr("汽水音乐用户")) · \(tr("气泡音"))")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    copyReportCard(summary: summary, language: lang)
                } label: {
                    Label(tr("复制报告卡片"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    saveReportCard(summary: summary, language: lang)
                } label: {
                    Label(tr("保存报告 PNG…"), systemImage: "arrow.down.to.line")
                }
                .buttonStyle(.borderedProminent)
                .tint(MusicTint.accent)
                .controlSize(.small)

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.primary.opacity(0.06), in: .circle)
                }
                .buttonStyle(.plain)
                .padding(.leading, 6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 14)

            Divider().opacity(0.55)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 1. Sonic Persona Banner + 4 Telemetry Metrics
                    personaAndStatsGrid(summary: summary, language: lang)

                    // 2. 24-Hour Listening Rhythm Bar Chart
                    hourlyRhythmCard(summary: summary)

                    // 3. Two-Column Top 5 Artists & Top 5 Signature Songs
                    HStack(alignment: .top, spacing: 16) {
                        topArtistsCard(summary: summary)
                        topTracksCard(summary: summary)
                    }
                }
                .padding(24)
            }
        }
        .frame(width: 840, height: 640)
        .task {
            if let avatarURL = session.profile?.bestAvatarURL {
                avatarImage = await artwork.load(url: avatarURL, side: 160)
            }
        }
    }

    private func personaAndStatsGrid(summary: QishuiListeningReportSummary, language: AppLanguage) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 16) {
                DesktopAccountMark(size: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("音乐人格"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(MusicTint.accent)

                    Text(tr(summary.personaTitleKey))
                        .font(.system(size: 22, weight: .bold))

                    Text(tr(summary.personaSubtitleKey))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Genre & Mood Pills
                FlowTagRow(tags: summary.genreTags.map { tag in
                    language == .zhHant ? QishuiL10n.toTraditionalChinese(tag) : tr(tag)
                })
                .frame(maxWidth: 300, alignment: .trailing)
            }
            .padding(18)
            .background(
                LinearGradient(
                    colors: [MusicTint.accent.opacity(0.14), Color.primary.opacity(0.035)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: .rect(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(MusicTint.accent.opacity(0.22), lineWidth: 0.6)
            }

            // 4 Metric Tiles
            HStack(spacing: 12) {
                metricTile(
                    label: tr("累计聆听"),
                    value: "\(summary.totalHours)h \(summary.totalMinutes)m",
                    symbol: "headphones"
                )
                metricTile(
                    label: tr("黄金听歌时段"),
                    value: String(format: "%02d:00 – %02d:00", summary.peakHour, (summary.peakHour + 2) % 24),
                    symbol: "moon.stars.fill"
                )
                metricTile(
                    label: tr("我红心收藏"),
                    value: tr("\(summary.heartedCount) 首"),
                    symbol: "heart.fill"
                )
                metricTile(
                    label: tr("听过作品"),
                    value: tr("\(summary.exploredCount) 首"),
                    symbol: "waveform"
                )
            }
        }
    }

    private func metricTile(label: String, value: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(MusicTint.accent)
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text(value)
                .font(.system(size: 18, weight: .bold).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        }
    }

    private func hourlyRhythmCard(summary: QishuiListeningReportSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tr("24 小时听歌节律"))
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(String(format: "%02d:00", summary.peakHour))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(MusicTint.accent)
            }

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(0..<24, id: \.self) { hour in
                    let frac = summary.hourlyDistribution[hour]
                    let isPeak = hour == summary.peakHour
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(isPeak ? MusicTint.accent : Color.primary.opacity(0.18 + frac * 0.35))
                            .frame(height: max(6, 68 * frac))

                        Text(hour % 4 == 0 ? String(format: "%02d", hour) : "")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .frame(height: 11)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 88, alignment: .bottom)
        }
        .padding(16)
        .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        }
    }

    private func topArtistsCard(summary: QishuiListeningReportSummary) -> some View {
        let maxScore = max(summary.topArtists.first?.score ?? 1, 1)

        return VStack(alignment: .leading, spacing: 12) {
            Text(tr("挚爱歌手 Top 5"))
                .font(.system(size: 14, weight: .semibold))

            ForEach(Array(summary.topArtists.enumerated()), id: \.element.id) { idx, entry in
                HStack(spacing: 10) {
                    Text("\(idx + 1)")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(idx == 0 ? MusicTint.accent : .secondary)
                        .frame(width: 16, alignment: .leading)

                    DesktopArtworkView(url: entry.artist.avatarURL, side: 34, cornerRadius: 17)
                        .frame(width: 34, height: 34)
                        .clipShape(.circle)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(entry.artist.name)
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                            Spacer()
                            Text(tr("\(entry.trackCount) 首"))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        GeometryReader { geo in
                            Capsule()
                                .fill(idx == 0 ? MusicTint.accent : Color.primary.opacity(0.24))
                                .frame(width: max(8, geo.size.width * CGFloat(entry.score) / CGFloat(maxScore)), height: 3.5)
                        }
                        .frame(height: 3.5)
                    }
                }
                .padding(.vertical, 3)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        }
    }

    private func topTracksCard(summary: QishuiListeningReportSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("常听单曲 Top 5"))
                .font(.system(size: 14, weight: .semibold))

            ForEach(Array(summary.topTracks.enumerated()), id: \.element.id) { idx, track in
                Button {
                    library.upsertQishuiTracks(summary.topTracks)
                    player.play(track, in: summary.topTracks)
                } label: {
                    HStack(spacing: 10) {
                        Text("\(idx + 1)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(idx == 0 ? MusicTint.accent : .secondary)
                            .frame(width: 16, alignment: .leading)

                        DesktopArtworkView(track: track, side: 34, cornerRadius: 6)
                            .frame(width: 34, height: 34)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.name)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text(track.artistDisplayName)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        Spacer()

                        Image(systemName: "play.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        }
    }

    // MARK: - @3x Shareable Sonic Aura Summary Card

    private func renderShareCard(summary: QishuiListeningReportSummary, language: AppLanguage) -> (NSImage, Data)? {
        let card = SonicAuraExportCard(
            nickname: session.profile?.displayName ?? QishuiL10n.s("汽水音乐用户", language: language),
            brandName: QishuiL10n.s("气泡音", language: language),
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

    private func copyReportCard(summary: QishuiListeningReportSummary, language: AppLanguage) {
        guard let (img, png) = renderShareCard(summary: summary, language: language) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(png, forType: .png)
        pb.writeObjects([img])
        catalog.showToast("已复制 @3x 高清听歌报告卡片到剪贴板")
    }

    private func saveReportCard(summary: QishuiListeningReportSummary, language: AppLanguage) {
        guard let (_, png) = renderShareCard(summary: summary, language: language) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(QishuiL10n.s("气泡音", language: language)) - \(QishuiL10n.s("听歌报告", language: language)).png"
        if panel.runModal() == .OK, let url = panel.url {
            try? png.write(to: url, options: .atomic)
            catalog.showToast("已保存高清听歌报告图片")
        }
    }
}

private struct FlowTagRow: View {
    let tags: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tags.prefix(4), id: \.self) { tag in
                Text(tag)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.07), in: .capsule)
            }
        }
    }
}

private struct SonicAuraExportCard: View {
    let nickname: String
    let brandName: String
    let avatarImage: NSImage?
    let summary: QishuiListeningReportSummary
    let language: AppLanguage

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.14, green: 0.09, blue: 0.16),
                    Color(red: 0.07, green: 0.08, blue: 0.11),
                    Color(red: 0.18, green: 0.10, blue: 0.14)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    if let avatarImage {
                        Image(nsImage: avatarImage)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(.circle)
                    } else {
                        Circle()
                            .fill(.white.opacity(0.14))
                            .frame(width: 44, height: 44)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(nickname)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                        Text(QishuiL10n.s("听歌报告", language: language))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.62))
                    }

                    Spacer()

                    Text(brandName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.72))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(QishuiL10n.s(summary.personaTitleKey, language: language))
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.white)
                    Text(QishuiL10n.s(summary.personaSubtitleKey, language: language))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.68))
                }
                .padding(.vertical, 4)

                HStack(spacing: 14) {
                    exportStat(
                        label: QishuiL10n.s("累计聆听", language: language),
                        value: "\(summary.totalHours)h \(summary.totalMinutes)m"
                    )
                    exportStat(
                        label: QishuiL10n.s("我红心收藏", language: language),
                        value: QishuiL10n.s("\(summary.heartedCount) 首", language: language)
                    )
                }

                Divider().overlay(.white.opacity(0.12))

                VStack(alignment: .leading, spacing: 8) {
                    Text(QishuiL10n.s("挚爱歌手 Top 5", language: language))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.56))

                    ForEach(Array(summary.topArtists.prefix(3).enumerated()), id: \.offset) { idx, item in
                        HStack {
                            Text("0\(idx + 1)  \(item.artist.name)")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.94))
                            Spacer()
                            Text(QishuiL10n.s("\(item.trackCount) 首", language: language))
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(QishuiL10n.s("常听单曲 Top 5", language: language))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.56))

                    ForEach(Array(summary.topTracks.prefix(3).enumerated()), id: \.offset) { idx, track in
                        Text("0\(idx + 1)  \(track.name) — \(track.artistDisplayName)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.90))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(26)
        }
        .frame(width: 360, height: 520)
    }

    private func exportStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.56))
            Text(value)
                .font(.system(size: 18, weight: .bold).monospacedDigit())
                .foregroundStyle(.white)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white.opacity(0.08), in: .rect(cornerRadius: 10, style: .continuous))
    }
}
