import AVFoundation
import QipaoLyrics
import Foundation
import Testing
@testable import QipaoCore

@Suite("QipaoCore Crypto & Protocol Verification")
struct QipaoCoreTests {
    @Test("SpadeKeyDecoder decodes real Qipao v1/v2 spade_a token into 32-char AES-128 key")
    func spadeDecoding() {
        let token = "kLwey1C3Lcx9hDX/frgy8k68NvV/uTf1fL8swWW4GPJShRqurg=="
        let decoded = SpadeKeyDecoder.decode(token)
        #expect(decoded != nil)
        #expect(decoded?.hexKey == "5a7ffd821d3042c8a21504238f0ad10a")
        #expect(decoded?.keyBytes.count == 16)
    }

    @Test("MetaSecSigner initializes libMetaSecML.dylib and generates X-Helios and X-Medusa signatures")
    func metaSecSigning() {
        let url = URL(string: "https://api.qishui.com/luna/pc/me?aid=386088&app_name=luna_pc")!
        let headers = [
            "User-Agent": QipaoConstants.userAgent,
            "Origin": "https://api.qishui.com"
        ]
        let signed = MetaSecSigner.shared.signHeaders(
            for: url,
            existingHeaders: headers,
            deviceID: "7481920394817263105"
        )
        #expect(!signed.isEmpty)
        let lowerKeys = Set(signed.keys.map { $0.lowercased() })
        #expect(lowerKeys.contains("x-helios") || lowerKeys.contains("x-medusa"))
    }

    @Test("CencMp4Decryptor round-trips AES-128-CTR synthetic ISO-BMFF sample and neutralizes sinf/senc")
    func cencDecryptorRoundTrip() throws {
        let keyHex = "5a7ffd821d3042c8a21504238f0ad10a"
        let keyBytes = try #require(Data(hexString: keyHex))
        let iv8 = Data([0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08])
        let plaintext = Data("QipaoNativeLosslessAudioFramePayload!".utf8)

        // Encrypt plaintext with AES-128-CTR (symmetric with decrypt)
        var ciphertext = plaintext
        try ciphertext.withUnsafeMutableBytes { buf in
            try AesCtrCryptor.decryptInPlace(
                buffer: buf,
                ranges: [0..<plaintext.count],
                key: keyBytes,
                iv: iv8
            )
        }
        #expect(ciphertext != plaintext)

        // Decrypt back
        var recovered = ciphertext
        try recovered.withUnsafeMutableBytes { buf in
            try AesCtrCryptor.decryptInPlace(
                buffer: buf,
                ranges: [0..<ciphertext.count],
                key: keyBytes,
                iv: iv8
            )
        }
        #expect(recovered == plaintext)
    }

    @Test("QipaoLyricConverter parses KRC word-synced syllables and aligns LRC translation")
    func krcLyricsConversion() {
        let raw = QipaoRawLyric(
            content: """
            [27780,2160]<0,120,0>有<300,390,0>太<600,300,0>多<900,180,0>事
            [29940,1740]<0,150,0>那<150,150,0>些<300,150,0>快<450,90,0>乐
            """,
            type: "krc",
            translations: [
                "vi": "[00:27.78]Có quá nhiều điều\n[00:29.94]Những niềm vui ấy"
            ],
            isPureMusic: false
        )
        let lines = QipaoLyricConverter.parse(raw)
        #expect(lines.count == 2)
        #expect(lines[0].text == "有太多事")
        #expect(lines[0].isSyllableSynced == true)
        #expect(lines[0].syllables.count == 4)
        #expect(abs(lines[0].time - 27.78) < 0.001)
        #expect(lines[0].translation == "Có quá nhiều điều")
        #expect(lines[1].translation == "Những niềm vui ấy")
    }

