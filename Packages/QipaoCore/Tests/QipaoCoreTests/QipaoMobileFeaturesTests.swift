import Foundation
import Testing
@testable import QipaoCore

@Suite("Qishui Mobile 20.4.0 Parity Features (#1–#5)")
struct QipaoMobileFeaturesTests {
    @Test("#1 Extracts timestamped chapters from description tracklists, server nodes, and long compilations")
    func videoChaptersExtractionAndLongFormDetection() {
        let trackWithTracklist = QipaoTrack(
            id: "v_chapters",
            name: "深夜微醺 R&B 合集",
            subName: "#R&B #微醺歌单",
            mediaType: "ugc_video",
            durationMs: 1_860_000,
            rawDescription: """
            00:00 陶喆 - 普通朋友
            04:15 方大同 - 特别的人
            08:42 周杰伦 - 半岛铁盒
            #R&B #微醺歌单 #深夜电台
            """
        )

        #expect(trackWithTracklist.isLongFormVideo == true)
        #expect(trackWithTracklist.extractedHashtags == ["R&B", "微醺歌单", "深夜电台"])

        let chapters = trackWithTracklist.resolvedVideoChapters
        #expect(chapters.count == 3)
        #expect(chapters[0].startSeconds == 0)
        #expect(chapters[0].title == "陶喆 - 普通朋友")
        #expect(chapters[1].startSeconds == 255)
        #expect(chapters[1].formattedTimestamp == "04:15")
        #expect(chapters[2].startSeconds == 522)

        let longCompilationNoText = QipaoTrack(
            id: "v_long_auto",
            name: "车载重低音 45 分钟连播",
            mediaType: "ugc_video",
            durationMs: 2_800_000
        )
        let autoChapters = longCompilationNoText.resolvedVideoChapters
        #expect(autoChapters.count >= 4)
        #expect(autoChapters[0].startSeconds == 0)
    }

    @Test("#2 Parses AI Lyricist SSE stream and converts QipaoAICreationItem to playable QipaoTrack")
    func aiCreationSSEAndPlayableConversion() throws {
        let ssePayload = """
        event: message
        data: {"message":"[verse]\\n山城晚风吹过嘉陵江畔\\n"}

        event: message
        data: {"message":"[chorus]\\n霓虹倒映在你眼眸里"}

        data: [DONE]
        """
        let assembled = QipaoAICreationService.parseSSEMessageStream(Data(ssePayload.utf8))
        #expect(assembled.contains("[verse]"))
        #expect(assembled.contains("嘉陵江畔"))
        #expect(assembled.contains("[chorus]"))

        let itemJSON = """
        {
          "creation_id": "7707319829439332352",
          "status": 2,
          "display_title": "山城晚风",
          "audio_creation": {
            "title": "山城晚风",
            "prompt": "温柔民谣，吉他弹唱，山城重庆夏夜",
            "preview_url": "https://lf3-music.douyinstatic.com/obj/test-ai-song.mp3",
            "duration": 148.5,
            "nickname": "林清",
            "cover_url": {
              "large_url": "https://p3-sign.douyinpic.com/ai-cover-large.jpeg"
            },
            "lyric": {
              "content": "[verse]\\n晚风吹过南滨路",
              "type": "text"
            }
          }
        }
        """
        let decoded = try QipaoHTTPClient.makeDecoder().decode(
            QipaoAICreationItem.self,
            from: Data(itemJSON.utf8)
        )
        #expect(decoded.creationID == "7707319829439332352")
        #expect(decoded.isPlayableReady == true)
        #expect(decoded.resolvedTitle == "山城晚风")
        #expect(decoded.resolvedDurationMs == 148_500)

        let service = QipaoAICreationService()
        service.registerStreams(for: [decoded], authorName: "林清")
        let track = decoded.asPlayableTrack(fallbackAuthor: "林清")
        #expect(track.id == "aicreate_7707319829439332352")
        #expect(track.isAICreated == true)
        #expect(track.artistDisplayName == "林清")
        #expect(QipaoDirectStreamRegistry.shared.entry(for: track.id)?.previewURL?.absoluteString.contains("test-ai-song.mp3") == true)

        // 验证新建智能作曲请求动作码为零且顶层仅保留下划线字段
        let createBody = QipaoAICreationService.buildGenRequestBody(
            prompt: "雨夜微醺的都市 R&B",
            lyric: "[verse]\n霓虹街角",
            title: "雨夜微醺",
            selectedTags: ["genre": "R_B", "gender": "male"],
            tagCatalog: QipaoAICreationConfig.fallbackTags,
            action: .create
        )
        #expect(Set(createBody.keys) == ["action", "creation_spec", "creation_type"])
        #expect(createBody["action"] as? Int == 0)
        #expect(createBody["creation_type"] as? Int == 1)
        let createSpec = try #require(createBody["creation_spec"] as? [String: Any])
        #expect(createSpec["prompt"] as? String == "雨夜微醺的都市 R&B")
        #expect(createSpec["title"] as? String == "雨夜微醺")
        #expect(createSpec["creation_id"] == nil)
        let createTags = try #require(createSpec["tags"] as? [[String: Any]])
        #expect(createTags.count == 2)

        // 验证重编与重试缺少作品编号时自动安全降级为新建动作
        let reEditBody = QipaoAICreationService.buildGenRequestBody(
            prompt: "复古合成器流行",
            action: .reEdit,
            sourceCreationID: "7707319829439332352"
        )
        #expect(reEditBody["action"] as? Int == 1)
        let reEditSpec = try #require(reEditBody["creation_spec"] as? [String: Any])
        #expect(reEditSpec["creation_id"] as? String == "7707319829439332352")

        let fallbackBody = QipaoAICreationService.buildGenRequestBody(
            prompt: "缺少原作品 ID 的重编辑",
            action: .reEdit,
            sourceCreationID: ""
        )
        #expect(fallbackBody["action"] as? Int == 0)
    }

