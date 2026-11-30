import AVFoundation
import Foundation
import Testing
@testable import Support

// 直接在内存中构造紧凑容器头部固件以覆盖各类边界长度场景

/// 将四字符标签字符串转换为对应的四字节数组
private func four(_ text: String) -> [UInt8] {
    let bytes = [UInt8](text.utf8)
    precondition(bytes.count == 4, "\(text) is not four bytes")
    return bytes
}

private func be32(_ value: Int) -> [UInt8] {
    (0..<4).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
}

private func be64(_ value: Int) -> [UInt8] {
    (0..<8).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
}

/// 按小端字节序编码三十二位整数
private func le32(_ value: Int) -> [UInt8] {
    (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
}

/// 构造带自身总长与四字符类型的基础媒体容器原子盒字节流
private func box(_ type: String, _ payload: [UInt8]) -> [UInt8] {
    be32(payload.count + 8) + four(type) + payload
}

/// 构造零版或一版六十四位时间字段的影片头盒有效载荷
private func mvhd(timescale: Int, duration: Int, version: Int = 0) -> [UInt8] {
    let dates = version == 0 ? be32(0) + be32(0) : be64(0) + be64(0)
    let length = version == 0 ? be32(duration) : be64(duration)
    return box("mvhd", [UInt8(version), 0, 0, 0] + dates + be32(timescale) + length)
}

/// 构造带十一比特同步字的四字节第三层音频帧头
private func frameHeader(version: Int = 3, bitrateIndex: Int = 9, sampleIndex: Int = 0) -> [UInt8] {
    [0xFF, 0xE0 | UInt8(version << 3) | 0x02, UInt8(bitrateIndex << 2) | UInt8(sampleIndex), 0x00]
}

/// 构造在指定偏移处内嵌可变码率总帧数标签的首帧音频数据
private func mp3WithXing(frames: Int, tagAt: Int = 36, version: Int = 3, bitrateIndex: Int = 9,
                         sampleIndex: Int = 0) -> [UInt8] {
    var bytes = frameHeader(version: version, bitrateIndex: bitrateIndex, sampleIndex: sampleIndex)
    bytes += [UInt8](repeating: 0, count: tagAt - 4)
    bytes += four("Xing") + be32(0x01) + be32(frames)
    return bytes + [UInt8](repeating: 0, count: 64 - bytes.count % 64)
}

/// 构造带七位同步安全整数长度的十字节标签头
private func id3(size: Int) -> [UInt8] {
    [0x49, 0x44, 0x33, 0x03, 0x00, 0x00,
     UInt8(truncatingIfNeeded: (size >> 21) & 0x7F), UInt8(truncatingIfNeeded: (size >> 14) & 0x7F),
     UInt8(truncatingIfNeeded: (size >> 7) & 0x7F), UInt8(truncatingIfNeeded: size & 0x7F)]
}

private func data(_ bytes: [UInt8]) -> Data { Data(bytes) }

@Test("an m4a with its moov up front answers from the head alone")
func moovAtTheFront() {
    let head = box("ftyp", four("M4A ") + be32(0) + four("M4A "))
        + box("moov", mvhd(timescale: 44100, duration: 44100 * 212))
    #expect(AudioDuration.read(head: data(head), totalSize: 8_400_000) == .seconds(212))
}

@Test("a 64-bit mvhd is read as well as a 32-bit one")
func mvhdVersionOne() {
    let head = box("ftyp", four("M4A ")) + box("moov", mvhd(timescale: 1000, duration: 5_038_000,
                                                            version: 1))
        + box("free", [UInt8](repeating: 0, count: 64))
    #expect(AudioDuration.read(head: data(head), totalSize: 12_000_000) == .seconds(5038))
}

@Test("an m4a that wrote the audio first is sent to the other end of the file")
func moovAtTheBack() {
    let head = box("ftyp", four("M4A ")) + box("mdat", [UInt8](repeating: 0x55, count: 4096))
    #expect(AudioDuration.read(head: data(head), totalSize: 9_000_000) == .tailNeeded)
    let tail = box("mdat", [UInt8](repeating: 0, count: 16))
        + box("moov", mvhd(timescale: 44100, duration: 44100 * 180))
    #expect(AudioDuration.read(tail: data(tail)) == .seconds(180))
}

@Test("a Xing count is the encoder's own frame count, at either MPEG version")
func xingCountsFrames() {
    // 验证四十四点一千赫兹下七千六百五十六帧的可变码率精确秒数
    #expect(AudioDuration.read(head: data(mp3WithXing(frames: 7656)), totalSize: 6_000_000)
            == .seconds(200))
    // 验证二十四千赫兹单声道偏移位置处的可变码率标签解析
    #expect(AudioDuration.read(head: data(mp3WithXing(frames: 4167, tagAt: 21, version: 2,
                                                                      bitrateIndex: 8,
                                                                      sampleIndex: 1)),
                               totalSize: 2_000_000) == .seconds(100))
}

