import Foundation
import Testing
@testable import Support

@Test("parts that touch are one stretch of bytes")
func rangesMerge() {
    var ready = AudioReadyRanges()
    ready.mark(AudioByteRange(offset: 64, count: 64))
    ready.mark(AudioByteRange(offset: 128, count: 64))
    ready.mark(AudioByteRange(offset: 192, count: 64))
    // 验证三段首尾相接的六十四千字节分片自动合并为单一连续区间
    #expect(ready.spans.count == 1)
    #expect(ready.contiguous(at: 64) == 192)
    #expect(ready.totalBytes == 192)
}

@Test("a hole stops a read at the hole")
func rangesStopAtHoles() {
    var ready = AudioReadyRanges()
    ready.mark(AudioByteRange(offset: 0, count: 100))
    ready.mark(AudioByteRange(offset: 200, count: 100))
    #expect(ready.contiguous(at: 50) == 50)
    #expect(ready.contiguous(at: 150) == 0)
    #expect(ready.contiguous(at: 200) == 100)
    #expect(ready.firstGap(before: 300) == 100)
    #expect(ready.firstGap(before: 100) == nil)
}

@Test("a short read marks only the bytes that came back")
func shortReadsAreHonest() {
    var ready = AudioReadyRanges()
    ready.markRead(AudioByteRange(offset: 0, count: 1024), returned: 20)
    #expect(ready.totalBytes == 20)
}

@Test("a window is asked once and kept until half of it is listened to")
func windowHysteresis() {
    var policy = AudioWindowPolicy(leadBytes: 1 << 20)
    let bytesPerSecond = 40_000.0
    // 验证播放十秒时首个一兆前瞻窗口仍剩余过半，不重复发起冗余拉取
    let first = policy.window(atSeconds: 0, bytesPerSecond: bytesPerSecond, fileBytes: 15_000_000)
    #expect(first?.offset == 0)
    #expect(first?.count == 1 << 20)
    #expect(policy.window(atSeconds: 5, bytesPerSecond: bytesPerSecond, fileBytes: 15_000_000) == nil)
    #expect(policy.window(atSeconds: 10, bytesPerSecond: bytesPerSecond, fileBytes: 15_000_000) == nil)

    let moved = policy.window(atSeconds: 20, bytesPerSecond: bytesPerSecond, fileBytes: 15_000_000)
    #expect(moved != nil)
    // 验证新窗口起始偏移严格对齐分片网格并预留回退余量
    #expect(moved!.offset % AudioWindowPolicy.partBytes == 0)
    #expect(moved!.offset <= Int64(20 * bytesPerSecond))
    #expect(moved!.end > Int64(20 * bytesPerSecond))
}

@Test("a seek away from the window asks for the place the user jumped to")
func windowFollowsSeeks() {
    var policy = AudioWindowPolicy(leadBytes: 1 << 20)
    // 验证一小时长音频在中途跳转时直接请求目标偏移分片而无需等待文件前部
    let set: Int64 = 140_000_000
    _ = policy.window(atSeconds: 10, bytesPerSecond: 40_000, fileBytes: set)
    let jumped = policy.window(atSeconds: 900, bytesPerSecond: 40_000, fileBytes: set)
    #expect(jumped?.offset == 35_913_728)
    #expect(jumped?.count == 1 << 20)
    // 验证向前拖拽超出当前窗口时同样立即请求新位置分片窗口
    let back = policy.window(atSeconds: 90, bytesPerSecond: 40_000, fileBytes: set)
    #expect(back != nil)
    #expect((back?.offset ?? set) < 4_000_000)
}

@Test("a window never reaches past the end of the file")
func windowClampsToTheFile() {
    var policy = AudioWindowPolicy(leadBytes: 1 << 20)
    let last = policy.window(atSeconds: 370, bytesPerSecond: 40_000, fileBytes: 15_000_000)
    #expect(last?.end ?? 0 <= 15_000_000)
    #expect(policy.window(atSeconds: 9_999, bytesPerSecond: 40_000, fileBytes: 15_000_000)?
        .end ?? 0 <= 15_000_000)
}

