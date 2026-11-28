import Foundation
import Support
import Testing
@testable import QishuiCore

@Suite("Qishui Complete Emoji Catalog & Feature Models")
struct QishuiEmojiAndFeatureTests {
    @Test("Every bundled emoji in emoji-manifest.json resolves a valid PNG image with 0 missing assets")
    func verifyAllBundledEmojisLoadPNG() {
        let catalog = QishuiEmojiCatalog.shared
        #expect(catalog.allEmojis.count >= 277)
        #expect(catalog.allUniqueEmojis.count >= 270)

        var missing: [String] = []
        for item in catalog.allEmojis {
            if catalog.image(forResourceName: item.resourceName) == nil {
                missing.append("\(item.name) (\(item.resourceName))")
            }
        }
        #expect(missing.isEmpty, "Missing emoji PNGs: \(missing.joined(separator: ", "))")

        let requiredDouyinTags = [
            "尴尬流汗", "无语流汗", "星星眼", "发呆", "哭哭", "贴贴", "求求了", "加功德", "躺平", "比心", "666"
        ]
        for tag in requiredDouyinTags {
            #expect(catalog.item(forName: tag) != nil, "Missing emoji mapping for [\(tag)]")
            #expect(catalog.inlineImage(forName: "[\(tag)]", height: 20) != nil, "Missing inline image for [\(tag)]")
        }
    }

    @Test("Comment tokenizer maps Douyin & Qishui emojis alongside @mentions")
    func verifyEmojiAndMentionTokenization() {
        let catalog = QishuiEmojiCatalog.shared
        let text = "前奏绝了[尴尬流汗][星星眼] @林清 [比心]"
        let mentionStart = ("前奏绝了[尴尬流汗][星星眼] " as NSString).length
        let mentionEnd = mentionStart + ("@林清" as NSString).length
        let extras = [
            QishuiCommentTextExtra(start: mentionStart, end: mentionEnd, type: 0, userID: "2948252183562426")
        ]

        let segments = catalog.tokenize(text, textExtra: extras)
        #expect(segments.count == 7)
        #expect(segments[0] == .text("前奏绝了"))
        if case .emoji(let name1, _, _) = segments[1] {
            #expect(name1 == "尴尬流汗")
        } else {
            Issue.record("Expected [尴尬流汗] emoji segment")
        }
        if case .emoji(let name2, _, _) = segments[2] {
            #expect(name2 == "星星眼")
        } else {
            Issue.record("Expected [星星眼] emoji segment")
        }
        if case .mention(let mText, let uid, _) = segments[4] {
            #expect(mText == "@林清")
            #expect(uid == "2948252183562426")
        } else {
            Issue.record("Expected @林清 mention segment")
        }
    }

    @Test("MusicWall, PrivacySetting, FollowList next_cursor, and BlockList decode cleanly")
    func verifyCloudModelsDecoding() throws {
        let wallJSON = """
        {
          "tags": ["华语流行", {"name": "电音新浪潮"}],
          "visibility": 2,
          "listen_duration": {"total_duration": 5400600},
          "tracks": [{"track": {"id": "12345", "name": "晴天"}}]
        }
        """.data(using: .utf8)!
        let wall = try JSONDecoder().decode(QishuiMusicWallResponse.self, from: wallJSON)
        #expect(wall.tags == ["华语流行", "电音新浪潮"])
        #expect(wall.listenDurationSeconds == 5_400_600)
        #expect(wall.tracks.first?.name == "晴天")

        let privJSON = """
        {
          "privacy_setting": {
            "follow_info_visibility": 0,
            "my_favorite_visibility": 1,
            "music_wall_visibility": 2,
            "sync_video_to_luna": 2
          }
        }
        """.data(using: .utf8)!
        let privResp = try JSONDecoder().decode(QishuiPrivacySettingResponse.self, from: privJSON)
        #expect(privResp.privacySetting?.isFollowPublic == true)
        #expect(privResp.privacySetting?.isFavoritePublic == false)
        #expect(privResp.privacySetting?.isMusicWallPublic == true)
        #expect(privResp.privacySetting?.isSyncDouyinEnabled == true)

        let blkJSON = """
        {
          "user_artist_list": [{"user_brief": {"id": "99", "nickname": "测试号"}}],
          "has_more": true,
          "next_cursor": "cur_50"
        }
        """.data(using: .utf8)!
        let blkResp = try JSONDecoder().decode(QishuiBlockListResponse.self, from: blkJSON)
        #expect(blkResp.items.count == 1)
        #expect(blkResp.items.first?.displayName == "测试号")
        #expect(blkResp.hasMore == true)
        #expect(blkResp.nextCursor == "cur_50")
    }

