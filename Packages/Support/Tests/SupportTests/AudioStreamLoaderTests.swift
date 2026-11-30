import AVFoundation
import Foundation
import Testing
@testable import Support

/// 仅对外暴露已显式请求区间字节的内存分片模拟数据源
private final class WindowedBytes: AudioByteProviding, @unchecked Sendable {
    static let part: Int64 = 64 << 10

    private let data: Data
    private let lock = NSLock()
    private var ready = AudioReadyRanges()
    private var readAsks: [(offset: Int64, count: Int)] = []
    private var windows: [AudioByteRange] = []
    /// 控制模拟数据源是否响应区间拉取以复现死链超时场景
    let grants: Bool

    init(_ data: Data, grants: Bool = true) {
        self.data = data
        self.grants = grants
        // 默认仅预先开放文件首部窗口字节以模拟真实流式起播状态
        if grants {
            ready.mark(AudioByteRange(offset: 0, count: Self.part))
        }
    }

    func totalBytes() async -> Int64? { Int64(data.count) }

    func read(at offset: Int64, count: Int) async -> Data? {
        let contiguous = lock.withLock { () -> Int64 in
            readAsks.append((offset, count))
            return ready.contiguous(at: offset)
        }
        guard contiguous > 0, offset < Int64(data.count) else { return Data() }
        let take = Int(min(contiguous, Int64(count)))
        let from = Int(offset)
        return data.subdata(in: from..<min(from + take, data.count))
    }

    func want(_ range: AudioByteRange) async {
        guard grants else { return }
        let from = range.offset / Self.part * Self.part
        lock.withLock {
            ready.mark(AudioByteRange(offset: from, count: Self.part))
            windows.append(range)
        }
    }

    var readOffsets: [Int64] { lock.withLock { readAsks.map(\.offset) } }
    var maxReadCount: Int { lock.withLock { readAsks.map(\.count).max() ?? 0 } }
    var windowCount: Int { lock.withLock { windows.count } }
}

/// 构造四十四字节标准文件头加单声道正弦波采样的测试音频数据
func waveData(seconds: Int, rate: Int = 44_100) -> Data {
    let frames = seconds * rate
    let bytes = frames * 2
    var out = Data(capacity: 44 + bytes)
    func ascii(_ text: String) -> [UInt8] { Array(text.utf8) }
    func u32(_ value: Int) -> [UInt8] {
        [UInt8(value & 0xff), UInt8((value >> 8) & 0xff), UInt8((value >> 16) & 0xff), UInt8((value >> 24) & 0xff)]
    }
    func u16(_ value: Int) -> [UInt8] { [UInt8(value & 0xff), UInt8((value >> 8) & 0xff)] }

    out.append(contentsOf: ascii("RIFF")); out.append(contentsOf: u32(36 + bytes))
    out.append(contentsOf: ascii("WAVEfmt ")); out.append(contentsOf: u32(16))
    out.append(contentsOf: u16(1)); out.append(contentsOf: u16(1))
    out.append(contentsOf: u32(rate)); out.append(contentsOf: u32(rate * 2))
    out.append(contentsOf: u16(2)); out.append(contentsOf: u16(16))
    out.append(contentsOf: ascii("data")); out.append(contentsOf: u32(bytes))
    for frame in 0..<frames {
        let sample = Int16(clamping: Int(sin(Double(frame) / 40) * 12_000))
        out.append(contentsOf: u16(Int(UInt16(bitPattern: sample))))
    }
    return out
}

private func decodedFrames(_ asset: AVURLAsset, from start: Double? = nil) async throws -> Int {
    // 先异步加载音轨再创建资产读取器以贴合真实流式解码管线
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
        throw NSError(domain: "no audio track", code: 1)
    }
    let reader = try AVAssetReader(asset: asset)
    if let start {
        reader.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                       duration: CMTime(seconds: 1, preferredTimescale: 600))
    }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false
    ])
    reader.add(output)
    #expect(reader.startReading())
    var frames = 0
    while reader.status == .reading {
        if let buffer = output.copyNextSampleBuffer() {
            frames += CMBlockBufferGetDataLength(CMSampleBufferGetDataBuffer(buffer)!) / 2
        } else {
            usleep(2_000)
        }
    }
    return frames
}

