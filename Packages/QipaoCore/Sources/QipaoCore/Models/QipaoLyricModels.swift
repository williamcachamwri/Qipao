import Foundation

/// 曲目详情接口返回的原始歌词与多语种译文载荷模型
public struct QipaoRawLyric: Codable, Equatable, Sendable {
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
