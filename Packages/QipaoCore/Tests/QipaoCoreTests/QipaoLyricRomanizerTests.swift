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
        // 验证曲首作词作曲演职员行不会生成多余注音
        #expect(lines[0].romanization == nil)

        // 验证多音字在不同词组语境下的拼音声调准确性
        let roma1Compact = (lines[1].romanization ?? "").replacingOccurrences(of: " ", with: "")
        #expect(roma1Compact.contains("yīnyuè"))
        #expect(roma1Compact.contains("kuàilè"))
        #expect(roma1Compact.contains("chóngféng"))
        #expect(roma1Compact.contains("guīhuán"))
        #expect(!lines[1].romanizationSyllables.isEmpty)

        // 验证繁体中文多音字词组的拼音转换结果
        let roma2Compact = (lines[2].romanization ?? "").replacingOccurrences(of: " ", with: "")
        #expect(roma2Compact.contains("zhǎngdà"))
        #expect(roma2Compact.contains("yínháng"))
    }

    @Test("Transcribes Japanese Kanji + pure-Kanji lines inside a Japanese song with MeCab Romaji instead of Pinyin")
    func japaneseKanjiAndKanaRomaji() {
        let input = [
            LyricLine(time: 1.0, duration: 2.0, text: "夜に駆ける"),
            LyricLine(time: 3.0, duration: 2.5, text: "明日世界が終わるなら"),
            LyricLine(time: 6.0, duration: 2.0, text: "未来世界") // 日语流行歌曲中的纯汉字歌词行样本
        ]
        let enriched = QipaoLyricRomanizer.enrich(input)
        let j0 = (enriched[0].romanization ?? "").replacingOccurrences(of: " ", with: "")
        let j1 = (enriched[1].romanization ?? "").replacingOccurrences(of: " ", with: "")
        let j2 = (enriched[2].romanization ?? "").replacingOccurrences(of: " ", with: "")
        #expect(j0.contains("yoru"))
        #expect(j0.contains("kakeru"))
        #expect(j1.contains("sekai"))
        // 验证日语语境下纯汉字行输出日语罗马音而非汉语拼音
        #expect(j2.contains("sekai"))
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