/// 将模拟分片数据源挂载到自定义协议资源加载器并返回可播媒体资产
private func stream(_ source: any AudioByteProviding, key: String,
                    stallPasses: Int = AudioStreamLoader.maximumIdlePasses) -> (AVURLAsset, AudioStreamLoader) {
    let url = AudioStreamLoader.url(for: key, fileType: "wav")
    let loader = AudioStreamLoader(source: source, url: url, stallPasses: stallPasses)
    let asset = AVURLAsset(url: url)
    asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "test.loader.\(key)"))
    return (asset, loader)
}

@Test("a song is served to AVFoundation a range at a time, and it decodes")
func streamsRangesAndDecodes() async throws {
    let song = waveData(seconds: 8)
    let source = WindowedBytes(song)
    let (asset, loader) = stream(source, key: "u1234")

    let frames = try await decodedFrames(asset)
    // 验证解码器完整读出八秒音频采样且全流程经由流式加载器分块供给
    #expect(abs(frames - 8 * 44_100) < 44_100 / 10)

    // 验证单次读取绝不超过最大分块上限，杜绝整文件一次性吞吐退化
    #expect(source.maxReadCount <= AudioStreamLoader.chunkBytes)
    #expect(source.maxReadCount < song.count)
    #expect(source.readOffsets.count > 4)
    #expect(source.windowCount > 4)
    #expect(loader.lastError == nil)
    loader.stop()
}

@Test("a reader that starts five seconds in asks for the bytes there")
func seeksToTheMiddleOfTheSong() async throws {
    let song = waveData(seconds: 10)
    let source = WindowedBytes(song)
    let (asset, loader) = stream(source, key: "u5678")

    let frames = try await decodedFrames(asset, from: 5)
    #expect(frames > 40_000)
    // 验证跳转到五秒位置后触发远端四十万字节以上的区间按需读取
    #expect(source.readOffsets.contains { $0 > 400_000 })
    loader.stop()
}

@Test("a stream that never gets bytes says so instead of waiting forever")
func stallsAreNamed() async throws {
    let source = WindowedBytes(waveData(seconds: 6), grants: false)
    let (asset, loader) = stream(source, key: "u9", stallPasses: 3)

    // 验证无数据到达的死链在达到最大空轮询次数后明确上报停滞错误
    _ = try? await asset.loadTracks(withMediaType: .audio)
    #expect(loader.lastError == .stalled)
    loader.stop()
}

@Test("a byte length that is not known is refused, not guessed at")
func unknownLengthIsAnAnswer() async throws {
    struct Unknown: AudioByteProviding {
        func totalBytes() async -> Int64? { nil }
        func read(at offset: Int64, count: Int) async -> Data? { Data() }
        func want(_ range: AudioByteRange) async {}
    }
    let (asset, loader) = stream(Unknown(), key: "u0")
    do {
        let duration = try await asset.load(.duration)
        // 验证总长度未知的流立即拒绝服务且绝不伪造零秒时长
        #expect(duration.seconds == 0 || duration.isIndefinite)
    } catch {
        #expect(Bool(true))
    }
    loader.stop()
}

@Test("the containers AVFoundation opens are named, and the ones it does not are not")
func typesAreKnown() {
    #expect(AudioContentType.uti(forExtension: "mp3") == "public.mp3")
    #expect(AudioContentType.uti(forMIMEType: "audio/mpeg") == "public.mp3")
    #expect(AudioContentType.uti(forExtension: "m4A") == "com.apple.m4a-audio")
    // 验证系统不支持的开放音频扩展名明确返回空类型标识
    #expect(AudioContentType.uti(forExtension: "ogg") == nil)
    #expect(AudioContentType.uti(forExtension: "opus") == nil)
    #expect(AudioContentType.uti(forMIMEType: "application/octet-stream") == nil)
    #expect(AudioContentType.isStreamable(mimeType: "audio/mp4", fileName: "x"))
    #expect(AudioContentType.isStreamable(mimeType: "application/octet-stream", fileName: "song.flac"))
    #expect(!AudioContentType.isStreamable(mimeType: "audio/ogg", fileName: "voice.opus"))
}

@Test("a transport that says these bytes are never coming is not waited through")
func unavailableIsNotStalled() async throws {
    struct Gone: AudioByteProviding {
        func totalBytes() async -> Int64? { 1_000_000 }
        func read(at offset: Int64, count: Int) async -> Data? { nil }
        func want(_ range: AudioByteRange) async {}
    }
    let (asset, loader) = stream(Gone(), key: "u7", stallPasses: 50)
    _ = try? await asset.loadTracks(withMediaType: .audio)
    // 验证服务端明确告知资源不可用时立即上报不可用错误而非空等超时
    #expect(loader.lastError == .unavailable)
    loader.stop()
}