@Test("a rebuffer buys ahead further and a comfortable buffer stops buying so much")
func leadAdapts() {
    var policy = AudioWindowPolicy()
    #expect(policy.leadBytes == AudioWindowPolicy.minimumLeadBytes)
    policy.noteRebuffer()
    #expect(policy.leadBytes == 2 << 20)
    policy.noteRebuffer()
    policy.noteRebuffer()
    policy.noteRebuffer()
    #expect(policy.leadBytes == AudioWindowPolicy.maximumLeadBytes)
    policy.noteRebuffer()
    #expect(policy.leadBytes == AudioWindowPolicy.maximumLeadBytes)

    // 验证单次缓冲刚好达标时不急于缩减窗口，需超两倍充裕度才温和减半
    policy.noteComfortable(aheadBytes: policy.leadBytes)
    #expect(policy.leadBytes == AudioWindowPolicy.maximumLeadBytes)
    policy.noteComfortable(aheadBytes: policy.leadBytes * 3)
    #expect(policy.leadBytes == 6 << 20)
    while policy.leadBytes > AudioWindowPolicy.minimumLeadBytes {
        policy.noteComfortable(aheadBytes: policy.leadBytes * 3)
    }
    #expect(policy.leadBytes == AudioWindowPolicy.minimumLeadBytes)
    // 验证发生缓冲欠载后立即作废旧窗口并倍增下一次前瞻窗口
    policy.noteRebuffer()
    _ = policy.window(atSeconds: 0, bytesPerSecond: 40_000, fileBytes: 15_000_000)
    policy.noteRebuffer()
    #expect(policy.window(atSeconds: 0, bytesPerSecond: 40_000, fileBytes: 15_000_000) != nil)
}

@Test("a start asks for the head, and for a container that hides its metadata, the tail too")
func headAndTail() {
    let mp3 = AudioWindowPolicy.head(for: 15_000_000, includingTail: false)
    #expect(mp3.count == 1)
    #expect(mp3[0].offset == 0)
    #expect(mp3[0].count == AudioWindowPolicy.headBytes)

    let m4a = AudioWindowPolicy.head(for: 15_000_000, includingTail: true)
    #expect(m4a.count == 2)
    #expect(m4a[1].end == 15_000_000)
    #expect(m4a[1].count == AudioWindowPolicy.tailBytes)

    // 验证短于首部窗口的小文件仅返回单个首部区间且不生成重叠尾部区间
    #expect(AudioWindowPolicy.head(for: 40_000, includingTail: true).count == 1)
    #expect(AudioWindowPolicy.head(for: 40_000, includingTail: true)[0].count == 40_000)
    #expect(AudioWindowPolicy.head(for: 0, includingTail: true).isEmpty)
}

@Test("a prefetch holds a song's head, not the song")
func prefetchIsBounded() {
    #expect(AudioWindowPolicy.prefetch(for: 140_000_000).count == AudioWindowPolicy.headBytes)
    #expect(AudioWindowPolicy.prefetch(for: 100_000).count == 100_000)
}

@Test("a sweep gives back what nobody is going to listen to again soon")
func evictionsChooseByRecency() {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let rows = [
        AudioCacheRow(uniqueId: "whole-old", bytes: 5_000_000, isComplete: true,
                      lastPlayedAt: now.addingTimeInterval(-86_400)),
        AudioCacheRow(uniqueId: "half-new", bytes: 4_000_000, isComplete: false,
                      lastPlayedAt: now),
        AudioCacheRow(uniqueId: "whole-new", bytes: 3_000_000, isComplete: true, lastPlayedAt: now),
        AudioCacheRow(uniqueId: "never", bytes: 2_000_000, isComplete: true, lastPlayedAt: nil)
    ]
    // 验证十四兆缓存面对十兆配额时优先淘汰未播放项与最久未听项并保留今日常听
    let victims = AudioCachePolicy.evictions(rows, quotaBytes: 10_000_000)
    #expect(victims.first == "never")
    #expect(victims.count == 2)
    #expect(victims.contains("whole-old"))
    #expect(!victims.contains("half-new"))
    #expect(!victims.contains("whole-new"))
    #expect(AudioCachePolicy.evictions(rows, quotaBytes: 20_000_000).isEmpty)
}

@Test("the song under the playhead is never a victim")
func currentSongSurvives() {
    let rows = [
        AudioCacheRow(uniqueId: "playing", bytes: 9_000_000, isComplete: false,
                      lastPlayedAt: nil, isCurrent: true),
        AudioCacheRow(uniqueId: "other", bytes: 9_000_000, isComplete: false, lastPlayedAt: nil)
    ]
    // 验证配额极小时宁可保留超额也绝不淘汰正在播放的当前曲目
    let victims = AudioCachePolicy.evictions(rows, quotaBytes: 1_000)
    #expect(victims == ["other"])
}

@Test("two sweeps of the same library agree")
func evictionIsDeterministic() {
    let rows = (0..<6).map {
        AudioCacheRow(uniqueId: "u\($0)", bytes: 1_000_000, isComplete: false, lastPlayedAt: nil)
    }
    let shuffled = Array(rows.reversed())
    #expect(AudioCachePolicy.evictions(rows, quotaBytes: 3_000_000)
        == AudioCachePolicy.evictions(shuffled, quotaBytes: 3_000_000))
}
