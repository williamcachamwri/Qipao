import Foundation

// 持久化的播放队列、当前索引、进度与循环模式快照
struct PlaybackSnapshot: Codable, Equatable, Sendable {
    // 按当前实际播放顺序排列的曲目唯一标识数组
    var queue: [String]
    // 关闭随机播放后用于恢复原始顺序的曲目唯一标识数组
    var source: [String]
    // 当前播放曲目在队列中的下标
    var currentIndex: Int
    // 当前曲目已播放秒数进度
    var progress: TimeInterval
    var isShuffled: Bool
    var repeatMode: Player.RepeatMode
    var volume: Float
}

// 将播放队列状态读写至用户默认配置存储的轻量级工具
enum PlaybackPersistence {
    private static let key = "player.playbackSnapshot"
    private static let queue = DispatchQueue(label: "local.qipao.playbackPersistence", qos: .utility)

    static func save(_ snapshot: PlaybackSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    // 后台串行编码并写入快照，避免切歌、拖拽或定时持久化阻塞主线程
    static func saveAsync(_ snapshot: PlaybackSnapshot) {
        queue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func load() -> PlaybackSnapshot? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PlaybackSnapshot.self, from: data)
    }

    static func clear() {
        queue.async {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}
