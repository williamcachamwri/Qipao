import Foundation
import QipaoLyrics
import Testing
@testable import QipaoCore

@Suite("Native Apple CFStringTokenizer Phonetic Lyric Romanizer")
struct QipaoLyricRomanizerTests {
    @Test("Disambiguates Mandarin polyphones and tone sandhi across Simplified & Traditional via CFStringTokenizer")
    func chinesePolyphoneAndKrcSyllables() {
        let krcRaw = QipaoRawLyric(
            content: """
            [0,1000]<0,500,0>作词<500,500,0> : 方文山
            [1200,2400]<0,300,0>音<300,300,0>乐<600,300,0>快<900,300,0>乐<1200,300,0>重<1500,300,0>逢<1800,300,0>归<2100,300,0>还
            [4000,1800]<0,400,0>長<400,400,0>大<800,500,0>銀<1300,500,0>行
            """,
            translations: nil,
            isPureMusic: false
        )
        let lines = QipaoLyricConverter.parse(krcRaw)
        #expect(lines.count == 3)
        // Credit header must not receive noisy ruby annotations
        #expect(lines[0].romanization == nil)

        // Polyphones: 音乐(yīnyuè) vs 快乐(kuàilè), 重逢(chóngféng), 归还(guīhuán)
        let roma1 = lines[1].romanization ?? ""
        #expect(roma1.contains("yīnyuè"))
        #expect(roma1.contains("kuàilè"))
        #expect(roma1.contains("chóngféng"))
        #expect(roma1.contains("guīhuán"))
        #expect(!lines[1].romanizationSyllables.isEmpty)

        // Traditional Chinese: 長大(zhǎngdà) + 銀行(yínháng)
        let roma2 = lines[2].romanization ?? ""
        #expect(roma2.contains("zhǎngdà"))
        #expect(roma2.contains("yínháng"))
    }

    @Test("Transcribes Japanese Kanji + pure-Kanji lines inside a Japanese song with MeCab Romaji instead of Pinyin")
    func japaneseKanjiAndKanaRomaji() {
        let input = [
            LyricLine(time: 1.0, duration: 2.0, text: "夜に駆ける"),
            LyricLine(time: 3.0, duration: 2.5, text: "明日世界が終わるなら"),
            LyricLine(time: 6.0, duration: 2.0, text: "未来世界") // Pure Kanji line inside a J-Pop song!
        ]
        let enriched = QipaoLyricRomanizer.enrich(input)
        #expect(enriched[0].romanization?.contains("yoru") == true)
        #expect(enriched[0].romanization?.contains("kakeru") == true)
        #expect(enriched[1].romanization?.contains("sekai") == true)
        // Must use Japanese Romaji ("mirai" / "sekai"), never Mandarin Pinyin ("wèilái")
        #expect(enriched[2].romanization?.contains("sekai") == true)
    }

    @Test("Leaves pure Latin and Vietnamese lyrics clean without duplicate annotations")
    func skipsPureLatinAndVietnamese() {
        let input = [
            LyricLine(time: 0.0, duration: 2.0, text: "Em của ngày hôm qua"),
            LyricLine(time: 2.0, duration: 2.0, text: "Hello from the other side")
        ]
        let enriched = QipaoLyricRomanizer.enrich(input)
        #expect(enriched[0].romanization == nil)
        #expect(enriched[1].romanization == nil)
    }
}
