import AVFoundation
import Foundation

/// 本地音频容器内嵌的标题与演唱者标签模型
public struct AudioTags: Equatable, Sendable {
    public var title: String
    public var performer: String

    public init(title: String = "", performer: String = "") {
        self.title = title
        self.performer = performer
    }

    /// 判断标题与演唱者标签是否同时为空
    public var isEmpty: Bool { title.isEmpty && performer.isEmpty }

    /// 异步读取本地音频文件的通用元数据标签，不可读时返回空标签
    public static func read(path: String) async -> AudioTags {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let items = try? await asset.load(.commonMetadata) else { return AudioTags() }
        return AudioTags(title: await text(.commonIdentifierTitle, in: items),
                         performer: await text(.commonIdentifierArtist, in: items))
    }

    /// 从通用元数据项列表中读取首个匹配标识符的非空字符串
    private static func text(_ identifier: AVMetadataIdentifier,
                             in items: [AVMetadataItem]) async -> String {
        guard let item = AVMetadataItem.metadataItems(
            from: items, filteredByIdentifier: identifier
        ).first else { return "" }
        return (try? await item.load(.stringValue)) ?? ""
    }
}
