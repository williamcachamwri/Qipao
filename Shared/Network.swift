import Foundation
import Network
import SwiftUI

// 基于系统路径监视器的实时网络连通性观察器
@MainActor
final class Network: ObservableObject {
    static let shared = Network()

    // 当前系统网络可达状态，启动时默认在线以避免误停播放
    @Published private(set) var isOnline = true

    private let monitor = NWPathMonitor()
    private var started = false

    private init() {}

    func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in
                guard Network.shared.isOnline != online else { return }
                Network.shared.isOnline = online
                print("network \(online ? "up" : "down")")
            }
        }
        monitor.start(queue: DispatchQueue(label: "local.qipao.network"))
    }
}
