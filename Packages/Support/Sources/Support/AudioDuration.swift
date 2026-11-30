import AVFoundation
import CoreMedia
import Foundation

/// 从完整本地文件或首尾字节分片解析音频整秒时长的工具
public enum AudioDuration {
    /// 使用系统媒体资产加载器读取本地完整音频文件的精确时长
    public static func seconds(ofPath path: String) async -> Int? {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let time = try? await asset.load(.duration) else { return nil }
        let seconds = CMTimeGetSeconds(time)
        return checked(seconds)
    }

    /// 校验时长落在合理单曲秒数区间内以过滤损坏伪造帧数据
    private static func checked(_ seconds: Double) -> Int? {
        guard seconds.isFinite, seconds >= 1, seconds <= 3 * 3600 else { return nil }
        return Int(seconds.rounded())
    }

    // MARK: - 局部字节分片时长嗅探

    /// 音频文件头部或尾部字节切片的时长解析结果枚举
    public enum Reading: Equatable {
        /// 成功从容器头或帧头提取出整秒时长
        case seconds(Int)
        /// 标签内嵌封面过大导致当前首部切片尚未触达首个音频帧
        case headTooSmall(bytes: Int)
        /// 媒体元数据盒位于文件末尾，需继续请求尾部切片
        case tailNeeded
        /// 未知容器格式或切片内无有效时长信息
        case nothing
    }

    /// 基于文件首部字节切片与文件总字节数嗅探音频时长
    public static func read(head: Data, totalSize: Int64) -> Reading {
        let bytes = [UInt8](head)
        guard bytes.count >= 10 else { return .nothing }
        if isMp4(bytes) {
            return mvhdSeconds(in: bytes).map(Reading.seconds) ?? .tailNeeded
        }
        var start = 0
        if bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {  // 识别文件起始的三字节标签头标识
            // 解码每字节七位有效位的同步安全整数标签长度
            let size = (Int(bytes[6]) << 21) | (Int(bytes[7]) << 14) | (Int(bytes[8]) << 7) | Int(bytes[9])
            start = 10 + size
            guard start < bytes.count else { return .headTooSmall(bytes: start + 4096) }
        }
        return mp3Seconds(in: bytes, from: start, totalSize: totalSize)
    }

    /// 从文件尾部字节切片扫描后置媒体头盒以提取时长
    public static func read(tail: Data) -> Reading {
        mvhdSeconds(in: [UInt8](tail)).map(Reading.seconds) ?? .nothing
    }

    /// 通过首盒类型字段判断字节流是否为基础媒体容器家族
    private static func isMp4(_ bytes: [UInt8]) -> Bool {
        ["ftyp", "styp", "moov", "mdat", "free", "skip", "uuid", "pnot"].contains(ascii(bytes, 4))
    }

    /// 在字节切片中扫描影片头盒并由时间刻度与总刻度商值计算秒数
    private static func mvhdSeconds(in bytes: [UInt8]) -> Int? {
        let tag: [UInt8] = [0x6D, 0x76, 0x68, 0x64]  // 影片头盒四字符标识
        var at = 0
        while at + 40 <= bytes.count {
            guard let found = index(of: tag, in: bytes, from: at) else { return nil }
            at = found
            defer { at += 4 }
            let version = bytes[found + 4]
            guard version < 2 else { continue }
            // 兼容零版三十二位与一版六十四位时间字段偏移读取刻度与总时长
            let timescale = version == 0 ? be32(bytes, found + 16) : be32(bytes, found + 24)
            let duration = version == 0 ? be32(bytes, found + 20) : be64(bytes, found + 28)
            guard timescale > 0, timescale < 10_000_000, duration > 0 else { continue }
            if let seconds = checked(Double(duration) / Double(timescale)) { return seconds }
        }
        return nil
    }

    // MARK: - 音频帧头与可变码率标签时长计算

    /// 从首个有效音频帧的编码总帧数或恒定码率文件体积推算秒数
    private static func mp3Seconds(in bytes: [UInt8], from start: Int,
                                   totalSize: Int64) -> Reading {
        guard let frame = firstMp3Frame(in: bytes, from: start) else { return .nothing }
        switch vbrTag(in: bytes, at: frame.at) {
        case let .frames(count):
            let seconds = Double(count) * Double(frame.samplesPerFrame) / Double(frame.sampleRate)
            return checked(seconds).map(Reading.seconds) ?? .nothing
        case .unreadable:
            return .nothing
        case nil:
            // 恒定码率文件按扣除首部偏移后的音频净字节数除以每秒字节数计算时长
            let audio = totalSize - Int64(frame.at)
            guard audio > 0 else { return .nothing }
            return checked(Double(audio) * 8 / Double(frame.bitrate * 1000))
                .map(Reading.seconds) ?? .nothing
        }
    }

