import AVFoundation
import Foundation

/// 流式音频资源加载器向播放器报告的显式传输错误枚举
public enum AudioStreamError: Error, Equatable, Sendable {
    /// 服务端文件总长度未知，无法提供字节区间流服务
    case lengthUnknown
    /// 请求的字节区间超时未到达导致流读取停滞
    case stalled
    /// 底层传输层确认目标文件已失效或永久不可用
    case unavailable
}

/// 按字节区间异步读取局部音频数据并响应按需拉取调度的字节源协议
public protocol AudioByteProviding: Sendable {
    /// 返回媒体文件的精确总字节数，未知时返回空值
    func totalBytes() async -> Int64?

    /// 从指定偏移读取当前已就绪的连续字节数据
    func read(at offset: Int64, count: Int) async -> Data?

    /// 通知底层传输层将下载窗口移动至当前急需的字节区间
    func want(_ range: AudioByteRange) async
}

/// 按字节区间分块向系统播放器流式供给音频数据的资源加载代理
public final class AudioStreamLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    /// 单次向播放器回调供给的最大分块字节数（二百五十六千字节）
    public static let chunkBytes = 256 * 1024

    /// 等待底层网络分片到达时的轮询间隔纳秒数
    static let pollNanoseconds: UInt64 = 60_000_000

    /// 判定流读取超时停滞前允许的最大空轮询次数
    public static let maximumIdlePasses = 500

    /// 当前加载器实例允许的最大空等待轮次
    private let stallPasses: Int

    /// 告知系统播放器的容器统一类型标识字符串
    private let contentType: String?

    private let source: any AudioByteProviding
    private let queue = DispatchQueue(label: "local.qipao.audio.stream-loader", attributes: .concurrent)

    /// 线程安全跟踪单个进行中资源加载请求与取消状态的内部句柄
    private final class Open: @unchecked Sendable {
        let request: AVAssetResourceLoadingRequest
        private let lock = NSLock()
        private var _cancelled = false

        init(_ request: AVAssetResourceLoadingRequest) { self.request = request }

        var cancelled: Bool { lock.withLock { _cancelled } }
        func cancel() { lock.withLock { _cancelled = true } }
    }

    private var open: [ObjectIdentifier: Open] = [:]

    /// 最近一次放弃字节区间请求时记录的错误原因
    public private(set) var lastError: AudioStreamError?
    private let errorLock = NSLock()

    /// 字节区间请求失败瞬间立即通知上层播放器的错误回调
    public var onFailure: (@Sendable (AudioStreamError) -> Void)?

    /// 使用字节供给源、自定义协议地址与超时轮次初始化流式加载器
    public init(source: any AudioByteProviding, url: URL,
                stallPasses: Int = AudioStreamLoader.maximumIdlePasses) {
        self.source = source
        self.contentType = AudioContentType.uti(forExtension: url.pathExtension)
        self.stallPasses = max(1, stallPasses)
        super.init()
    }

    /// 构造携带曲目稳定唯一标识与容器扩展名的自定义流式播放地址
    public static func url(for key: String, fileType: String) -> URL {
        let name = fileType.isEmpty ? "audio" : "audio.\(fileType)"
        var components = URLComponents()
        components.scheme = "qipao-audio"
        components.host = "song"
        components.path = "/\(name)"
        components.queryItems = [.init(name: "key", value: key)]
        return components.url!
    }

    public func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                               shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest)
    -> Bool {
        let held = Open(loadingRequest)
        queue.sync(flags: .barrier) { open[ObjectIdentifier(loadingRequest)] = held }
        Task { await serve(held) }
        return true
    }

    public func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                               didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        queue.sync(flags: .barrier) {
            guard let held = open.removeValue(forKey: ObjectIdentifier(loadingRequest)) else { return }
            held.cancel()
        }
    }

    public func stop() {
        queue.sync(flags: .barrier) {
            for held in open.values { held.cancel() }
            open.removeAll()
        }
    }

    // MARK: - 字节区间流式响应调度

    private func serve(_ held: Open) async {
        let request = held.request
        if let info = request.contentInformationRequest {
            // 声明精确文件总长并开启字节区间随机访问支持以启用进度条自由拖拽
            info.isByteRangeAccessSupported = true
            info.contentType = contentType
            if let total = await source.totalBytes() {
                info.contentLength = total
            } else {
                finish(held, with: .lengthUnknown)
                return
            }
        }
        guard let data = request.dataRequest else {
            request.finishLoading()
            drop(held)
            return
        }
        await serve(data, for: held)
    }

    private func serve(_ data: AVAssetResourceLoadingDataRequest, for held: Open) async {
        // 按空轮询次数而非固定秒数判定停滞，兼顾弱网慢速传输与死链快速失败
        var idle = 0
        while !held.cancelled {
            let offset = data.currentOffset
            // 严格按播放器当前请求的剩余长度切片返回，绝不越界多投喂字节
            let asked = Int64(data.requestedLength)
            let remaining = asked > 0 ? asked - (offset - Int64(data.requestedOffset)) : Int64(Self.chunkBytes)
            let count = max(1, min(Self.chunkBytes, Int(min(remaining, Int64(Self.chunkBytes)))))
            guard let got = await source.read(at: offset, count: count) else {
                finish(held, with: .unavailable)
                return
            }
            if !got.isEmpty {
                idle = 0
                data.respond(with: got)
                if isSatisfied(data, by: offset + Int64(got.count)) {
                    if !held.cancelled { held.request.finishLoading() }
                    drop(held)
                    return
                }
                continue
            }
            // 当前偏移尚无就绪字节时通知传输层优先拉取该播放点窗口并继续轮询
            await source.want(AudioByteRange(offset: offset, count: Int64(Self.chunkBytes * 4)))
            idle += 1
            if idle >= stallPasses {
                finish(held, with: .stalled)
                return
            }
            try? await Task.sleep(nanoseconds: Self.pollNanoseconds)
        }
        drop(held)
    }

    /// 判断当前数据请求所需的全部字节是否均已完整投喂完毕
    private func isSatisfied(_ data: AVAssetResourceLoadingDataRequest, by end: Int64) -> Bool {
        let asked = Int64(data.requestedLength)
        if asked > 0 { return end >= Int64(data.requestedOffset) + asked }
        return false
    }

    private func finish(_ held: Open, with error: AudioStreamError) {
        let first = errorLock.withLock { () -> Bool in
            let wasEmpty = lastError == nil
            lastError = error
            return wasEmpty
        }
        if first { onFailure?(error) }
        if !held.cancelled { held.request.finishLoading(with: error) }
        drop(held)
    }

    private func drop(_ held: Open) {
        queue.sync(flags: .barrier) {
            open[ObjectIdentifier(held.request)] = nil
        }
    }
}
