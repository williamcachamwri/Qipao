import Foundation

/// A parsed `(title, artist)` track entry from an external playlist link or text tracklist.
public struct QishuiParsedSeedTrack: Identifiable, Equatable, Hashable, Sendable {
    public let id = UUID()
    public let title: String
    public let artist: String

    public init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.artist == rhs.artist
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(title)
        hasher.combine(artist)
    }
}

/// Multi-platform External Playlist Extractor supporting:
/// - **Spotify** (`open.spotify.com/playlist/...`, `/album/...`, `/track/...`, `spotify.link/...`, `spotify:playlist:...`) via SSR Embed `__NEXT_DATA__`
/// - **NetEase Cloud Music** (`music.163.com/#/playlist?id=...`, `y.music.163.com/m/playlist?id=...`, `163cn.tv/...`) via `/api/v6/playlist/detail` + `/api/v3/song/detail`
/// - **Apple Music** (`music.apple.com/{region}/playlist/.../pl....`, `/album/...`) via `serialized-server-data` JSON AST
/// - **QQ Music** (`y.qq.com/n/ryqq/playlist/{id}`, `i.y.qq.com/.../taoge.html?id={id}`, `c6.y.qq.com/...`) via `fcg_ucc_getcdinfo_byids_cp.fcg`
/// - **Qishui / Douyin Music** (`music.douyin.com/qishui/share/playlist?playlist_id=...`, `qishui.douyin.com/s/...`)
/// - **Plain Text Tracklists** (`Song - Artist`, `1. Song — Artist`, TSV/CSV)
public enum QishuiExternalPlaylistParser {
    private static let browserUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"