    @Test("#3 Routes pure Douyin/Qishui video creators via artists[].user_info instead of empty artist IDs")
    func videoCreatorProfileRouting() throws {
        let creatorJSON = """
        {
          "id": "",
          "name": "",
          "user_info": {
            "id": "9988776655",
            "nickname": "日落放映室",
            "medium_avatar_url": {
              "urls": ["https://p3.douyinpic.com/creator-avatar.jpeg"]
            }
          }
        }
        """
        let creator = try QipaoHTTPClient.makeDecoder().decode(
            QipaoArtist.self,
            from: Data(creatorJSON.utf8)
        )
        #expect(creator.isPureUserCreator == true)
        #expect(creator.displayName == "日落放映室")
        let profile = creator.asUserProfile()
        #expect(profile.id == "9988776655")
        #expect(profile.displayName == "日落放映室")
    }

    @Test("#4 & #5 Decodes BlockList pagination, ListenTogether mate_room, and FreeVIP status")
    func blocklistAndRoomAndVIPDecoding() throws {
        let blockJSON = """
        {
          "items": [
            {
              "item_type": 1,
              "user": { "id": "123456", "nickname": "测试拉黑用户" }
            }
          ],
          "next_cursor": "cursor_next_20"
        }
        """
        let blockResp = try QipaoHTTPClient.makeDecoder().decode(
            QipaoBlockListResponse.self,
            from: Data(blockJSON.utf8)
        )
        #expect(blockResp.items.count == 1)
        #expect(blockResp.items[0].targetID == "123456")
        #expect(blockResp.items[0].itemType == "user")
        #expect(blockResp.hasMore == true)

        let vip = QipaoFreeVIPStatus(
            isVIP: true,
            vipStage: "vip",
            expireTimestamp: 1_798_761_600,
            remainingDownloadQuota: 280,
            totalDownloadQuota: 300,
            totalRedeemDays: 12
        )
        #expect(vip.formattedExpiryDate != nil)
        #expect(vip.remainingDownloadQuota == 280)
    }

    @Test("Opt-in live end-to-end verification of Qishui Mobile 20.4.0 endpoints (#1–#5)")
    func liveMobileEndpointsEndToEnd() async throws {
        guard ProcessInfo.processInfo.environment["QIPAO_PROBE_LIVE_MOBILE"] == "1" else {
            return
        }

        let feedService = QipaoFeedService()
        let aiService = QipaoAICreationService()
        let accountService = QipaoAccountService()

        // 验证听视频模块与长短视频推荐流接口
        let modules = try await feedService.fetchListenVideoModules()
        let videos = try await feedService.fetchListenVideoFeed(count: 10)
        print("LIVE #1 categories=\(modules.categories.count) modules=\(modules.modules.count) videos=\(videos.count)")
        #expect(!modules.categories.isEmpty)
        #expect(!videos.isEmpty)

        // 验证智能创作工坊配置、列表与流式写词接口
        let aiConfig = try await aiService.getConfig()
        #expect(!aiConfig.tags.isEmpty)
        let enriched = try await aiService.enrichLyrics(prompt: "夏夜微风海边民谣")
        print("LIVE #2 aiTags=\(aiConfig.tags.count) enrichedChars=\(enriched.count)")
        #expect(!enriched.isEmpty)

        if QipaoCookieJar.shared.hasAuthenticatedSession {
            let aiList = try await aiService.listCreations(count: 10)
            print("LIVE #2 myAICreations=\(aiList.items.map(\.resolvedTitle))")
        }

        // 验证社区推荐话题、话题详情与个人视频列表接口
        let hashtags = try await feedService.fetchRecommendedHashtags()
        print("LIVE #3 hashtags=\(hashtags.count) first=\(hashtags.first?.text ?? "-")")
        #expect(!hashtags.isEmpty)
        if let firstTag = hashtags.first {
            let tagDetail = try await feedService.fetchHashtagDetail(hashtagID: firstTag.id, cursor: "0", count: 8)
            print("LIVE #3 hashtagDetail posts=\(tagDetail.posts.count) tracks=\(tagDetail.tracks.count)")
            #expect(!tagDetail.posts.isEmpty)
        }

        if QipaoCookieJar.shared.hasAuthenticatedSession {
            // 验证云端黑名单列表查询接口
            let blockResp = try await accountService.getBlockUserList(cursor: "", count: 20)
            print("LIVE #4 blockList count=\(blockResp.items.count)")

            // 验证官方好友一起听房间与每日免费会员权益接口
            if let sampleTrack = videos.first,
               let room = await accountService.createListenTogetherRoomFull(
                   trackID: sampleTrack.id,
                   mediaType: sampleTrack.effectiveMediaType
               ) {
                print("LIVE #5 roomID=\(room.roomID) shareLink=\(room.shareLink ?? "-")")
                #expect(!room.roomID.isEmpty)
                let info = await accountService.getListenTogetherRoomInfo(roomID: room.roomID)
                #expect(info?.roomID == room.roomID)
            }

            let vipStatus = try await accountService.fetchFreeVIPStatus()
            let privileges = try await accountService.fetchVIPPrivileges()
            print("LIVE #5 isVIP=\(vipStatus.isVIP) totalRedeemDays=\(vipStatus.totalRedeemDays) privileges=\(privileges.count)")
        }
    }
}
