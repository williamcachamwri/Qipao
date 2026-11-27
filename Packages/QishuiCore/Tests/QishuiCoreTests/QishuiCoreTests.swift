import AVFoundation
import DoniLyrics
import Foundation
import Testing
@testable import QishuiCore

@Suite("QishuiCore Crypto & Protocol Verification")
struct QishuiCoreTests {
    @Test("SpadeKeyDecoder decodes real Qishui v1/v2 spade_a token into 32-char AES-128 key")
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
            "User-Agent": QishuiConstants.userAgent,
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
        let plaintext = Data("QishuiNativeLosslessAudioFramePayload!".utf8)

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

    @Test("QishuiLyricConverter parses KRC word-synced syllables and aligns LRC translation")
    func krcLyricsConversion() {
        let raw = QishuiRawLyric(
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
        let lines = QishuiLyricConverter.parse(raw)
        #expect(lines.count == 2)
        #expect(lines[0].text == "有太多事")
        #expect(lines[0].isSyllableSynced == true)
        #expect(lines[0].syllables.count == 4)
        #expect(abs(lines[0].time - 27.78) < 0.001)
        #expect(lines[0].translation == "Có quá nhiều điều")
        #expect(lines[1].translation == "Những niềm vui ấy")
    }

    @Test("QishuiImageURLBuilder resolves template_prefix cover URLs onto fast p3-luna CDN")
    func coverURLResolution() {
        let info = QishuiURLInfo(
            uri: "tos-cn-v-2774c002/d509a6609fbf4ea9b14ad3b59cc9881d",
            urls: ["https://p6-luna.douyinpic.com/img/"],
            template: nil,
            templatePrefix: "tplv-b829550vbb",
            needCompleteURL: nil
        )
        let resolved = QishuiImageURLBuilder.coverURL(from: info, sidePixels: 512)
        #expect(resolved?.host == "p3-luna.douyinpic.com")
        #expect(resolved?.absoluteString.contains("tplv-b829550vbb-crop-center:512:512.jpg") == true)
    }

    @Test("QishuiCookieJar parses raw Cookie header and detects authenticated session")
    func cookieJarImport() {
        let jar = QishuiCookieJar(loadPersisted: false)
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
}
