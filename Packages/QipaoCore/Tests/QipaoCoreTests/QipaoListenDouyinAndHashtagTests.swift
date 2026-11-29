import AppKit
import Foundation
import Support
import Testing
@testable import QipaoCore

@Suite("Qipao 听抖音 & Hashtag Search Suite")
struct QipaoListenDouyinAndHashtagTests {

    @Test("Decodes QipaoListenVideoModuleResponse categories, playlist IDs, and deeplink fallback")
    func decodeListenVideoModulePayload() throws {
        let sampleJSON = """
        {
          "categories": [
            {"ID": 7425531357918828554, "Name": "有声小说", "Symbol": "audiobook"},
            {"ID": 7425531055719716915, "Name": "影视解说", "Symbol": "films_and_television"}
          ],
          "modules": [
            {
              "extra": {"playlist": {"media_count": 69, "playlist_id": "7619566694684557364"}},
              "link": "luna://luna.com/playlist_listenvideo?listen_video_playlist_type=listen_video_my_favourite&playlist_id=7619566694684557364",
              "title": "我喜欢的",
              "type": "listen_video_my_favourite"
            },
            {
              "link": "luna://luna.com/playlist_listenvideo?listen_video_playlist_type=listen_video_aweme_collect&playlist_id=7619566694684573748",
              "title": "我收藏的"
            },
            {
              "link": "luna://luna.com/playlist_listenvideo?listen_video_playlist_type=listen_video_recent_play",
              "title": "历史播放",
              "type": "listen_video_recent_play"
            }
          ]
        }
        """.data(using: .utf8)!

        let decoded = try QipaoHTTPClient.makeDecoder().decode(QipaoListenVideoModuleResponse.self, from: sampleJSON)
        #expect(decoded.categories.count == 2)
        #expect(decoded.categories[0].id == 7425531357918828554)
        #expect(decoded.categories[0].name == "有声小说")
        #expect(decoded.categories[0].symbol == "audiobook")

        #expect(decoded.modules.count == 3)
        #expect(decoded.modules[0].playlistID == "7619566694684557364")
        #expect(decoded.modules[0].mediaCount == 69)
        #expect(decoded.modules[1].type == "listen_video_aweme_collect")
        #expect(decoded.modules[1].playlistID == "7619566694684573748")
        #expect(decoded.modules[2].type == "listen_video_recent_play")
    }

    @Test("Hashtag token normalization and search result formatting")
    func hashtagNormalizationAndModel() {
        #expect(QipaoSearchService.cleanHashtagToken("  #汽水开放麦 ") == "汽水开放麦")
        #expect(QipaoSearchService.cleanHashtagToken("＃＃治愈系风景") == "治愈系风景")
        #expect(QipaoSearchType.allCases.contains(.hashtag))

        let item = QipaoHashtagSearchResult(
            hashtagID: "7676401935494791218",
            cleanTitle: "#汽水开放麦",
            subtitle: "汽水开放麦，等你来开麦",
            viewCount: 12000,
            actCount: 350,
            matchCount: 8,
            isOfficialTopic: true
        )
        #expect(item.cleanTitle == "汽水开放麦")
        #expect(item.displayTag == "#汽水开放麦")
        #expect(item.id == "official:7676401935494791218")
    }