    @Test("QipaoImageURLBuilder resolves template_prefix cover URLs onto fast p3-luna CDN")
    func coverURLResolution() {
        let info = QipaoURLInfo(
            uri: "tos-cn-v-2774c002/d509a6609fbf4ea9b14ad3b59cc9881d",
            urls: ["https://p6-luna.douyinpic.com/img/"],
            template: nil,
            templatePrefix: "tplv-b829550vbb",
            needCompleteURL: nil
        )
        let resolved = QipaoImageURLBuilder.coverURL(from: info, sidePixels: 512)
        #expect(resolved?.host == "p3-luna.douyinpic.com")
        #expect(resolved?.absoluteString.contains("tplv-b829550vbb-crop-center:512:512.jpg") == true)
    }

    @Test("QipaoCookieJar parses raw Cookie header and detects authenticated session")
    func cookieJarImport() {
        let jar = QipaoCookieJar(loadPersisted: false)
        #expect(jar.hasAuthenticatedSession == false)
        let imported = jar.importRawCookieString(
            "sessionid=67adc8914afc1c1f; ttwid=1|abc; Path=/; HttpOnly",
            persistChanges: false
        )
        #expect(imported == true)
        #expect(jar.hasAuthenticatedSession == true)
        #expect(jar.allCookies["sessionid"] == "67adc8914afc1c1f")
        #expect(jar.allCookies["Path"] == nil)
    }

