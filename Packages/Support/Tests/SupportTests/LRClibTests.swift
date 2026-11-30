import Foundation
import Testing
@testable import Support

/// 验证外部歌词接口请求地址编码、冗余字段容错与同步歌词择优规则
@Suite("LRClib")
struct LRClibTests {
    private let query = LyricQuery(artist: "Sơn Tùng M-TP",
                                   title: "Chúng Ta Của Hiện Tại", duration: 253)

    @Test("a Vietnamese title survives the trip through a URL")
    func encoding() throws {
        let url = try #require(LRClib.getURL(query))
        #expect(url.path == "/api/get")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.contains { $0.name == "track_name" && $0.value == "Chúng Ta Của Hiện Tại" })
        #expect(items.contains { $0.name == "artist_name" && $0.value == "Sơn Tùng M-TP" })
        #expect(items.contains { $0.name == "duration" && $0.value == "253" })
        // 校验最终发往网络的完整编码地址字符串
        let absolute = url.absoluteString
        #expect(!absolute.contains(" "), "percent-encoded: \(absolute)")
        #expect(absolute.contains("%"), "the diacritics are encoded, not sent raw")
        #expect(!absolute.contains("Sơn"), "no raw Vietnamese: \(absolute)")
    }

    @Test("the file's size is not sent")
    func leastData() {
        let absolute = LRClib.getURL(query)?.absoluteString ?? ""
        #expect(!absolute.contains("file_size"), "\(absolute)")
        #expect(!absolute.contains("album"), "\(absolute)")
    }

    @Test("an empty query is no query")
    func empty() {
        #expect(LRClib.searchURL(LyricQuery(artist: "", title: "", duration: 0)) == nil)
        // 验证空参数查询仍能生成合法地址结构
        #expect(LRClib.getURL(LyricQuery(artist: "", title: "", duration: 0)) != nil)
    }

    @Test("the upload's bitrate is not part of the song's name")
    func titlesDropUploadNoise() {
        let query = LyricQuery(artist: "",
                               title: "LAVIAI (REMIX) ft. HIEUTHUHAI & 2PILLZ (320kbps)",
                               duration: 205)
        #expect(LRClib.titles(for: query) == [
            query.title,
            "LAVIAI (REMIX) ft. HIEUTHUHAI & 2PILLZ",
        ])
    }

    @Test("a remix tag is the song, a bitrate is the file")
    func cleaningKeepsWhatMatters() {
        let query = LyricQuery(artist: "Wxrdie",
                               title: "LAVIAI [320 Kbps] [Official Audio].mp3", duration: 205)
        #expect(LRClib.titles(for: query).last == "LAVIAI [Official Audio]")
    }

    @Test("both answer shapes decode, because the two endpoints do not agree")
    func shapes() throws {
        let one = Data(#"{"id":1,"name":"x","syncedLyrics":"[00:01.00]a","plainLyrics":""}"#
            .utf8)
        #expect(LRClib.entries(one).count == 1)

        let many = Data(#"[{"syncedLyrics":"","plainLyrics":"words"},{"syncedLyrics":"","plainLyrics":"more"}]"#
            .utf8)
        #expect(LRClib.entries(many).count == 2)

        #expect(LRClib.entries(Data("not json".utf8)).isEmpty)
        // 验证上游接口新增未知字段不会破坏现有歌词解码
        let extra = Data(#"{"syncedLyrics":"[00:02.00]b","plainLyrics":"","id":7,"instrumentational":false}"#
            .utf8)
        #expect(LRClib.entries(extra).first?.syncedLyrics == "[00:02.00]b")
    }

    @Test("synced beats plain, and an empty field is not a lyric")
    func preference() {
        let both = [LRClib.Entry(syncedLyrics: "[00:01.00]one", plainLyrics: "unone")]
        // 验证同步歌词原样保留时间轴标签交由渲染层解析
        #expect(LRClib.text(of: both) == .synced("[00:01.00]one"))

        // 验证同步歌词为空串时自动跳过并采用非空纯文本歌词
        let onlyPlain = [LRClib.Entry(syncedLyrics: "", plainLyrics: "just words")]
        #expect(LRClib.text(of: onlyPlain) == .plain("just words"))

        let nothing = [LRClib.Entry(syncedLyrics: "", plainLyrics: "   ")]
        #expect(LRClib.text(of: nothing) == .none)

        // 验证首条候选无时间轴时继续向后选取第二条候选的同步歌词
        let two = [LRClib.Entry(syncedLyrics: "", plainLyrics: "a"),
                   LRClib.Entry(syncedLyrics: "[00:05.00]b", plainLyrics: "c")]
        #expect(LRClib.text(of: two) == .synced("[00:05.00]b"))
    }
}
