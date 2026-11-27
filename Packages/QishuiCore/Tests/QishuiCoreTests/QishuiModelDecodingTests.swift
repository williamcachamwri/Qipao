import Foundation
import Testing
@testable import QishuiCore

@Suite("Qishui GoAPI Model Decoding")
struct QishuiModelDecodingTests {
    @Test("Decodes embedded video_model array and extracts backup CDN URLs ahead of main_url")
    func videoModelParsing() throws {
        let embedded = """
        {"video_list":[{"main_url":"https://v3-luna.douyinvod.com/a.m4a","backup_url":"https://v5-ex-luna.douyinvod.com/b.m4a","video_meta":{"quality":"highest","codec_type":"aac","bitrate":260272,"size":5995958},"encrypt_info":{"encrypt":true,"spade_a":"kLwey1C3Lcx9hDX/frgy8k68NvV/uTf1fL8swWW4GPJShRqurg=="}}]}
        """
        let payload = QishuiTrackPlayerPayload(
            mediaID: "7076692864675088418",
            expireAt: 1_800_000_000,
            videoModelString: embedded,
            urlPlayerInfo: nil
        )
        let streams = payload.parsedVideoStreams()
        #expect(streams.count == 1)
        #expect(streams[0].videoMeta?.quality == "highest")
        #expect(streams[0].candidateURLs.first?.host == "v5-ex-luna.douyinvod.com")
    }

    @Test("Converts QishuiTrack millisecond duration into rounded StoreTrack seconds")
    func trackStoreConversion() {
        let track = QishuiTrack(
            id: "7076692864675088418",
            name: "黄昏思绪",
            durationMs: 184_298,
            album: QishuiAlbum(id: "1", name: "黄昏思绪"),
            artists: [QishuiArtist(id: "2", name: "火箭狗")]
        )
        let stored = track.toStoreTrack()
        #expect(stored.uniqueId == "7076692864675088418")
        #expect(stored.duration == 184)
        #expect(stored.performer == "火箭狗")
    }
}