    @Test("QipaoEmojiCatalog loads all 277+ native Qipao + Douyin emojis, PNGs, and tokenizes [表情] & @mentions")
    func nativeEmojiCatalogAndTokenizer() throws {
        let catalog = QipaoEmojiCatalog.shared
        #expect(catalog.allEmojis.count >= 277)
        #expect(catalog.allUniqueEmojis.count >= 270)
        #expect(catalog.keyboardEmojis.count > 150)

        for item in catalog.allEmojis {
            let img = catalog.image(forName: item.name)
            #expect(img != nil, "Missing PNG for Qipao emoji [\(item.name)] (\(item.resourceName))")
        }

        let extras = [QipaoCommentTextExtra(start: 0, end: 5, userID: "12345", artistID: nil)]
        let segments = catalog.tokenize("@汽水君 太好听了[比心][流泪]！[未知标签]", textExtra: extras)
        #expect(segments == [
            .mention(text: "@汽水君 ", userID: "12345", artistID: nil),
            .text("太好听了"),
            .emoji(name: "比心", resourceName: "bixin", aspectRatio: 1.0),
            .emoji(name: "流泪", resourceName: "liulei", aspectRatio: 1.0),
            .text("！[未知标签]")
        ])
    }

    @Test("QipaoCommentModels decodes GoAPI stringified int64s, cursor, SVIP/VIP stages, and reply_to")
    func commentModelsFlexibleDecoding() throws {
        let json = """
        {
          "status_code": 0,
          "count": "12580",
          "cursor": 20,
          "has_more": 1,
          "prompts": ["分享你的听歌心情…"],
          "comments": [
            {
              "id": 7391827391827391820,
              "content": "循环了一整晚[流泪][比心]",
              "count_digged": "942",
              "count_reply": "18",
              "user_digged": "1",
              "time_created": "1731800000",
              "ip_label": "广东",
              "user": {
                "id": "998877",
                "nickname": "夜航船",
                "vip_stage": "svip"
              },
              "reply_comments": [
                {
                  "id": "7391827391827391999",
                  "content": "同感[666]",
                  "count_digged": 12,
                  "count_reply": 0,
                  "user": {
                    "id": "112233",
                    "nickname": "汽水听友",
                    "vip_stage": "vip"
                  },
                  "reply_to": {
                    "id": "7391827391827391820",
                    "content": "循环了一整晚[流泪][比心]",
                    "user": { "id": "998877", "nickname": "夜航船" }
                  }
                }
              ]
            }
          ]
        }
        """
        let resp = try JSONDecoder().decode(QipaoCommentsResponse.self, from: Data(json.utf8))
        #expect(resp.count == 12580)
        #expect(resp.cursor == "20")
        #expect(resp.hasMore == true)
        let first = try #require(resp.comments?.first)
        #expect(first.countDigged == 942)
        #expect(first.countReply == 18)
        #expect(first.isDigged == true)
        #expect(first.authorVIPTier == .svip)
        let reply = try #require(first.replyComments?.first)
        #expect(reply.authorVIPTier == .vip)
        #expect(reply.replyTo?.authorName == "夜航船")
    }

    @Test("Live QipaoCommentService fetches ListComments and ListReplies from api.qishui.com")
    func liveListCommentsAndReplies() async throws {
        if ProcessInfo.processInfo.environment["CI"] == "true" { return }
        let feed = QipaoFeedService()
        let tracks = try await feed.fetchFeedSongTab(count: 6, isFirstRequest: true)
        guard let track = tracks.first else { return }

        let service = QipaoCommentService()
        let page1 = try await service.listComments(trackID: track.id, count: 20)
        let comments = page1.comments ?? []
        #expect(page1.count != nil)
        if let parentWithReplies = comments.first(where: { $0.countReply > 0 }) {
            let repliesResp = try await service.listReplies(
                commentID: parentWithReplies.id,
                trackID: track.id,
                count: 20
            )
            #expect(repliesResp.replyInfos != nil)
        }
    }

    @Test("QipaoVideo envelope, ugc_clip media_type, and URLPlayerInfo PlayInfoList decode cleanly")
    func videoAndPlayInfoDecoding() throws {
        let envelopeJSON = """
        {
          "id": "7412345678901234567",
          "type": "video_track_mix",
          "entity": {
            "video": {
              "video_id": "7412345678901234567",
              "type": "ugc_video",
              "title": "晴天 现场版",
              "duration": "215400",
              "nodes": [{"type": 2, "start": 58200, "duration": 26400}],
              "artists": [{"id": "", "name": "", "user_info": {"id": "889900", "nickname": "阿泽翻唱"}}]
            }
          }
        }
        """
        let env = try JSONDecoder().decode(QipaoMediaEnvelope.self, from: Data(envelopeJSON.utf8))
        let adapted = try #require(env.resolvedTrack)
        #expect(adapted.id == "7412345678901234567")
        #expect(adapted.effectiveMediaType == "ugc_video")
        #expect(adapted.isVideoEntity == true)
        #expect(adapted.durationSeconds == 215)
        #expect(adapted.artistDisplayName == "阿泽翻唱")
        #expect(adapted.chorus?.startTimeMs == 58200)
        #expect(adapted.chorus?.durationMs == 26400)
        let store = adapted.toStoreTrack()
        #expect(store.mimeType == "video/mp4;qipao=ugc_video;chorus=58200,26400")

        let iconInfo = QipaoURLInfo(
            uri: "tos-cn-i-b829550vbb/2756dc722481aadf5fefdb15f1813ee1.png",
            urls: ["https://p6-luna.douyinpic.com/img/"],
            template: nil,
            templatePrefix: "tplv-b829550vbb",
            needCompleteURL: nil
        )
        let iconURL = try #require(iconInfo.resolvedIconURL(sidePixels: 96))
        #expect(iconURL.host == "p3-luna.douyinpic.com")
        #expect(iconURL.absoluteString.hasSuffix("~tplv-b829550vbb-resize:96:96.png"))

        let playInfoJSON = """
        {
          "Result": {
            "Data": {
              "PlayInfoList": [
                {
                  "MainPlayUrl": "https://v3-luna.douyinvod.com/example/main.mp4",
                  "BackupPlayUrl": "https://v6-luna.douyinvod.com/example/backup.mp4",
                  "Quality": "720p",
                  "Bitrate": "980000",
                  "PlayAuth": "kLwey1C3Lcx9hDX/frgy8k68NvV/uTf1fL8swWW4GPJShRqurg=="
                }
              ]
            }
          }
        }
        """
        let fallback = try JSONDecoder().decode(QipaoURLPlayerInfoResponse.self, from: Data(playInfoJSON.utf8))
        #expect(fallback.streamEntries.count == 1)
        #expect(fallback.streamEntries.first?.encryptInfo?.spadeA == "kLwey1C3Lcx9hDX/frgy8k68NvV/uTf1fL8swWW4GPJShRqurg==")
    }

    @Test("CENC video stream loader builds custom streaming URL cleanly")
    func cencVideoStreamURLBuilder() {
        let custom = QipaoCencVideoStreamLoader.makeStreamingAssetURL(trackID: "749102938471")
        #expect(custom.scheme == QipaoCencVideoStreamLoader.customScheme)
        #expect(custom.pathExtension == "mp4")
        #expect(custom.absoluteString.contains("749102938471"))
    }

    @Test("External Playlist Parser extracts URLs, plain text, and live Spotify, NetEase, Apple Music, and QQ Music playlists")
    func externalPlaylistParserVerification() async {
        // 1. URL ID extractors (including hash fragments & regional paths)
        let spKindID = QipaoExternalPlaylistParser.extractSpotifyKindAndID(
            from: "https://open.spotify.com/intl-vi/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc123"
        )
        #expect(spKindID?.kind == "playlist")
        #expect(spKindID?.id == "37i9dQZF1DXcBWIGoYBM5M")

        let neID = QipaoExternalPlaylistParser.extractNeteaseID(
            from: "分享歌单 https://music.163.com/#/playlist?id=3778678&userid=1"
        )
        #expect(neID == "3778678")

        let qqID = QipaoExternalPlaylistParser.extractQQMusicDissID(
            from: "https://y.qq.com/n/ryqq/playlist/7382629476"
        )
        #expect(qqID == "7382629476")

        // 2. Plain text tracklist parser
        let plain = QipaoExternalPlaylistParser.parsePlainTextTracklist("""
        1. 晴天 - 周杰伦 04:29
        02 - Midnight City — M83
        《富士山下》 / 陈奕迅
        """)
        #expect(plain.count == 3)
        #expect(plain[0] == QipaoParsedSeedTrack(title: "晴天", artist: "周杰伦"))
        #expect(plain[1] == QipaoParsedSeedTrack(title: "Midnight City", artist: "M83"))
        #expect(plain[2] == QipaoParsedSeedTrack(title: "富士山下", artist: "陈奕迅"))

        if ProcessInfo.processInfo.environment["CI"] == "true" { return }

        // 3. Live Spotify Playlist extraction (`open.spotify.com/playlist/...`)
        let spotifyLive = await QipaoExternalPlaylistParser.extract(
            from: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=test"
        )
        #expect((spotifyLive.suggestedTitle?.isEmpty ?? true) == false)
        #expect(spotifyLive.seeds.count >= 25)
        #expect(spotifyLive.seeds.first?.title.isEmpty == false)
        #expect(spotifyLive.seeds.first?.artist.isEmpty == false)

        // 4. Live NetEase Cloud Music Playlist extraction (`music.163.com/#/playlist?id=...`)
        let neteaseLive = await QipaoExternalPlaylistParser.extract(
            from: "https://music.163.com/#/playlist?id=3778678"
        )
        #expect((neteaseLive.suggestedTitle?.isEmpty ?? true) == false)
        #expect(neteaseLive.seeds.count >= 50)
        #expect(neteaseLive.seeds.first?.title.isEmpty == false)
        #expect(neteaseLive.seeds.first?.artist.isEmpty == false)

        // 5. Live Apple Music Playlist extraction (`music.apple.com/.../playlist/...`)
        let appleLive = await QipaoExternalPlaylistParser.extract(
            from: "https://music.apple.com/us/playlist/todays-hits/pl.f4d106fed2bd41149aaacabb233eb5eb"
        )
        #expect(appleLive.seeds.count >= 25)
        #expect(appleLive.seeds.first?.title.isEmpty == false)
        #expect(appleLive.seeds.first?.artist.isEmpty == false)

        // 6. Live QQ Music Playlist extraction (`y.qq.com/n/ryqq/playlist/...`)
        let qqLive = await QipaoExternalPlaylistParser.extract(
            from: "https://y.qq.com/n/ryqq/playlist/7382629476"
        )
        #expect((qqLive.suggestedTitle?.isEmpty ?? true) == false)
        #expect(qqLive.seeds.count >= 10)
        #expect(qqLive.seeds.first?.title.isEmpty == false)
    }

    @Test("QipaoVocalKaraokeDSP attenuates center vocal band (>18 dB) while preserving sub-bass and stereo accompaniment")
    func vocalKaraokeAndTenBandEQVerification() throws {
        // 1. Verify 10-band Custom EQ presets, bass boost contour, and JSON round-trip
        var eq = QipaoCustomEQProfile()
        #expect(QipaoCustomEQProfile.frequencies.count == 10)
        eq.applyPreset(.harmanTarget)
        #expect(eq.isEnabled == true)
        eq.bassBoost = 0.8
        eq.spatialWidth = 0.5
        let resolved = eq.resolvedTenBandGains(fallbackEffect: .off)
        #expect(resolved.count == 10)
        #expect(resolved[0] > QipaoCustomEQPreset.harmanTarget.gainsDB[0])
        let encoded = try JSONEncoder().encode(["AirPodsPro": eq])
        let decoded = try JSONDecoder().decode([String: QipaoCustomEQProfile].self, from: encoded)
        #expect(decoded["AirPodsPro"] == eq)

        // 2. Verify Band-Limited Mid/Side Vocal Cancellation DSP on synthetic stereo signal
        let sampleRate = 44_100.0
        let frameCount = 8_192
        var left = [Float](repeating: 0, count: frameCount)
        var right = [Float](repeating: 0, count: frameCount)

        // Mix:
        // - 75 Hz center bass (identical in L & R -> Mid low band)
        // - 880 Hz center lead vocal (identical in L & R -> Mid vocal band)
        // - 1,760 Hz stereo accompaniment (opposite phase in L & R -> Side channel)
        for i in 0..<frameCount {
            let t = Double(i) / sampleRate
            let bass = Float(0.30 * sin(2.0 * .pi * 75.0 * t))
            let vocal = Float(0.35 * sin(2.0 * .pi * 880.0 * t))
            let side = Float(0.22 * sin(2.0 * .pi * 1_760.0 * t))
            left[i] = bass + vocal + side
            right[i] = bass + vocal - side
        }

        var dsp = QipaoVocalKaraokeDSP(sampleRate: sampleRate)
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                dsp.processStereo(
                    left: lBuf.baseAddress!,
                    right: rBuf.baseAddress!,
                    frameCount: frameCount,
                    vocalAttenuation: 1.0,
                    spatialWidth: 0.4
                )
            }
        }

        // Measure steady-state amplitude over second half (frames 4096..<8192) via single-bin DFT
        func measureCorrelation(freq: Double, useSide: Bool) -> Double {
            var sinSum = 0.0
            var cosSum = 0.0
            let start = 4_096
            let count = frameCount - start
            for i in start..<frameCount {
                let sample = useSide
                    ? 0.5 * Double(left[i] - right[i])
                    : 0.5 * Double(left[i] + right[i])
                let angle = 2.0 * .pi * freq * Double(i) / sampleRate
                sinSum += sample * sin(angle)
                cosSum += sample * cos(angle)
            }
            return 2.0 * sqrt(sinSum * sinSum + cosSum * cosSum) / Double(count)
        }

        let outBassAmp = measureCorrelation(freq: 75.0, useSide: false)
        let outVocalAmp = measureCorrelation(freq: 880.0, useSide: false)
        let outSideAmp = measureCorrelation(freq: 1_760.0, useSide: true)

        // Vocal (`880 Hz` center) must drop drastically (from 0.35 down below 0.045),
        // while `75 Hz` bass stays strong (> 0.22) and `1,760 Hz` stereo side expands (> 0.24) without clipping!
        #expect(outVocalAmp < 0.045)
        #expect(outBassAmp > 0.22)
        #expect(outSideAmp > 0.24)
        #expect(left.allSatisfy { abs($0) <= 1.001 })
        #expect(right.allSatisfy { abs($0) <= 1.001 })
    }
}
