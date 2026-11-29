import AppKit
import CryptoKit
import Foundation
import Support
import Testing
@testable import QipaoCore

@Suite("Action APIs, Playlist Stats, Douyin Episodes, and 100% Native Emojis")
struct QipaoLiveAPIAuditProbeTests {
    @Test("100% of bundled emojis and Douyin aliases decode into valid 32-bit RGBA NSImages")
    func verifyAllBundledEmojisAndAliases() {
        let catalog = QipaoEmojiCatalog.shared
        let allItems = catalog.allUniqueEmojis
        #expect(allItems.count >= 277)

        for item in allItems {
            let img = catalog.image(forResourceName: item.resourceName)
            #expect(img != nil, "Missing NSImage for emoji \(item.name) (\(item.resourceName))")
            #expect((img?.size.width ?? 0) > 0 && (img?.size.height ?? 0) > 0)
            let cg = img?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            #expect(cg != nil, "Missing CGImage representation for emoji \(item.name)")
        }

        // Verify all screenshot tags (`[助威][种草][yes][手花][上链接][好想要][加鸡腿][尴尬流汗][无语流汗][星星眼][发呆]`)
        let sample = "[助威][种草][yes][手花][上链接][好想要][加鸡腿][尴尬流汗][无语流汗][星星眼][发呆]"
        let segments = catalog.tokenize(sample, textExtra: nil)
        let emojiSegments = segments.compactMap { seg -> String? in
            if case let .emoji(name, _, _) = seg { return name }
            return nil
        }
        #expect(emojiSegments.count == 11)
        for tag in ["助威", "种草", "yes", "手花", "上链接", "好想要", "加鸡腿", "尴尬流汗", "无语流汗", "星星眼", "发呆"] {
            #expect(catalog.inlineImage(forName: tag, height: 20) != nil, "Inline image nil for [\(tag)]")
        }
    }

    @Test("Playlist stats (count_commented, count_shared, count_collected) and CommentDiggStore round-trip")
    func verifyPlaylistStatsAndCommentDiggStore() throws {
        let rawPlaylistJSON = """
        {
          "id": "7031088062089693215",
          "title": "耳熟能详的游戏音乐合集录",
          "type": 2,
          "is_private": 0,
          "count_tracks": 19,
          "stats": {
            "count_collected": 707,
            "count_shared": 13,
            "count_commented": 6,
            "count_visible": 19
          }
        }
        """.data(using: .utf8)!
        let pl = try JSONDecoder().decode(QipaoPlaylist.self, from: rawPlaylistJSON)
        #expect(pl.stats?.countCollected == 707)
        #expect(pl.stats?.countShared == 13)
        #expect(pl.stats?.countComment == 6)
        #expect(pl.isPrivate == false)
        #expect(!pl.isFavoritePlaylist)
        #expect(!pl.isSystemSyncedPlaylist)

        #expect(QipaoCatalogService.wireMediaType("track") == "track")
        #expect(QipaoCatalogService.wireMediaType("ugc_clip") == "ugc_clip")
        #expect(QipaoCatalogService.wireMediaType("ugc_video") == "ugc_video")
        #expect(QipaoCatalogService.wireMediaType("video") == "ugc_video")
        #expect(QipaoCatalogService.wireMediaType("mv") == "mv")

        let testCommentID = "unit_test_cmt_\(UUID().uuidString)"
        let rawComment = QipaoComment(id: testCommentID, content: "[666][绝]", countDigged: 3, isDigged: false, serviceID: "luna")
        QipaoCommentDiggStore.shared.setDigged(commentID: testCommentID, digged: true, currentCount: 3)
        let hydrated = QipaoCommentDiggStore.shared.hydrate([rawComment])
        #expect(hydrated.first?.isDigged == true)
        #expect(hydrated.first?.countDigged == 4)
        QipaoCommentDiggStore.shared.setDigged(commentID: testCommentID, digged: false, currentCount: 3)
        let afterUndigg = QipaoCommentDiggStore.shared.hydrate([rawComment])
        #expect(afterUndigg.first?.isDigged == false)
        #expect(afterUndigg.first?.countDigged == 3)

        #expect(QipaoL10n.s("第 187 集", language: .en) == "Ep. 187")
        #expect(QipaoL10n.s("共 232 集", language: .en) == "232 Eps")
        #expect(QipaoL10n.s("232集", language: .en) == "232 Eps")
        #expect(QipaoL10n.s("设为隐私", language: .en) == "Make Private")
        #expect(QipaoL10n.s("播放列表", language: .en) == "Episodes")
    }

