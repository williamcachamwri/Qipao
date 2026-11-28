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

    @Test("Decodes mobile /luna/me/listen_stats cumulative (>1500h) and weekly seconds")
    func mobileListenStatsDecoding() throws {
        let json = """
        {
          "status_code": 0,
          "friend_rankings": {
            "title": "好友听歌周榜",
            "total": 1,
            "my_listen_duration": {
              "total_duration": 5578915,
              "sub_title": "听歌总时长·超过汽水星球98.7%的汽水用户",
              "week_duration": 181917,
              "week_rank": 1
            }
          }
        }
        """
        let decoded = try QishuiHTTPClient.makeDecoder().decode(
            QishuiMyListenStatsResponse.self,
            from: Data(json.utf8)
        )
        let dur = try #require(decoded.resolvedListenDuration)
        #expect(dur.totalDuration == 5_578_915)
        #expect((dur.totalDuration ?? 0) / 3600 == 1_549)
        #expect(((dur.totalDuration ?? 0) % 3600) / 60 == 41)
        #expect(dur.weekDuration == 181_917)
        #expect(dur.subTitle == "听歌总时长·超过汽水星球98.7%的汽水用户")
    }

    @Test("Computes Douyin vs Qishui following/follower counts and decodes music_wall tag objects")
    func douyinRelationCountsAndMusicWallTags() throws {
        let statsJSON = """
        {
          "count_following": 69,
          "count_follower": 10,
          "count_luna_following": 0,
          "count_luna_follower": 0
        }
        """
        let stats = try QishuiHTTPClient.makeDecoder().decode(
            QishuiUserStats.self,
            from: Data(statsJSON.utf8)
        )
        #expect(stats.countLunaFollowing == 0)
        #expect(stats.countDouyinFollowing == 69)
        #expect(stats.countLunaFollower == 0)
        #expect(stats.countDouyinFollower == 10)

        let wallJSON = """
        {
          "status_code": 0,
          "tracks": [],
          "tags": [{"tag": "华语流行"}, {"tag": "中文说唱"}, {"tag": "电音新浪潮"}]
        }
        """
        let wall = try QishuiHTTPClient.makeDecoder().decode(
            QishuiMusicWallResponse.self,
            from: Data(wallJSON.utf8)
        )
        #expect(wall.tags == ["华语流行", "中文说唱", "电音新浪潮"])
    }
}
