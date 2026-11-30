import Foundation

/// 外部歌词查询请求所需的歌名、歌手与整秒时长参数模型
public struct LyricQuery: Equatable, Sendable {
    public let artist: String
    public let title: String
    /// 供外部歌词接口精确匹配的整秒歌曲时长
    public let duration: Int

    public init(artist: String, title: String, duration: Int) {
        self.artist = artist
        self.title = title
        self.duration = max(0, duration)
    }
}

/// 面向欧美与多语种曲目的公开时间轴歌词源客户端
public enum LRClib {
    public static let base = URL(string: "https://lrclib.net")!

    /// 构造带歌名、歌手与时长的精确匹配查询地址
    public static func getURL(_ query: LyricQuery) -> URL? {
        var parts = URLComponents(url: base.appending(path: "/api/get"),
                                  resolvingAgainstBaseURL: false)
        parts?.queryItems = [
            .init(name: "track_name", value: query.title),
            .init(name: "artist_name", value: query.artist),
            .init(name: "duration", value: String(query.duration))
        ]
        return parts?.url
    }

    /// 构造宽松关键词搜索地址以兼容标签拼写差异
    public static func searchURL(_ query: LyricQuery) -> URL? {
        var parts = URLComponents(url: base.appending(path: "/api/search"),
                                  resolvingAgainstBaseURL: false)
        let words = [query.artist, query.title].filter { !$0.isEmpty }.joined(separator: " ")
        guard !words.isEmpty else { return nil }
        parts?.queryItems = [
            .init(name: "q", value: words),
            .init(name: "duration", value: String(query.duration))
        ]
        return parts?.url
    }

    /// 仅提取同步歌词与纯文本歌词双字段的精简响应条目模型
    public struct Entry: Decodable, Equatable {
        public let syncedLyrics: String?
        public let plainLyrics: String?

        public init(syncedLyrics: String?, plainLyrics: String?) {
            self.syncedLyrics = syncedLyrics
            self.plainLyrics = plainLyrics
        }
    }

    /// 依次以原始标题与去噪标题请求精确接口及搜索接口以获取外部歌词
    public static func fetch(_ query: LyricQuery,
                             session: URLSession = .shared) async -> LyricText? {
        var reached = false
        for title in titles(for: query) {
            let probe = LyricQuery(artist: query.artist, title: title,
                                   duration: query.duration)
            // 歌手字段非空时才请求精确匹配端点以避免服务端返回参数错误
            let hasArtist = !probe.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if hasArtist, let exact = getURL(probe), let hits = await send(exact, session: session) {
                reached = true
                let found = text(of: hits)
                if found != .none { return found }
            }
            if let loose = searchURL(probe), let hits = await send(loose, session: session) {
                reached = true
                let found = text(of: hits)
                if found != .none { return found }
            }
        }
        return reached ? LyricText.none : nil
    }

    /// 生成原始歌名与剥离上传码率及扩展名噪音后的候选查询标题序列
    public static func titles(for query: LyricQuery) -> [String] {
        let raw = query.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return [] }
        let cleaned = removingUploadNoise(from: raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != raw else { return [raw] }
        return [raw, cleaned]
    }

    /// 剥离歌名末尾括号内的码率编码标注与音频文件扩展名后缀
    private static func removingUploadNoise(from title: String) -> String {
        var text = title
        text = text.replacingOccurrences(
            of: #"[\[(]\s*(?:\d+\s*k?bps|mp3|m4a|flac|aac|opus|hq|hd|4k|lossless|320|256|128)\s*[\])]"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        )
        text = text.replacingOccurrences(
            of: #"\.(?:mp3|m4a|flac|aac|opus)$"#,
            with: "", options: [.regularExpression, .caseInsensitive]
        )
        text = text.replacingOccurrences(
            of: #"\s{2,}"#, with: " ", options: [.regularExpression]
        )
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–—,_.•"))
    }

    /// 兼容单对象与数组两种响应结构解码歌词候选条目列表
    public static func entries(_ data: Data) -> [Entry] {
        if let many = try? JSONDecoder().decode([Entry].self, from: data) { return many }
        if let one = try? JSONDecoder().decode(Entry.self, from: data) { return [one] }
        return []
    }

    /// 发送歌词查询请求，区分网络不可达与四零四明确无歌词响应
    private static func send(_ url: URL, session: URLSession) async -> [Entry]? {
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("Qipao/1.0 (personal music player)",
                         forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 404 { return [] }
        guard (200..<300).contains(http.statusCode) else { return nil }
        return entries(data)
    }

    /// 按带时间轴同步歌词优先、纯文本歌词次之的顺序挑选最佳歌词文本
    public static func text(of entries: [Entry]) -> LyricText {
        for entry in entries {
            if let synced = filled(entry.syncedLyrics), stamped(synced) { return .synced(synced) }
        }
        for entry in entries {
            if let plain = filled(entry.plainLyrics) { return .plain(plain) }
        }
        return .none
    }

    /// 校验同步歌词字段是否真正包含分秒方括号时间戳
    private static func stamped(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { $0.firstMatch(of: /^\s*\[\d{1,2}:\d\d/) != nil }
    }

    /// 过滤空字符串与纯空白文本以避免渲染空白滚动区域
    private static func filled(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }
}