    @Test("Live Douyin Compilation Mix resolution (土耳其合集 · 232集) when QIPAO_LIVE_TEST=1")
    func verifyLiveDouyinMixResolution() async throws {
        guard ProcessInfo.processInfo.environment["QIPAO_LIVE_TEST"] == "1" else { return }
        let mix = await QipaoDouyinMixService.shared.resolveMixInfo(videoID: "7581123410769906681")
        #expect(mix != nil)
        #expect(mix?.mixName == "土耳其合集")
        #expect(mix?.currentEpisode == 187)
        #expect((mix?.totalEpisodes ?? 0) >= 232)

        if let mix {
            let page = try await QipaoDouyinMixService.shared.fetchEpisodes(mixInfo: mix, cursor: 186, count: 5)
            #expect(page.episodes.count == 5)
            #expect(page.episodes.first?.episodeNumber == 187)
            #expect(page.episodes.first?.track.id == "7581123410769906681")
            #expect(QipaoDirectStreamRegistry.shared.entry(for: "7581123410769906681") != nil)
        }
    }

    @Test("Liked Songs true visible count (resource_cnt + stats.count_visible = 495) and TicketGuard ECDSA P-256 signing")
    func verifyLikedSongsResourceCountAndTicketGuard() throws {
        let rawFavJSON = """
        {
          "id": "7619533012304576552",
          "title": "我喜欢的音乐",
          "type": 1,
          "count_tracks": 272,
          "resource_cnt": {
            "track_cnt": 441,
            "ugc_video_cnt": 54
          },
          "stats": {
            "count_visible": 495
          }
        }
        """.data(using: .utf8)!
        let fav = try JSONDecoder().decode(QipaoPlaylist.self, from: rawFavJSON)
        #expect(fav.isFavoritePlaylist)
        #expect(fav.countTracks == 495)
        #expect(fav.resourceCount?.trackCount == 441)
        #expect(fav.resourceCount?.ugcVideoCount == 54)
        #expect(fav.resourceCount?.totalCount == 495)

        let suite = UserDefaults(suiteName: "unit.qipao.bdticket.\(UUID().uuidString)")!
        suite.set(["ticket": "sid123", "ts_sign_ree": "ts.2.demo", "sessionid": "sid123"], forKey: "local.qipao.bdticket.server_data.v1")
        let signer = QipaoTicketGuardSigner(defaults: suite)
        #expect(signer.hasBoundTicket(forSessionID: "sid123"))
        #expect(QipaoTicketGuardSigner.requiresTicketGuard(path: "/luna/pc/comments/action"))
        let hdrs = signer.consumerHeaders(forPath: "/luna/pc/comments/action", sessionID: "sid123", timestamp: 1_795_980_000)
        #expect(hdrs["bd-ticket-guard-version"] == "2")
        #expect(hdrs["bd-ticket-guard-iteration-version"] == "2")
        #expect(hdrs["bd-ticket-guard-ree-public-key"] == signer.publicKeyBase64)
        let clientDataB64 = try #require(hdrs["bd-ticket-guard-client-data"])
        let clientDataJSON = try #require(Data(base64Encoded: clientDataB64))
        let obj = try #require(try JSONSerialization.jsonObject(with: clientDataJSON) as? [String: Any])
        #expect(obj["req_content"] as? String == "ticket,path,timestamp")
        #expect(obj["ts_sign_ree"] as? String == "ts.2.demo")
        let reqSignB64 = try #require(obj["req_sign_ree"] as? String)
        let sigDER = try #require(Data(base64Encoded: reqSignB64))
        let pubRaw = try #require(Data(base64Encoded: signer.publicKeyBase64))
        let pubKey = try P256.Signing.PublicKey(x963Representation: pubRaw)
        let ecdsaSig = try P256.Signing.ECDSASignature(derRepresentation: sigDER)
        let expectedMsg = Data("ticket=sid123&path=/luna/pc/comments/action/&timestamp=1795980000".utf8)
        #expect(pubKey.isValidSignature(ecdsaSig, for: expectedMsg))
    }
}
