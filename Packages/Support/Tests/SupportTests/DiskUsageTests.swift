import Foundation
import Testing
@testable import Support

/// 在临时目录构造含两层子文件的测试目录树并返回原始写入字节列表
private func makeTree() throws -> (URL, [Int64]) {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("qipao-disk-\(UUID().uuidString)", isDirectory: true)
    let nested = directory.appendingPathComponent("deep", isDirectory: true)
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)

    var sizes: [Int64] = []
    for (place, name, kilobytes) in [(directory, "one.bin", 8), (directory, "two.bin", 12),
                                     (nested, "three.bin", 4)] {
        let url = place.appendingPathComponent(name)
        try Data(count: Int(kilobytes) * 1024).write(to: url)
        sizes.append(Int64(kilobytes) * 1024)
    }
    return (directory, sizes)
}

@Suite("DiskUsage")
struct DiskUsageTests {
    @Test("a directory is worth what its files are worth, folder included")
    func walksWholeTree() throws {
        let (directory, sizes) = try makeTree()
        defer { try? FileManager.default.removeItem(at: directory) }

        let counted = DiskUsage.bytes(at: directory)
        // 验证已分配物理块字节数不小于逻辑写入字节总和
        #expect(counted >= sizes.reduce(0, +))
        let each = sizes.reduce(Int64(0)) { $0 + $1 }
        #expect(counted - each < 3 * 4096, "the walk should not be inventing whole files")

        // 验证同一字节统计函数同时支持单文件路径与目录路径
        let single = directory.appendingPathComponent("one.bin")
        #expect(DiskUsage.bytes(at: single) >= sizes[0])
    }

    @Test("a path that is not there is nothing, and clearing it is nothing")
    func missingPathsAreQuiet() throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("qipao-disk-\(UUID().uuidString)", isDirectory: true)
        #expect(DiskUsage.bytes(at: directory) == 0)
        #expect(DiskUsage.clear(directory) == 0)
    }

    @Test("clearing says how much room it made and leaves nothing behind")
    func clearReportsTheRoomItMade() throws {
        let (directory, sizes) = try makeTree()
        let before = DiskUsage.bytes(at: directory)
        let freed = DiskUsage.clear(directory)

        #expect(freed == before)
        #expect(before >= sizes.reduce(0, +))
        #expect(DiskUsage.bytes(at: directory) == 0)
    }

    @Test("the volume says what it holds and what is free")
    func deviceCapacityHasTwoNumbers() {
        let capacity = DiskUsage.deviceCapacity()
        #expect((capacity.total ?? 0) > 0)
        #expect((capacity.available ?? 0) > 0)
    }
}