    @Test("100% 3-language localization coverage across zh-Hans, zh-Hant, and English with zero CJK leaks in English")
    func verifyThreeLanguageLocalizationCompleteness() {
        let keys = QishuiL10n.allSimplifiedKeys
        #expect(keys.count >= 695)

        var englishCJKLeaks: [String] = []
        for key in keys {
            let hans = QishuiL10n.s(key, language: .zhHans)
            let hant = QishuiL10n.s(key, language: .zhHant)
            let en = QishuiL10n.s(key, language: .en)
            #expect(hans == key)
            #expect(!hant.isEmpty)
            #expect(!en.isEmpty)
            if en.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) {
                englishCJKLeaks.append("\(key) -> \(en)")
            }
        }
        #expect(englishCJKLeaks.isEmpty, "English translations leaked CJK: \(englishCJKLeaks.joined(separator: "; "))")

        // Verify dynamic profile, comment, and playlist interpolations
        #expect(QishuiL10n.s("累计听歌 30 小时 35 分钟", language: .zhHant) == "累計聽歌 30 小時 35 分鐘")
        #expect(QishuiL10n.s("累计听歌 30 小时 35 分钟", language: .en) == "Listened 30 hr 35 min")
        #expect(QishuiL10n.s("村龄 252 天", language: .zhHant) == "樂齡 252 天")
        #expect(QishuiL10n.s("村龄 252 天", language: .en) == "252 days on Qishui")
        #expect(QishuiL10n.s("抖音号 55002372357", language: .en) == "Douyin ID 55002372357")
        #expect(QishuiL10n.s("隐私 · 17 首", language: .zhHant) == "隱私 · 17 首")
        #expect(QishuiL10n.s("隐私 · 17 首", language: .en) == "Private · 17 songs")
        #expect(QishuiL10n.s("共 94 首", language: .zhHant) == "共 94 首")
        #expect(QishuiL10n.s("共 94 首", language: .en) == "94 songs total")
        #expect(QishuiL10n.s("已选 12 首", language: .en) == "12 selected")
        #expect(QishuiL10n.s("气泡音", language: .zhHans) == "气泡音")
        #expect(QishuiL10n.s("气泡音", language: .zhHant) == "氣泡音")
        #expect(QishuiL10n.s("气泡音", language: .en) == "Qipao")
        #expect(QishuiL10n.s("编辑", language: .en) == "Edit")
        #expect(QishuiL10n.s("显示", language: .en) == "View")
        #expect(QishuiL10n.s("窗口", language: .en) == "Window")
        #expect(QishuiL10n.s("帮助", language: .en) == "Help")
        #expect(QishuiL10n.s("已选 5 行歌词", language: .en) == "5 lines selected")
        #expect(QishuiL10n.s("已选 1 行歌词", language: .en) == "1 line selected")
        #expect(QishuiL10n.s("已选 5 行歌词", language: .zhHant) == "已選 5 行歌詞")
        #expect(QishuiL10n.s("展开 12 条回复", language: .zhHant) == "展開 12 則回覆")
        #expect(QishuiL10n.s("展开 12 条回复", language: .en) == "View 12 replies")
        #expect(QishuiL10n.s("5 分钟前", language: .en) == "5m ago")
        #expect(QishuiL10n.toTraditionalChinese("重庆 大渡口") == "重慶 大渡口")
    }

    @Test("Comment image local file:// URL passthrough, JPEG priority, and groupType mapping")
    func verifyCommentImageURLAndGroupType() {
        #expect(QishuiCommentService.groupType(forMediaType: "track") == 0)
        #expect(QishuiCommentService.groupType(forMediaType: "ugc_video") == 1)
        #expect(QishuiCommentService.groupType(forMediaType: "mv") == 2)
        #expect(QishuiCommentService.groupType(forMediaType: "ugc_clip") == 3)
        #expect(QishuiCommentService.groupType(forMediaType: "playlist") == 4)

        let localFile = URL(fileURLWithPath: "/tmp/qishui-preview-test.jpg")
        let localImg = QishuiCommentImage(localFileURL: localFile)
        #expect(localImg.previewURL == localFile)
        #expect(localImg.fullSizeURL == localFile)
        #expect(localImg.previewURL?.isFileURL == true)

        let signedInfo = QishuiURLInfo(urls: [
            "https://p3-luna.douyinpic.com/img/tos-cn-i-p14lwwcsbr/abc~tplv-p14lwwcsbr-image.image",
            "https://p3-luna.douyinpic.com/img/tos-cn-i-p14lwwcsbr/abc~tplv-p14lwwcsbr-jpeg.jpeg"
        ])
        let resolved = QishuiImageURLBuilder.coverURL(from: signedInfo, sidePixels: 256)
        #expect(resolved?.absoluteString.hasSuffix(".jpeg") == true)
    }
}
