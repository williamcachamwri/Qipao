import Foundation

/// Raw lyric payload returned inside `GetTrackV2` (`lyric.content`, `lyric.type`, `lyric.translations`).
public struct QishuiRawLyric: Codable, Equatable, Sendable {
    public var content: String?
    public var type: String?
    public var translations: [String: String]?
    public var isPureMusic: Bool?

    enum CodingKeys: String, CodingKey {
        case content
        case type
        case translations
        case isPureMusic = "is_pure_music"
    }
}
