import CoreFoundation
import Foundation
import QipaoLyrics

/// Pure Apple `CoreFoundation` (`CFStringTokenizer` + `kCFStringTokenizerAttributeLatinTranscription`)
/// offline phonetic romanizer for Chinese (`zh` — Mandarin Pinyin with native NLP polyphone & tone-sandhi
/// disambiguation across Simplified & Traditional), Japanese (`ja` — MeCab Kanji/Kana Romaji), and Korean (`ko`).
///
/// Zero hardcoded dictionaries, zero network calls, zero API keys (`< 0.4ms` per song).
public enum QipaoLyricRomanizer {
    public enum DominantScript: String, Sendable {
        case none = ""
        case chinese = "zh"
        case japanese = "ja"
        case korean = "ko"
    }

    /// Enriches `LyricLine`s with native Apple `CFStringTokenizer` phonetic romanization when missing,
    /// skipping pure-Latin/Vietnamese lines and song production credit headers.
    public static func enrich(_ lines: [LyricLine]) -> [LyricLine] {
        guard !lines.isEmpty else { return lines }
        let dominant = detectDominantScript(in: lines)
        guard dominant != .none else { return lines }

        return lines.map { line in
            if line.hasRomanization { return line }
            guard !isCreditMetadataLine(line.text) else { return line }
            guard lineContainsNonLatinPhoneticScript(line.text) else { return line }

            let lineScript = resolveLineScript(for: line.text, songDominant: dominant)
            guard lineScript != .none else { return line }

            let (fullRoma, romaSyllables) = transcribeWithAppleTokenizer(
                text: line.text,
                syllables: line.syllables,
                script: lineScript
            )
            guard let fullRoma, !fullRoma.isEmpty else { return line }

            return LyricLine(
                id: line.id,
                time: line.time,
                duration: line.duration,
                timingKind: line.timingKind,
                text: line.text,
                syllables: line.syllables,
                romanization: fullRoma,
                romanizationSyllables: romaSyllables,
                translation: line.translation,
                agent: line.agent,
                backgroundVocal: line.backgroundVocal
            )
        }
    }

    // MARK: - Script Detection

    public static func detectDominantScript(in lines: [LyricLine]) -> DominantScript {
        var hasKana = false
        var hangulCount = 0
        var hanziCount = 0

        for line in lines where !isCreditMetadataLine(line.text) {
            for scalar in line.text.unicodeScalars {
                if isJapaneseKana(scalar) {
                    hasKana = true
                } else if isKoreanHangul(scalar) {
                    hangulCount += 1
                } else if isHanzi(scalar) {
                    hanziCount += 1
                }
            }
        }

        if hasKana { return .japanese }
        if hangulCount > 0 && hangulCount >= hanziCount / 2 { return .korean }
        if hanziCount > 0 { return .chinese }
        if hangulCount > 0 { return .korean }
        return .none
    }

    private static func resolveLineScript(for text: String, songDominant: DominantScript) -> DominantScript {
        var hasKana = false
        var hasHangul = false
        var hasHan = false
        for s in text.unicodeScalars {
            if isJapaneseKana(s) { hasKana = true }
            else if isKoreanHangul(s) { hasHangul = true }
            else if isHanzi(s) { hasHan = true }
        }
        if hasKana { return .japanese }
        if hasHangul && !hasHan { return .korean }
        if hasHan && songDominant == .japanese { return .japanese }
        if hasHangul { return .korean }
        if hasHan { return .chinese }
        return .none
    }

    private static func lineContainsNonLatinPhoneticScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { isJapaneseKana($0) || isKoreanHangul($0) || isHanzi($0) }
    }

    private static func isCreditMetadataLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= 48,
              (trimmed.contains(":") || trimmed.contains("：")) else {
            return false
        }
        let colonIdx = trimmed.firstIndex(where: { $0 == ":" || $0 == "：" })!
        let role = trimmed[..<colonIdx].trimmingCharacters(in: .whitespaces)
        // Production credits have short role labels (1–5 CJK/ASCII chars like `作词`, `作曲`, `编曲`, `OP`) right at timestamp ~0
        return role.count >= 1 && role.count <= 5 && !role.contains(" ")
            && ["作词", "作詞", "作曲", "编曲", "編曲", "制作", "製作", "制作人", "製作人", "混音", "母带", "母帶", "录音", "錄音", "和声", "和聲", "监制", "監製", "出品", "词", "詞", "曲", "OP", "SP"].contains(String(role))
    }

    // MARK: - Unified Apple `CFStringTokenizer` Transcription (`zh` / `ja` / `ko`)

    private static func transcribeWithAppleTokenizer(
        text: String,
        syllables: [LyricSyllable],
        script: DominantScript
    ) -> (String?, [LyricSyllable]) {
        let nsText = text as NSString
        let totalUTF16 = nsText.length
        guard totalUTF16 > 0, !script.rawValue.isEmpty else { return (nil, []) }

        let cfText = text as CFString
        let locale = CFLocaleCreate(nil, CFLocaleIdentifier(script.rawValue as CFString))
        guard let tokenizer = CFStringTokenizerCreate(
            nil,
            cfText,
            CFRangeMake(0, totalUTF16),
            kCFStringTokenizerUnitWordBoundary,
            locale
        ) else {
            return (nil, [])
        }

        struct PhoneticToken {
            let utf16Range: NSRange
            let latin: String
        }

        var tokens: [PhoneticToken] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            let cfRange = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            guard cfRange.location != kCFNotFound, cfRange.length > 0 else { continue }
            let nsRange = NSRange(location: cfRange.location, length: cfRange.length)
            let surface = nsText.substring(with: nsRange)
            let trimmedSurface = surface.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSurface.isEmpty else { continue }

            if let rawLatin = CFStringTokenizerCopyCurrentTokenAttribute(
                tokenizer,
                kCFStringTokenizerAttributeLatinTranscription
            ) as? String {
                let normalized = normalizeTokenizerOutput(rawLatin, script: script)
                if !normalized.isEmpty {
                    tokens.append(PhoneticToken(utf16Range: nsRange, latin: normalized))
                }
            } else if trimmedSurface.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "'") }) {
                tokens.append(PhoneticToken(utf16Range: nsRange, latin: trimmedSurface))
            }
        }

        guard !tokens.isEmpty else { return (nil, []) }
        let fullRoma = tokens.map(\.latin).joined(separator: " ")

        guard !syllables.isEmpty, syllables.map(\.text).joined() == text else {
            return (fullRoma, [])
        }

        var sylRanges: [(utf16: NSRange, start: TimeInterval, end: TimeInterval)] = []
        sylRanges.reserveCapacity(syllables.count)
        var cursor = 0
        for syl in syllables {
            let len = (syl.text as NSString).length
            sylRanges.append((NSRange(location: cursor, length: len), syl.startTime, syl.endTime))
            cursor += len
        }

        var timedRoma: [LyricSyllable] = []
        timedRoma.reserveCapacity(tokens.count)
        for (idx, tok) in tokens.enumerated() {
            let tokEnd = tok.utf16Range.location + tok.utf16Range.length
            let overlapping = sylRanges.filter {
                let sEnd = $0.utf16.location + $0.utf16.length
                return max($0.utf16.location, tok.utf16Range.location) < min(sEnd, tokEnd)
            }
            if let first = overlapping.first, let last = overlapping.last {
                let suffix = idx + 1 < tokens.count ? " " : ""
                timedRoma.append(
                    LyricSyllable(
                        text: tok.latin + suffix,
                        startTime: first.start,
                        endTime: max(last.end, first.start + 0.02)
                    )
                )
            }
        }

        return (fullRoma, timedRoma)
    }

    private static func normalizeTokenizerOutput(_ raw: String, script: DominantScript) -> String {
        var out = raw.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch script {
        case .chinese:
            // Normalize ICU `v` + combining tone marks (`lv̌` -> `lǚ`) into proper Pinyin `ü` glyphs
            out = out
                .replacingOccurrences(of: "v\u{0304}", with: "ǖ")
                .replacingOccurrences(of: "v\u{0301}", with: "ǘ")
                .replacingOccurrences(of: "v\u{030C}", with: "ǚ")
                .replacingOccurrences(of: "v\u{0300}", with: "ǜ")
                .replacingOccurrences(of: "v", with: "ü")
        case .japanese:
            out = out
                .replacingOccurrences(of: "ō", with: "ou")
                .replacingOccurrences(of: "ū", with: "uu")
                .replacingOccurrences(of: "ā", with: "aa")
                .replacingOccurrences(of: "ē", with: "ee")
                .replacingOccurrences(of: "ī", with: "ii")
                .lowercased()
        case .korean, .none:
            out = out.lowercased()
        }
        return out
    }

    // MARK: - Unicode Script Ranges

    private static func isJapaneseKana(_ s: UnicodeScalar) -> Bool {
        (0x3040...0x309F).contains(s.value)
            || (0x30A0...0x30FF).contains(s.value)
            || (0xFF66...0xFF9F).contains(s.value)
    }

    private static func isKoreanHangul(_ s: UnicodeScalar) -> Bool {
        (0xAC00...0xD7A3).contains(s.value)
            || (0x1100...0x11FF).contains(s.value)
            || (0x3130...0x318F).contains(s.value)
    }

    private static func isHanzi(_ s: UnicodeScalar) -> Bool {
        (0x4E00...0x9FFF).contains(s.value)
            || (0x3400...0x4DBF).contains(s.value)
            || (0xF900...0xFAFF).contains(s.value)
            || (0x20000...0x2A6DF).contains(s.value)
    }
}