    @Test("100% 3-language localization coverage and SF Symbol validity for 听抖音 & Hashtag Search")
    func threeLanguageLocalizationAndSymbolsCoverage() {
        let keys = [
            "听抖音",
            "闭屏也能听抖音 · 同步抖音喜欢与收藏视频",
            "话题",
            "搜索歌曲、歌手、专辑、歌单、#话题",
            "热门话题",
            "相关话题",
            "官方话题",
            "抖音话题",
            "参与",
            "暂无相关话题内容",
            "加载更多动态",
            "精选推荐",
            "长视频合集",
            "音乐MV",
            "有声小说",
            "社会",
            "影视解说",
            "相声",
            "历史",
            "我喜欢的",
            "我收藏的",
            "抖音收藏",
            "抖音同步片单",
            "视频画面",
            "闭屏纯听",
            "纯听省电模式 · 已关闭视频解码",
            "全屏沉浸播放",
            "换一批",
            "加载更多视频",
            "已为你换一批抖音视频",
            "视频章节",
            "倍速",
            "不感兴趣",
            "上一条视频",
            "下一条视频",
            "连播全部",
            "返回推荐视频",
            "69 个视频",
            "12 条内容",
            "1.5K 次浏览",
            "320 人参与",
            "高清视频",
            "高清视频原声",
            "已加载该分类当前全部推荐视频"
        ]

        for key in keys {
            let hans = QipaoL10n.s(key, language: .zhHans)
            let hant = QipaoL10n.s(key, language: .zhHant)
            let en = QipaoL10n.s(key, language: .en)
            #expect(!hans.isEmpty)
            #expect(!hant.isEmpty)
            #expect(!en.isEmpty)
            let hasCJKInEnglish = en.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            #expect(!hasCJKInEnglish, "English translation for '\(key)' leaked CJK: '\(en)'")
        }

        let symbols = [
            "sparkles",
            "film.stack",
            "music.note.tv",
            "headphones",
            "newspaper",
            "film",
            "theatermasks",
            "building.columns",
            "play.rectangle",
            "heart.fill",
            "bookmark.fill",
            "clock.arrow.circlepath"
        ]
        for sym in symbols {
            #expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil, "Missing SF Symbol: \(sym)")
        }
    }

