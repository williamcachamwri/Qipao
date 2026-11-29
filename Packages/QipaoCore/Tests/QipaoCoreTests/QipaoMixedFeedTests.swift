import Foundation
import Testing
@testable import QipaoCore

@Suite("Qipao iPhone Mixed Video + Track Feed")
struct QipaoMixedFeedTests {
    @Test("Decodes iPhone /luna/feed/video_playlist video_track_mix response and cleans hashtag captions")
    func videoPlaylistDecodingAndCaptionCleaning() throws {
        let json = """
        {
          "status_code": 0,
          "videos": [
            {
              "id": "7644143525098415790",
              "type": "video_track_mix",
              "entity": {
                "video": {
                  "video_id": "7644143525098415790",
                  "type": "ugc_video",
                  "title": "",
                  "description": "你问我怎么回到2025年夏天. #音乐分享 #戴上耳机 #回忆",
                  "duration": 190752,
                  "width": 1920,
                  "height": 1080,
                  "video_type": ["music_video"],
                  "artists": [{"id": "7337177228625561626", "name": "屿川."}],
                  "share_cover_url": {
                    "need_complete_url": true,
                    "urls": ["https://p11-sign.douyinpic.com/tos-cn-i-0813c001/cover720.jpeg"]
                  },
                  "image_url": {
                    "need_complete_url": true,
                    "urls": ["https://p5-sign.douyinpic.com/tos-cn-p-0015/cover360.jpeg"]
                  },
                  "warn_info": {
                    "title": "AI生成",
                    "content": "作者声明：内容由 AI 生成"
                  }
                }
              }
            },
            {
              "id": "7644143525098415791",
              "type": "video",
              "entity": {
                "video_wrapper": {
                  "video": {
                    "id": "7644143525098415791",
                    "type": "mv",
                    "title": "晴天（官方MV）",
                    "duration": 269000,
                    "width": 1920,
                    "height": 1080,
                    "artists": [{"id": "100", "name": "周杰伦"}]
                  }
                }
              }
            }
          ]
        }
        """

        let resp = try QipaoHTTPClient.makeDecoder().decode(
            QipaoFeedVideoPlaylistResponse.self,
            from: Data(json.utf8)
        )
        #expect(resp.tracks.count == 2)

        let first = resp.tracks[0]
        #expect(first.id == "7644143525098415790")
        #expect(first.isVideoEntity == true)
        #expect(first.effectiveMediaType == "ugc_video")
        #expect(first.name == "你问我怎么回到2025年夏天")
        #expect(first.subName == "#音乐分享 #戴上耳机 #回忆")
        #expect(first.artistDisplayName == "屿川.")
        #expect(first.isAICreated == true)
        #expect(first.coverURL()?.absoluteString.contains("cover720.jpeg") == true)

        let second = resp.tracks[1]
        #expect(second.id == "7644143525098415791")
        #expect(second.isVideoEntity == true)
        #expect(second.effectiveMediaType == "mv")
        #expect(second.name == "晴天（官方MV）")
        #expect(second.artistDisplayName == "周杰伦")
    }

    @Test("Interleaves music_video items into regular audio tracks at natural iPhone cadence without duplicates")
    func interleaveMixedFeedCadence() {
        let tracks = (1...9).map { idx in
            QipaoTrack(id: "t\(idx)", name: "Track \(idx)", mediaType: "track")
        }
        let videos = [
            QipaoTrack(id: "v1", name: "Video 1", mediaType: "ugc_video"),
            QipaoTrack(id: "v2", name: "Video 2", mediaType: "mv"),
            QipaoTrack(id: "t2", name: "Duplicate Track 2", mediaType: "ugc_video")
        ]

        let mixed = QipaoFeedService.interleaveMixedFeed(tracks: tracks, videos: videos, stride: 2)
        #expect(mixed.count == 11)
        #expect(mixed[0].id == "t1")
        #expect(mixed[1].id == "v1")
        #expect(mixed[1].isVideoEntity == true)
        #expect(mixed[2].id == "t2")
        #expect(mixed[3].id == "t3")
        #expect(mixed[4].id == "v2")
        #expect(mixed[4].isVideoEntity == true)
    }

    @Test("Disables automatic video mixing for sleep and focus scene modes")
    func sceneModeVideoMixGuard() {
        #expect(QipaoFeedService.supportsVideoMixing(sceneMode: nil) == true)
        #expect(QipaoFeedService.supportsVideoMixing(sceneMode: QipaoSceneModeItem(sceneModeID: 2, subQueueType: "dj", title: "DJ模式")) == true)
        #expect(QipaoFeedService.supportsVideoMixing(sceneMode: QipaoSceneModeItem(sceneModeID: 9, subQueueType: "sleep", title: "助眠模式")) == false)
        #expect(QipaoFeedService.supportsVideoMixing(sceneMode: QipaoSceneModeItem(sceneModeID: 10, subQueueType: "focus", title: "学习专注")) == false)
    }

    @Test("Opt-in live verification that fetchFeedSongTab(feedMode: .mix) returns both tracks and playable videos")
    func liveMixedFeedEndToEnd() async throws {
        guard ProcessInfo.processInfo.environment["QIPAO_PROBE_LIVE_FEED"] == "1" else {
            return
        }
        let feedService = QipaoFeedService()
        let mixed = try await feedService.fetchFeedSongTab(
            count: 20,
            isFirstRequest: false,
            feedMode: .mix,
            playedMedia: [
                (id: "7123456789012345678", type: "track"),
                (id: "7644143525098415790", type: "ugc_video")
            ],
            totalRequestCount: 2
        )
        let normalTracks = mixed.filter { !$0.isVideoEntity }
        let videoTracks = mixed.filter { $0.isVideoEntity }
        print("MIXED_FEED_WITH_PLAYED total=\(mixed.count) tracks=\(normalTracks.count) videos=\(videoTracks.count) auth=\(QipaoCookieJar.shared.hasAuthenticatedSession)")
        for (idx, item) in mixed.prefix(12).enumerated() {
            print("  [\(idx)] \(item.isVideoEntity ? "🎬 VIDEO" : "🎵 TRACK") \(item.name) — \(item.artistDisplayName) (\(item.effectiveMediaType), dur=\(item.durationSeconds ?? -1)s)")
        }
        #expect(!normalTracks.isEmpty)
        #expect(!videoTracks.isEmpty)
    }
}