    /// 解析后的音频帧头偏移、码率、采样率与单帧样本数结构
    private struct Mp3Frame {
        let at: Int
        let bitrate: Int
        let sampleRate: Int
        let samplesPerFrame: Int
    }

    private static func firstMp3Frame(in bytes: [UInt8], from start: Int) -> Mp3Frame? {
        var at = start
        // 在六十四千字节上限内扫描帧同步字，防止在非音频数据中无限查找
        while at + 4 <= bytes.count, at - start < 64 * 1024 {
            if let frame = mp3Frame(in: bytes, at: at) { return frame }
            at += 1
        }
        return nil
    }

    /// 校验十一比特帧同步字并解码协议版本、层级、码率与采样率参数
    private static func mp3Frame(in bytes: [UInt8], at: Int) -> Mp3Frame? {
        guard bytes[at] == 0xFF, bytes[at + 1] & 0xE6 == 0xE2 else { return nil }
        // 提取版本位、层级位与校验保护位
        let versionBits = Int((bytes[at + 1] >> 3) & 0x03)
        let layerBits = Int((bytes[at + 1] >> 1) & 0x03)
        // 提取声道模式位、码率索引位与采样率索引位
        let bitrateIndex = Int((bytes[at + 2] >> 2) & 0x0F)
        let sampleIndex = Int(bytes[at + 2] & 0x03)
        guard versionBits != 1, layerBits == 1, bitrateIndex > 0, bitrateIndex < 15,
              sampleIndex < 3 else { return nil }
        let isMpeg1 = versionBits == 3
        let bitrates = isMpeg1 ? mp3BitratesMpeg1 : mp3BitratesMpeg2
        let sampleRates = mp3SampleRates[isMpeg1 ? 0 : versionBits == 2 ? 1 : 2]
        return Mp3Frame(at: at, bitrate: bitrates[bitrateIndex - 1], sampleRate: sampleRates[sampleIndex],
                        samplesPerFrame: isMpeg1 ? 1152 : 576)
    }

    /// 一代第三层标准码率查找表（千比特每秒）
    private static let mp3BitratesMpeg1 = [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
    /// 二代与二点五代第三层标准码率查找表（千比特每秒）
    private static let mp3BitratesMpeg2 = [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]
    private static let mp3SampleRates = [[44100, 48000, 32000], [22050, 24000, 16000],
                                         [11025, 12000, 8000]]

    /// 首帧内部携带的可变码率总帧数标签解析结果
    private enum VbrTag {
        case frames(Int)
        /// 确认为可变码率但未记录总帧数，禁止按恒定码率误算
        case unreadable
    }

    private static func vbrTag(in bytes: [UInt8], at frame: Int) -> VbrTag? {
        guard frame + 64 <= bytes.count else { return nil }
        for offset in 8..<48 {
            switch ascii(bytes, frame + offset) {
            case "VBRI": return .unreadable
            case "Xing", "Info":
                // 检查大端标志位最低比特确认后续四字节包含有效总帧数
                guard be32(bytes, frame + offset + 4) & 0x01 != 0 else { return .unreadable }
                return .frames(Int(be32(bytes, frame + offset + 8)))
            default: continue
            }
        }
        return nil
    }

    // MARK: - 字节序与模式查找辅助函数

    /// 从指定起点线性查找目标字节序列首次出现的位置
    private static func index(of pattern: [UInt8], in bytes: [UInt8], from: Int) -> Int? {
        guard from >= 0, bytes.count >= from + pattern.count else { return nil }
        var at = from
        while at + pattern.count <= bytes.count {
            var matched = 0
            while matched < pattern.count, bytes[at + matched] == pattern[matched] {
                matched += 1
            }
            if matched == pattern.count { return at }
            at += 1
        }
        return nil
    }

    /// 按大端序读取四字节无符号整数，越界时返回负一供上层拒绝
    private static func be32(_ bytes: [UInt8], _ at: Int) -> Int64 {
        guard at >= 0, bytes.count >= at + 4 else { return -1 }
        return (Int64(bytes[at]) << 24) | (Int64(bytes[at + 1]) << 16)
            | (Int64(bytes[at + 2]) << 8) | Int64(bytes[at + 3])
    }

    private static func be64(_ bytes: [UInt8], _ at: Int) -> Int64 {
        guard at >= 0, bytes.count >= at + 8 else { return -1 }
        var value: Int64 = 0
        for step in 0..<8 { value = (value << 8) | Int64(bytes[at + step]) }
        return value
    }

    /// 读取四字节字符编码标签字符串
    private static func ascii(_ bytes: [UInt8], _ at: Int) -> String {
        guard at >= 0, bytes.count >= at + 4 else { return "" }
        return String(decoding: bytes[at..<at + 4], as: UTF8.self)
    }
}