    @Test("Video thumbnail CDN mirror ranking, signature-invariant cache keys, and sidebar toggle l10n")
    @MainActor
    func videoThumbnailCacheKeysAndSidebarLocalization() throws {
        #expect(NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: nil) != nil)

        let info = QipaoURLInfo(
            uri: "tos-cn-p-0015/o8VideoThumb123",
            urls: [
                "https://p26-sign.douyinpic.com/tos-cn-p-0015/o8VideoThumb123~tplv-dy-360p.jpeg?x-expires=1800000000&x-signature=AAA&l=req1",
                "https://p11-sign.douyinpic.com/tos-cn-p-0015/o8VideoThumb123~tplv-dy-360p.jpeg?x-expires=1800000000&x-signature=BBB&l=req1",
                "https://p3-sign.douyinpic.com/tos-cn-p-0015/o8VideoThumb123~tplv-dy-360p.jpeg?x-expires=1800000000&x-signature=CCC&l=req1"
            ]
        )

        let resolved = try #require(QipaoImageURLBuilder.coverURL(from: info, sidePixels: 480))
        #expect(resolved.host == "p3-sign.douyinpic.com")

        let fallbacks = QipaoImageURLBuilder.fallbackURLs(for: resolved)
        #expect(fallbacks.count == 2)
        #expect(fallbacks.first?.host == "p11-sign.douyinpic.com")

        let rotatedURL = try #require(URL(
            string: "https://p26-sign.douyinpic.com/tos-cn-p-0015/o8VideoThumb123~tplv-dy-360p.jpeg?x-expires=1999999999&x-signature=ZZZ&l=req999"
        ))
        #expect(
            QipaoImageURLBuilder.canonicalCacheKey(for: resolved)
                == QipaoImageURLBuilder.canonicalCacheKey(for: rotatedURL)
        )
        #expect(
            QipaoImageURLBuilder.canonicalCacheKey(for: resolved)
                == "cdn:/tos-cn-p-0015/o8VideoThumb123~tplv-dy-360p.jpeg"
        )

        let keys = [
            "显示边栏", "隐藏边栏", "显示 / 隐藏边栏",
            "拉黑该歌手", "拉黑该视频创作者", "拉黑该创作者", "移出黑名单",
            "立即播放视频", "收藏此视频", "取消收藏视频"
        ]
        for key in keys {
            let enVal = QipaoL10n.s(key, language: .en)
            #expect(!enVal.isEmpty && enVal != key)
            #expect(enVal.range(of: "\\p{Han}", options: .regularExpression) == nil, "CJK leaked in EN: \(enVal)")
        }

        let offsetKRC = QipaoRawLyric(
            content: "[offset:500]\n[10500,2000]<0,400,0>你<400,600,0>好",
            type: "krc"
        )
        let parsedKRC = QipaoLyricConverter.parse(offsetKRC)
        #expect(parsedKRC.count == 1)
        #expect(abs(parsedKRC[0].time - 10.0) < 0.001)
        #expect(abs((parsedKRC[0].syllables.first?.startTime ?? 0) - 10.0) < 0.001)
    }

    @Test("Live end-to-end verification of 听抖音 modules, video-tab, category Load More pagination, and #hashtag search")
    func liveListenDouyinAndHashtagIntegration() async throws {
        guard ProcessInfo.processInfo.environment["QIPAO_PROBE_LIVE_DOUYIN"] == "1" else {
            return
        }
        guard QipaoCookieJar.shared.hasAuthenticatedSession else {
            return
        }

        let feedService = QipaoFeedService()
        let searchService = QipaoSearchService()

        // 1. Live `/luna/v2/feed/listen-video/module?scene=0`
        let modResp = try await feedService.fetchListenVideoModules()
        #expect(!modResp.categories.isEmpty)
        #expect(!modResp.modules.isEmpty)
        let favModule = modResp.modules.first { $0.type == "listen_video_my_favourite" }
        #expect(favModule?.playlistID?.isEmpty == false)

        // 2. Live `/luna/feed/video-tab` & combined `fetchListenDouyinFeed`
        let douyinTab = try await feedService.fetchDouyinVideoTabFeed(count: 10)
        #expect(!douyinTab.isEmpty)
        #expect(douyinTab.allSatisfy { !$0.id.isEmpty && $0.isVideoEntity })

        let combinedFeed = try await feedService.fetchListenDouyinFeed(count: 14)
        #expect(!combinedFeed.isEmpty)

        // 3. Live `#话题` Hashtag search (official topic + Douyin video `#tag`)
        let officialBundle = try await searchService.searchHashtags(query: "#汽水开放麦")
        #expect(!officialBundle.hashtags.isEmpty)
        #expect(officialBundle.hashtags.contains { $0.isOfficialTopic && $0.cleanTitle.contains("汽水开放麦") })
        #expect(!officialBundle.tracks.isEmpty)

        let douyinTagBundle = try await searchService.searchHashtags(
            query: "#治愈",
            extraVideoPool: douyinTab
        )
        #expect(!douyinTagBundle.hashtags.isEmpty)
        #expect(douyinTagBundle.hashtags[0].displayTag == "#治愈")
        #expect(!douyinTagBundle.tracks.isEmpty)

        let sugItems = try await searchService.suggest(query: "#治愈")
        #expect(!sugItems.isEmpty)
        #expect(sugItems[0].contentType == "hashtag")

        // 4. Verify live Load More pagination across category tags returns unseen videos
        for cat in modResp.categories.prefix(2) {
            let page1 = try await feedService.fetchListenVideoCategoryFeed(categoryID: cat.id, count: 8, playedMedia: [])
            #expect(!page1.isEmpty)
            let excluded = page1.map { (id: $0.id, type: $0.effectiveMediaType) }
            let page2 = try await feedService.fetchListenVideoCategoryFeed(categoryID: cat.id, count: 8, playedMedia: excluded)
            let p1IDs = Set(page1.map(\.id))
            let newInPage2 = page2.filter { !p1IDs.contains($0.id) }
            #expect(!newInPage2.isEmpty, "Category \(cat.name) Load More must yield fresh unseen videos")
        }
    }
}
