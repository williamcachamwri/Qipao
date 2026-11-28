import QipaoLyrics
import Foundation
import Testing
@testable import QipaoCore

@Suite("Qipao Lyric Edge Cases")
struct QipaoLyricEdgeCaseTests {
    @Test("Inserts ASCII word spacing between adjacent Latin KRC tokens")
    func latinTokenSpacing() {
        let raw = QipaoRawLyric(
            content: "[35370,1969]<0,180,0>要<1092,321,0>MAKE<1413,556,0>MONEY",
            type: "krc",
            translations: nil,
            isPureMusic: false
        )
        let lines = QipaoLyricConverter.parse(raw)
        #expect(lines.count == 1)
        #expect(lines[0].text == "要MAKE MONEY")
        #expect(lines[0].syllables.count == 3)
    }

    @Test("Parses plain LRC timestamps when KRC angle tags are absent")
    func standardLRCParsing() {
        let raw = QipaoRawLyric(
            content: "[00:12.50]First line\n[00:16.00]Second line",
            type: "lrc",
            translations: nil,
            isPureMusic: false
        )
        let lines = QipaoLyricConverter.parse(raw)
        #expect(lines.count == 2)
        #expect(lines[0].timingKind == .lineSynchronized)
        #expect(abs(lines[0].time - 12.5) < 0.01)
    }
}