    public static func extract(from rawInput: String) async -> (suggestedTitle: String?, seeds: [QishuiParsedSeedTrack]) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, []) }

        // 0. Direct `spotify:playlist:ID` / `spotify:album:ID` URI support
        if let uriMatch = extractSpotifyKindAndID(from: trimmed) {
            let sp = await fetchSpotifyEmbed(kind: uriMatch.kind, id: uriMatch.id)
            if !sp.seeds.isEmpty { return sp }
        }

        // 1. HTTP(S) URL detection (handles share copy with surrounding Chinese/Vietnamese/English text)
        if let urlRange = trimmed.range(of: #"https?://[^\s"<>，。！）)】\]]+"#, options: .regularExpression) {
            let rawURLString = String(trimmed[urlRange])

            // Check raw URL string BEFORE redirect too (preserves `#/playlist?id=...` fragments!)
            if rawURLString.lowercased().contains("163.com"),
               let neteaseID = extractNeteaseID(from: rawURLString) {
                let ne = await fetchNeteasePlaylist(id: neteaseID)
                if !ne.seeds.isEmpty { return ne }
            }
            if let sp = extractSpotifyKindAndID(from: rawURLString) {
                let res = await fetchSpotifyEmbed(kind: sp.kind, id: sp.id)
                if !res.seeds.isEmpty { return res }
            }
            if rawURLString.lowercased().contains("qq.com"),
               let qqID = extractQQMusicDissID(from: rawURLString) {
                let qq = await fetchQQMusicPlaylist(dissID: qqID)
                if !qq.seeds.isEmpty { return qq }
            }

            // Follow short-link redirects (`spotify.link`, `spoti.fi`, `163cn.tv`, `c6.y.qq.com`, `qishui.douyin.com`)
            if let initialURL = URL(string: rawURLString) {
                let (finalURL, fetchedHTML) = await fetchURLFollowingRedirects(initialURL)
                let combinedURLText = "\(rawURLString) \(finalURL.absoluteString)"
                let host = finalURL.host?.lowercased() ?? ""

                // A. Spotify after short-link redirect
                if let sp = extractSpotifyKindAndID(from: combinedURLText) {
                    let res = await fetchSpotifyEmbed(kind: sp.kind, id: sp.id)
                    if !res.seeds.isEmpty { return res }
                }

                // B. NetEase Cloud Music after `163cn.tv` redirect
                if host.contains("163.com") || combinedURLText.lowercased().contains("163.com") {
                    if let neteaseID = extractNeteaseID(from: combinedURLText) {
                        let ne = await fetchNeteasePlaylist(id: neteaseID)
                        if !ne.seeds.isEmpty { return ne }
                    }
                }

                // C. QQ Music after `c6.y.qq.com` redirect
                if host.contains("qq.com") || combinedURLText.lowercased().contains("qq.com") {
                    if let qqID = extractQQMusicDissID(from: combinedURLText)
                        ?? extractQQMusicDissID(from: fetchedHTML) {
                        let qq = await fetchQQMusicPlaylist(dissID: qqID)
                        if !qq.seeds.isEmpty { return qq }
                    }
                }

                // D. Apple Music (`music.apple.com`)
                if host.contains("music.apple.com") {
                    let apple = parseAppleMusicHTML(fetchedHTML)
                    if !apple.seeds.isEmpty { return apple }
                }

                // E. Qishui / Douyin Music (`qishui` / `douyin.com`)
                if host.contains("douyin.com") || host.contains("qishui.com") {
                    if let plID = extractQueryOrPathID(from: finalURL, key: "playlist_id", marker: "playlist"),
                       let detail = try? await QishuiPlaylistService().getPlaylistDetail(playlistID: plID, count: 150),
                       !detail.tracks.isEmpty {
                        let seeds = detail.tracks.map {
                            QishuiParsedSeedTrack(title: $0.name, artist: $0.artistDisplayName)
                        }
                        return (detail.playlist?.title, seeds)
                    }
                }

                // F. Generic HTML fallback (`serialized-server-data`, `__NEXT_DATA__`, JSON-LD)
                let generic = parseGenericPlaylistHTML(fetchedHTML)
                if !generic.seeds.isEmpty { return generic }
            }
        }

        // 2. Plain-text line-by-line tracklist parser
        let plainSeeds = parsePlainTextTracklist(trimmed)
        return (nil, plainSeeds)
    }

    // MARK: - 1. Spotify (`open.spotify.com/embed/{playlist|album|track}/{id}`)

    public static func extractSpotifyKindAndID(from text: String) -> (kind: String, id: String)? {
        // Matches `open.spotify.com/playlist/37i9...`, `open.spotify.com/intl-vi/playlist/37i9...`, `open.spotify.com/embed/playlist/37i9...`
        let urlPattern = #"open\.spotify\.com/(?:intl-[a-zA-Z-]+/)?(?:embed/)?(playlist|album|track)/([A-Za-z0-9]{15,32})"#
        if let regex = try? NSRegularExpression(pattern: urlPattern),
           let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let kindRange = Range(m.range(at: 1), in: text),
           let idRange = Range(m.range(at: 2), in: text) {
            return (String(text[kindRange]).lowercased(), String(text[idRange]))
        }
        // Matches `spotify:playlist:37i9...`
        let uriPattern = #"spotify:(playlist|album|track):([A-Za-z0-9]{15,32})"#
        if let regex = try? NSRegularExpression(pattern: uriPattern),
           let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let kindRange = Range(m.range(at: 1), in: text),
           let idRange = Range(m.range(at: 2), in: text) {
            return (String(text[kindRange]).lowercased(), String(text[idRange]))
        }
        return nil
    }

    public static func fetchSpotifyEmbed(kind: String, id: String) async -> (suggestedTitle: String?, seeds: [QishuiParsedSeedTrack]) {
        guard let embedURL = URL(string: "https://open.spotify.com/embed/\(kind)/\(id)") else {
            return (nil, [])
        }
        var req = URLRequest(url: embedURL)
        req.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.timeoutInterval = 12

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let html = String(data: data, encoding: .utf8) else {
            return (nil, [])
        }
        return parseSpotifyEmbedHTML(html)
    }

    public static func parseSpotifyEmbedHTML(_ html: String) -> (suggestedTitle: String?, seeds: [QishuiParsedSeedTrack]) {
        guard let scriptJSON = extractScriptTagJSON(in: html, id: "__NEXT_DATA__"),
              let root = try? JSONSerialization.jsonObject(with: Data(scriptJSON.utf8)) as? [String: Any] else {
            return (nil, [])
        }

        let entity = (((root["props"] as? [String: Any])?["pageProps"] as? [String: Any])?["state"] as? [String: Any])
            .flatMap { ($0["data"] as? [String: Any])?["entity"] as? [String: Any] }

        guard let entity else { return (nil, []) }

        let playlistName = ((entity["name"] as? String) ?? (entity["title"] as? String))?
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var seeds: [QishuiParsedSeedTrack] = []
        var seen = Set<String>()

        if let trackList = entity["trackList"] as? [[String: Any]] {
            for item in trackList {
                let rawTitle = ((item["title"] as? String) ?? "")
                    .replacingOccurrences(of: "\u{00A0}", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let rawArtist = ((item["subtitle"] as? String) ?? "")
                    .replacingOccurrences(of: "\u{00A0}", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rawTitle.isEmpty else { continue }
                let key = "\(rawTitle.lowercased())|\(rawArtist.lowercased())"
                if seen.insert(key).inserted {
                    seeds.append(QishuiParsedSeedTrack(title: rawTitle, artist: rawArtist))
                }
            }
        }

        // Single track embed fallback (`spotify.com/track/...`)
        if seeds.isEmpty, let singleTitle = playlistName, !singleTitle.isEmpty {
            let artistsList = (entity["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ")
            let subtitle = (entity["subtitle"] as? String) ?? artistsList ?? ""
            let cleanArtist = subtitle.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            seeds.append(QishuiParsedSeedTrack(title: singleTitle, artist: cleanArtist))
            return (nil, seeds)
        }

        return (playlistName, seeds)
    }

    // MARK: - 2. NetEase Cloud Music (`music.163.com`)

    public static func extractNeteaseID(from text: String) -> String? {
        let patterns = [
            #"playlist\?(?:[^#\s]*&)?id=(\d{5,})"#,
            #"playlist/(\d{5,})"#,
            #"[?&]id=(\d{5,})"#
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat),
               let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let r = Range(m.range(at: 1), in: text) {
                return String(text[r])
            }
        }
        return nil
    }

    public static func fetchNeteasePlaylist(id: String) async -> (suggestedTitle: String?, seeds: [QishuiParsedSeedTrack]) {
        guard let apiURL = URL(string: "https://music.163.com/api/v6/playlist/detail") else {
            return (nil, [])
        }
        var req = URLRequest(url: apiURL)
        req.httpMethod = "POST"
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue("os=pc; appver=2.9.7", forHTTPHeaderField: "Cookie")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.httpBody = Data("id=\(id)&n=200&s=0".utf8)
        req.timeoutInterval = 12

        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pl = (json["playlist"] as? [String: Any]) ?? (json["result"] as? [String: Any]) else {
            return (nil, [])
        }

        let name = pl["name"] as? String
        let rawTracks = (pl["tracks"] as? [[String: Any]]) ?? []
        var byID: [Int64: QishuiParsedSeedTrack] = [:]
        var orderedSeeds: [QishuiParsedSeedTrack] = []

        for t in rawTracks {
            guard let songName = t["name"] as? String, !songName.isEmpty else { continue }
            let arList = (t["ar"] as? [[String: Any]]) ?? (t["artists"] as? [[String: Any]]) ?? []
            let artistName = arList.compactMap { $0["name"] as? String }.joined(separator: " / ")
            let seed = QishuiParsedSeedTrack(title: songName, artist: artistName)
            orderedSeeds.append(seed)
            if let tid = (t["id"] as? NSNumber)?.int64Value {
                byID[tid] = seed
            }
        }

        // If `trackIds` contains additional tracks not expanded in `tracks`, batch-fetch up to 180 via `/api/v3/song/detail`
        if let trackIDObjs = pl["trackIds"] as? [[String: Any]] {
            let allIDs = Array(trackIDObjs.compactMap { ($0["id"] as? NSNumber)?.int64Value }.prefix(180))
            let missingIDs = allIDs.filter { byID[$0] == nil }
            if !missingIDs.isEmpty,
               let detailURL = URL(string: "https://music.163.com/api/v3/song/detail") {
                let cArray = "[" + missingIDs.map { "{\"id\":\($0)}" }.joined(separator: ",") + "]"
                var allowed = CharacterSet.alphanumerics
                allowed.insert(charactersIn: "-._~")
                let encodedC = cArray.addingPercentEncoding(withAllowedCharacters: allowed) ?? cArray
                var dReq = URLRequest(url: detailURL)
                dReq.httpMethod = "POST"
                dReq.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
                dReq.setValue("os=pc; appver=2.9.7", forHTTPHeaderField: "Cookie")
                dReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                dReq.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
                dReq.httpBody = Data("c=\(encodedC)".utf8)
                dReq.timeoutInterval = 12
                if let (dData, _) = try? await URLSession.shared.data(for: dReq),
                   let dJSON = try? JSONSerialization.jsonObject(with: dData) as? [String: Any],
                   let songs = dJSON["songs"] as? [[String: Any]] {
                    for s in songs {
                        guard let tid = (s["id"] as? NSNumber)?.int64Value,
                              let songName = s["name"] as? String, !songName.isEmpty else { continue }
                        let arList = (s["ar"] as? [[String: Any]]) ?? (s["artists"] as? [[String: Any]]) ?? []
                        let artistName = arList.compactMap { $0["name"] as? String }.joined(separator: " / ")
                        byID[tid] = QishuiParsedSeedTrack(title: songName, artist: artistName)
                    }
                }
                let reconstructed = allIDs.compactMap { byID[$0] }
                if reconstructed.count > orderedSeeds.count {
                    orderedSeeds = reconstructed
                }
            }
        }

        return (name, orderedSeeds)
    }

    // MARK: - 3. Apple Music (`music.apple.com` `serialized-server-data`)

    public static func parseAppleMusicHTML(_ html: String) -> (suggestedTitle: String?, seeds: [QishuiParsedSeedTrack]) {
        guard !html.isEmpty else { return (nil, []) }
        let pageTitle = extractOGTitle(from: html)?
            .replacingOccurrences(of: #"\s*[-–—|]\s*Apple\s*Music.*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let scriptJSON = extractScriptTagJSON(in: html, id: "serialized-server-data"),
              let root = try? JSONSerialization.jsonObject(with: Data(scriptJSON.utf8)) else {
            return (pageTitle, [])
        }

        var seeds: [QishuiParsedSeedTrack] = []
        var seen = Set<String>()

        func walk(_ node: Any) {
            if seeds.count >= 180 { return }
            if let dict = node as? [String: Any] {
                if let artist = (dict["artistName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !artist.isEmpty,
                   let title = ((dict["title"] as? String) ?? (dict["name"] as? String))?
                       .trimmingCharacters(in: .whitespacesAndNewlines),
                   !title.isEmpty,
                   title != pageTitle {
                    let key = "\(title.lowercased())|\(artist.lowercased())"
                    if seen.insert(key).inserted {
                        seeds.append(QishuiParsedSeedTrack(title: title, artist: artist))
                    }
                }
                for val in dict.values {
                    walk(val)
                }
            } else if let arr = node as? [Any] {
                for elem in arr {
                    walk(elem)
                }
            }
        }
        walk(root)
        return (pageTitle, seeds)
    }

    // MARK: - 4. QQ Music (`y.qq.com`)

    public static func extractQQMusicDissID(from text: String) -> String? {
        let patterns = [
            #"playlist/(\d{6,})"#,
            #"[?&](?:disstid|id)=(\d{6,})"#,
            #""disstid"\s*:\s*"?(\d{6,})""#
        ]
        for pat in patterns {
            if let regex = try? NSRegularExpression(pattern: pat),
               let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let r = Range(m.range(at: 1), in: text) {
                return String(text[r])
            }
        }
        return nil
    }

    public static func fetchQQMusicPlaylist(dissID: String) async -> (suggestedTitle: String?, seeds: [QishuiParsedSeedTrack]) {
        let urlStr = "https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg?type=1&json=1&utf8=1&onlysong=0&new_format=1&disstid=\(dissID)&format=json"
        guard let apiURL = URL(string: urlStr) else { return (nil, []) }
        var req = URLRequest(url: apiURL)
        req.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        req.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12

        guard let (data, _) = try? await URLSession.shared.data(for: req) else {
            return (nil, [])
        }
        var rawStr = String(data: data, encoding: .utf8) ?? ""
        if rawStr.hasPrefix("jsonCallback("), rawStr.hasSuffix(")") {
            rawStr = String(rawStr.dropFirst("jsonCallback(".count).dropLast())
        }
        guard let cleanData = rawStr.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: cleanData) as? [String: Any],
              let cdlist = json["cdlist"] as? [[String: Any]],
              let firstCD = cdlist.first else {
            return (nil, [])
        }

        let name = (firstCD["dissname"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let songlist = (firstCD["songlist"] as? [[String: Any]]) ?? []
        var seeds: [QishuiParsedSeedTrack] = []
        var seen = Set<String>()

        for s in songlist {
            let songTitle = ((s["title"] as? String) ?? (s["name"] as? String) ?? (s["songname"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !songTitle.isEmpty else { continue }
            let singers = (s["singer"] as? [[String: Any]]) ?? []
            let artist = singers.compactMap { $0["name"] as? String }.joined(separator: " / ")
            let key = "\(songTitle.lowercased())|\(artist.lowercased())"
            if seen.insert(key).inserted {
                seeds.append(QishuiParsedSeedTrack(title: songTitle, artist: artist))
            }
        }
        return (name, seeds)
    }

    // MARK: - 5. Plain Text & Generic HTML Helpers

    public static func parsePlainTextTracklist(_ text: String) -> [QishuiParsedSeedTrack] {
        var seeds: [QishuiParsedSeedTrack] = []
        var seen = Set<String>()

        for rawLine in text.components(separatedBy: .newlines) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty,
                  !line.lowercased().hasPrefix("http://"),
                  !line.lowercased().hasPrefix("https://") else { continue }
            // Strip leading track numbers (`1. `, `01 - `, `#3 `)
            line = line.replacingOccurrences(of: #"^\s*#?\d+[\.\)、\-\s]+"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Strip trailing clock durations (`03:45`)
            line = line.replacingOccurrences(of: #"\s+\d{1,2}:\d{2}\s*$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            var song = line
            var artist = ""
            let separators = [" - ", " – ", " — ", "\t", " / "]
            for sep in separators {
                if let range = line.range(of: sep) {
                    let left = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let right = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if !left.isEmpty, !right.isEmpty {
                        song = left
                        artist = right
                        break
                    }
                }
            }
            song = song.replacingOccurrences(of: "^[《「\"']|[》」\"']$", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let key = "\(song.lowercased())|\(artist.lowercased())"
            if !song.isEmpty, seen.insert(key).inserted {
                seeds.append(QishuiParsedSeedTrack(title: song, artist: artist))
            }
        }
        return seeds
    }

    private static func fetchURLFollowingRedirects(_ url: URL) async -> (finalURL: URL, html: String) {
        var req = URLRequest(url: url)
        req.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else {
            return (url, "")
        }
        let finalURL = resp.url ?? url
        let html = String(data: data, encoding: .utf8) ?? ""
        return (finalURL, html)
    }

    private static func extractScriptTagJSON(in html: String, id: String) -> String? {
        let escapedID = NSRegularExpression.escapedPattern(for: id)
        let pattern = #"<script[^>]+id=["']\#(escapedID)["'][^>]*>([\s\S]*?)</script>"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let contentRange = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return String(html[contentRange]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractOGTitle(from html: String) -> String? {
        let pattern = #"<meta[^>]+property=["']og:title["'][^>]+content=["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else {
            return nil
        }
        return decodeHTMLEntities(String(html[range]))
    }

    private static func parseGenericPlaylistHTML(_ html: String) -> (suggestedTitle: String?, seeds: [QishuiParsedSeedTrack]) {
        guard !html.isEmpty else { return (nil, []) }
        let sp = parseSpotifyEmbedHTML(html)
        if !sp.seeds.isEmpty { return sp }
        let ap = parseAppleMusicHTML(html)
        if !ap.seeds.isEmpty { return ap }
        return (extractOGTitle(from: html), [])
    }

    private static func extractQueryOrPathID(from url: URL, key: String, marker: String) -> String? {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if let hit = comps?.queryItems?.first(where: { $0.name == key })?.value, !hit.isEmpty {
            return hit
        }
        let parts = url.pathComponents.filter { $0 != "/" }
        if let idx = parts.firstIndex(of: marker), idx + 1 < parts.count {
            return parts[idx + 1]
        }
        return nil
    }

    private static func decodeHTMLEntities(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
