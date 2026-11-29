import QipaoLyrics
import Foundation

/// Converts Qipao KRC word-synced karaoke (`[startMs,durMs]<offMs,durMs,0>word`) and LRC (`[mm:ss.xx]`)
/// lyrics + optional translations directly into `QipaoLyrics.LyricLine` models for Apple Music-grade rendering.
public enum QipaoLyricConverter {
    public static func parse(_ raw: QipaoRawLyric?) -> [LyricLine] {
        guard let raw, let content = raw.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            return []
        }

        let translationLines = pickTranslationMap(from: raw.translations)

        // Detect KRC / QRC `[startMs,durationMs]` format
        if content.contains("<"), content.range(of: #"\[\d+,\d+\]"#, options: .regularExpression) != nil {
            let parsed = parseKRCLines(content, translations: translationLines)
            if !parsed.isEmpty {
                return QipaoLyricRomanizer.enrich(parsed)
            }
        }

        return QipaoLyricRomanizer.enrich(parseLRCLines(content, translations: translationLines))
    }

    // MARK: - KRC Word-Synced Parser (`[27780,2160]<0,120,0>有<300,390,0>太...`)

    private static func extractOffsetMs(from text: String) -> Double {
        guard let regex = try? NSRegularExpression(
            pattern: #"\[offset:\s*([+-]?\d+)\s*\]"#,
            options: [.caseInsensitive]
        ) else {
            return 0
        }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 1024))),
              match.numberOfRanges >= 2 else {
            return 0
        }
        return Double(ns.substring(with: match.range(at: 1))) ?? 0
    }

    private static func parseKRCLines(_ text: String, translations: [(time: TimeInterval, text: String)]) -> [LyricLine] {
        var result: [LyricLine] = []
        let offsetMs = extractOffsetMs(from: text)
        let rawLines = text.components(separatedBy: .newlines)

        for rawLine in rawLines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix("["),
                  let closeBracket = line.firstIndex(of: "]") else {
                continue
            }
            let header = line[line.index(after: line.startIndex)..<closeBracket]
            let parts = header.split(separator: ",")
            guard parts.count >= 2,
                  let lineStartMs = Double(parts[0]),
                  let lineDurMs = Double(parts[1]) else {
                continue
            }

            let lineStartSec = max(0, (lineStartMs - offsetMs) / 1000.0)
            let lineDurSec = max(lineDurMs / 1000.0, 0.05)
            let body = String(line[line.index(after: closeBracket)...])

            let syllables = parseKRCSyllables(body, lineStart: lineStartSec)
            let plainText: String
            if !syllables.isEmpty {
                plainText = syllables.map(\.text).joined()
            } else {
                plainText = body.replacingOccurrences(of: #"<\d+,\d+,\d+>"#, with: "", options: .regularExpression)
            }

            let trimmedText = plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedText.isEmpty else { continue }

            let matchedTranslation = nearestTranslation(to: lineStartSec, in: translations)

            result.append(
                LyricLine(
                    time: lineStartSec,
                    duration: lineDurSec,
                    timingKind: .precise,
                    text: trimmedText,
                    syllables: syllables,
                    translation: matchedTranslation
                )
            )
        }

        return result.sorted { $0.time < $1.time }
    }

    private static func parseKRCSyllables(_ body: String, lineStart: TimeInterval) -> [LyricSyllable] {
        // Pattern: `<offsetMs,durationMs,unknown>token`
        guard let regex = try? NSRegularExpression(pattern: #"<(\d+),(\d+),[^>]*>([^<]*)"#) else {
            return []
        }
        let nsBody = body as NSString
        let matches = regex.matches(in: body, range: NSRange(location: 0, length: nsBody.length))
        guard !matches.isEmpty else { return [] }

        var syllables: [LyricSyllable] = []
        syllables.reserveCapacity(matches.count)

        for (idx, match) in matches.enumerated() {
            guard match.numberOfRanges >= 4 else { continue }
            let offStr = nsBody.substring(with: match.range(at: 1))
            let durStr = nsBody.substring(with: match.range(at: 2))
            var word = nsBody.substring(with: match.range(at: 3))
            guard let offMs = Double(offStr), let durMs = Double(durStr), !word.isEmpty else {
                continue
            }
            // Add trailing space between Latin words when adjacent tokens are ASCII letters without spaces
            if idx + 1 < matches.count,
               let lastScalar = word.unicodeScalars.last,
               lastScalar.isASCII, CharacterSet.alphanumerics.contains(lastScalar) {
                let nextWord = nsBody.substring(with: matches[idx + 1].range(at: 3))
                if let firstNext = nextWord.unicodeScalars.first,
                   firstNext.isASCII, CharacterSet.alphanumerics.contains(firstNext) {
                    word += " "
                }
            }

            let start = lineStart + (offMs / 1000.0)
            let end = start + max(durMs / 1000.0, 0.02)
            syllables.append(LyricSyllable(text: word, startTime: start, endTime: end))
        }
        return syllables
    }

    // MARK: - LRC Line-Synced Parser (`[01:23.45]Line` or `[27780,2160]Line`)

    private static func parseLRCLines(_ text: String, translations: [(time: TimeInterval, text: String)]) -> [LyricLine] {
        let parsedStamps = parseTimestampedText(text)
        guard !parsedStamps.isEmpty else {
            // Plain unsynced lines
            let plainLines = text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return plainLines.enumerated().map { idx, str in
                LyricLine(
                    time: Double(idx) * 3.5,
                    duration: 3.5,
                    timingKind: .lineSynchronized,
                    text: str
                )
            }
        }

        var lines: [LyricLine] = []
        lines.reserveCapacity(parsedStamps.count)
        for idx in parsedStamps.indices {
            let current = parsedStamps[idx]
            let nextTime = idx + 1 < parsedStamps.count ? parsedStamps[idx + 1].time : (current.time + 4.0)
            let dur = max(nextTime - current.time, 0.25)
            let trans = nearestTranslation(to: current.time, in: translations)
            lines.append(
                LyricLine(
                    time: current.time,
                    duration: dur,
                    timingKind: .lineSynchronized,
                    text: current.text,
                    translation: trans
                )
            )
        }
        return lines
    }

    private static func pickTranslationMap(from map: [String: String]?) -> [(time: TimeInterval, text: String)] {
        guard let map, !map.isEmpty else { return [] }
        let preferredKeys = ["vi", "vi-VN", "en", "en-US", "zh-Hans-CN", "zh-Hans", "zh"]
        let chosenRaw = preferredKeys.compactMap { map[$0] }.first ?? map.values.first
        guard let chosenRaw else { return [] }
        return parseTimestampedText(chosenRaw)
    }

    private static func nearestTranslation(
        to time: TimeInterval,
        in list: [(time: TimeInterval, text: String)]
    ) -> String? {
        guard !list.isEmpty else { return nil }
        var best: (dist: TimeInterval, text: String)?
        for item in list {
            let d = abs(item.time - time)
            if d <= 0.85 {
                if best == nil || d < best!.dist {
                    best = (d, item.text)
                }
            }
        }
        return best?.text
    }

    private static func parseTimestampedText(_ raw: String) -> [(time: TimeInterval, text: String)] {
        guard let lrcRegex = try? NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\](.*)"#),
              let msRegex = try? NSRegularExpression(pattern: #"\[(\d+),(\d+)\](.*)"#) else {
            return []
        }

        let offsetSec = extractOffsetMs(from: raw) / 1000.0
        var entries: [(time: TimeInterval, text: String)] = []
        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)

            if let match = lrcRegex.firstMatch(in: line, range: range) {
                let mins = Double(ns.substring(with: match.range(at: 1))) ?? 0
                let secs = Double(ns.substring(with: match.range(at: 2))) ?? 0
                var frac = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = ns.substring(with: match.range(at: 3))
                    let denom = pow(10.0, Double(fracStr.count))
                    frac = (Double(fracStr) ?? 0) / denom
                }
                let content = ns.substring(with: match.range(at: 4))
                    .replacingOccurrences(of: #"<\d+,\d+,\d+>"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !content.isEmpty {
                    entries.append((max(0, mins * 60.0 + secs + frac - offsetSec), content))
                }
            } else if let match = msRegex.firstMatch(in: line, range: range) {
                let startMs = Double(ns.substring(with: match.range(at: 1))) ?? 0
                let content = ns.substring(with: match.range(at: 3))
                    .replacingOccurrences(of: #"<\d+,\d+,\d+>"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !content.isEmpty {
                    entries.append((max(0, startMs / 1000.0 - offsetSec), content))
                }
            }
        }
        return entries.sorted { $0.time < $1.time }
    }
}