@Test("no tag means constant bitrate, which the file's own size divides exactly")
func constantBitrateDividesTheSize() {
    let head = frameHeader() + [UInt8](repeating: 0, count: 200)
    // 验证一百二十八千比特恒定码率在三百二十万字节下的精确秒数
    #expect(AudioDuration.read(head: data(head), totalSize: 3_200_000) == .seconds(200))
}

@Test("a tag bigger than the head is a reason to ask again, not a reason to give up")
func aBigId3TagAsksForMore() {
    let tag = 100_000
    let frame = mp3WithXing(frames: 7656)
    let head = id3(size: 40) + [UInt8](repeating: 0, count: 40) + frame
    #expect(AudioDuration.read(head: data(head), totalSize: 6_000_000) == .seconds(200))
    let shallow = Array((id3(size: tag) + frame + [UInt8](repeating: 0, count: 200_000))
                            .prefix(32 * 1024))
    #expect(AudioDuration.read(head: data(shallow), totalSize: 6_000_000)
            == .headTooSmall(bytes: 104_106))
}

@Test("a VBRI says variable bitrate and keeps its count to itself")
func vbrIsRefusedNotGuessed() {
    var bytes = frameHeader() + [UInt8](repeating: 0, count: 4)
    bytes += four("VBRI") + [UInt8](repeating: 0, count: 60)
    #expect(AudioDuration.read(head: data(bytes), totalSize: 6_000_000) == .nothing)
}

@Test("a number that could not be a song's length is not one")
func implausibleLengthsAreRefused() {
    // 验证单帧极短音频与超长异常秒数均被边界检查安全拒绝
    #expect(AudioDuration.read(head: data(mp3WithXing(frames: 1)), totalSize: 6_000_000) == .nothing)
    #expect(AudioDuration.read(head: data(mp3WithXing(frames: 800_000)), totalSize: 6_000_000)
            == .nothing)
    // 验证零时间刻度或零时长的损坏影片头盒均返回不可读
    let noScale = box("ftyp", four("M4A ")) + box("moov", mvhd(timescale: 0, duration: 44100 * 200))
        + box("free", [UInt8](repeating: 0, count: 64))
    #expect(AudioDuration.read(head: data(noScale), totalSize: 8_000_000) == .tailNeeded)
    let noLength = box("ftyp", four("M4A ")) + box("moov", mvhd(timescale: 44100, duration: 0))
        + box("free", [UInt8](repeating: 0, count: 64))
    #expect(AudioDuration.read(head: data(noLength), totalSize: 8_000_000) == .tailNeeded)
}

@Test("bytes that are none of these containers answer nothing")
func anythingElseAnswersNothing() {
    #expect(AudioDuration.read(head: data([0x00, 0x01, 0x02]), totalSize: 3) == .nothing)
    #expect(AudioDuration.read(head: data([UInt8](repeating: 0x11, count: 512)), totalSize: 512)
            == .nothing)
    #expect(AudioDuration.read(tail: data([UInt8](repeating: 0x11, count: 512))) == .nothing)
    // 验证不足一秒的极短音频帧数据被安全过滤
    #expect(AudioDuration.read(head: data(frameHeader() + [UInt8](repeating: 0, count: 40)),
                               totalSize: 45) == .nothing)
}

@Test("a file the phone holds whole is timed by AVFoundation itself")
func readsAFileWhole() async throws {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("qipao-duration-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("two-seconds.wav")
    try wav(seconds: 2, sampleRate: 44100).write(to: url)
    #expect(await AudioDuration.seconds(ofPath: url.path) == 2)
    // 验证非音频乱码文件与不存在路径均返回空值而非零秒
    let junk = directory.appendingPathComponent("nothing.mp3")
    try Data([0x00, 0x01, 0x02]).write(to: junk)
    #expect(await AudioDuration.seconds(ofPath: junk.path) == nil)
    #expect(await AudioDuration.seconds(ofPath: url.path + ".nope") == nil)
}

/// 生成指定秒数与采样率的十六位单声道静音波形文件字节流
private func wav(seconds: Int, sampleRate: Int) -> Data {
    let bytes = sampleRate * 2 * seconds
    var out: [UInt8] = []
    out.reserveCapacity(bytes + 44)
    out.append(contentsOf: four("RIFF"))
    out.append(contentsOf: le32(bytes + 36))
    out.append(contentsOf: four("WAVE"))
    out.append(contentsOf: four("fmt "))
    out.append(contentsOf: le32(16))
    out.append(contentsOf: [UInt8]([1, 0, 1, 0]))
    out.append(contentsOf: le32(sampleRate))
    out.append(contentsOf: le32(sampleRate * 2))
    out.append(contentsOf: [UInt8]([2, 0, 16, 0]))
    out.append(contentsOf: four("data"))
    out.append(contentsOf: le32(bytes))
    out.append(contentsOf: [UInt8](repeating: 0, count: bytes))
    return Data(out)
}
