import Foundation

/// Parsed ISO-BMFF CENC sample table metadata needed to decrypt an encrypted `.m4a` / `.mp4` container in-place.
struct IsoBmffCencLayout {
    struct SampleToChunk {
        let firstChunk: Int
        let samplesPerChunk: Int
    }

    var encaOffset: Int?
    var originalFormat: String = "mp4a"
    var perSampleIVSize: Int = 8
    var constantIV: Data?
    var sampleSizes: [Int] = []
    var chunkOffsets: [Int] = []
    var sampleToChunks: [SampleToChunk] = []
    var sencOffset: Int?
    var sencLength: Int = 0
    var neutralizeTypeOffsets: [Int] = []
}

/// Zero-copy ISO-BMFF box parser locating `enca`, `sinf/frma`, `tenc`, `stsz`, `stsc`, `stco`/`co64`, and `senc`.
enum IsoBmffReader {
    /// 单个 `stsz` 允许的最大样本条目数（与 `sodahub-org/libresoda` `MAX_SAMPLE_ENTRIES` 一致）。
    /// 48 kHz AAC 每帧 1024 采样，数小时音频也只有数十万条，4M 足够宽裕。
    static let maxSampleEntries = 4 * 1024 * 1024

    private static let containerBoxes: Set<String> = [
        "moov", "trak", "mdia", "minf", "stbl", "sinf", "schi"
    ]

    static func parseCencLayout(in data: Data) -> IsoBmffCencLayout {
        var layout = IsoBmffCencLayout()
        data.withUnsafeBytes { raw in
            walk(raw: raw, start: 0, end: raw.count, layout: &layout)
        }
        return layout
    }

    private static func walk(
        raw: UnsafeRawBufferPointer,
        start: Int,
        end: Int,
        layout: inout IsoBmffCencLayout
    ) {
        var pos = start
        while pos + 8 <= end {
            let size32 = Int(readUInt32BE(raw, at: pos))
            let boxType = readFourCC(raw, at: pos + 4)
            var boxSize = size32
            var headerSize = 8
            if size32 == 1 {
                guard pos + 16 <= end else { break }
                boxSize = Int(readUInt64BE(raw, at: pos + 8))
                headerSize = 16
            } else if size32 == 0 {
                boxSize = end - pos
            }
            guard boxSize >= headerSize, pos + boxSize <= end else { break }

            switch boxType {
            case "stsd":
                if pos + 16 <= pos + boxSize {
                    let entryCount = Int(readUInt32BE(raw, at: pos + 12))
                    var entryPos = pos + 16
                    for _ in 0..<entryCount {
                        guard entryPos + 36 <= pos + boxSize else { break }
                        let entrySize = Int(readUInt32BE(raw, at: entryPos))
                        let entryType = readFourCC(raw, at: entryPos + 4)
                        guard entrySize >= 36, entryPos + entrySize <= pos + boxSize else { break }
                        if entryType == "enca" {
                            layout.encaOffset = entryPos
                            walk(raw: raw, start: entryPos + 36, end: entryPos + entrySize, layout: &layout)
                        }
                        entryPos += entrySize
                    }
                }
            case "frma":
                if pos + 12 <= pos + boxSize {
                    layout.originalFormat = readFourCC(raw, at: pos + 8)
                }
            case "tenc":
                if pos + 32 <= pos + boxSize {
                    let ivSize = Int(raw[pos + 15])
                    layout.perSampleIVSize = ivSize
                    if ivSize == 0, pos + 33 <= pos + boxSize {
                        let constSize = Int(raw[pos + 32])
                        if pos + 33 + constSize <= pos + boxSize {
                            layout.constantIV = Data(raw[pos + 33 ..< pos + 33 + constSize])
                        }
                    }
                }
            case "stsz":
                if pos + 20 <= pos + boxSize {
                    let defaultSize = Int(readUInt32BE(raw, at: pos + 12))
                    let count = Int(readUInt32BE(raw, at: pos + 16))
                    // 防御：`sample_count` 为 32 位字段，损坏/伪造文件可声明约 43 亿条，
                    // 旧实现会先 `reserveCapacity` / `Array(repeating:)` 直接申请数十 GB 内存导致崩溃。
                    // 超过上限时保持样本表为空，由解密器以 `malformedSampleTable` 显式报错。
                    guard count <= maxSampleEntries else { break }
                    if defaultSize != 0 {
                        layout.sampleSizes = Array(repeating: defaultSize, count: count)
                    } else if pos + 20 + count * 4 <= pos + boxSize {
                        layout.sampleSizes.reserveCapacity(count)
                        for idx in 0..<count {
                            layout.sampleSizes.append(Int(readUInt32BE(raw, at: pos + 20 + idx * 4)))
                        }
                    }
                }
            case "stco":
                if pos + 16 <= pos + boxSize {
                    let count = Int(readUInt32BE(raw, at: pos + 12))
                    if pos + 16 + count * 4 <= pos + boxSize {
                        layout.chunkOffsets.reserveCapacity(count)
                        for idx in 0..<count {
                            layout.chunkOffsets.append(Int(readUInt32BE(raw, at: pos + 16 + idx * 4)))
                        }
                    }
                }
            case "co64":
                if pos + 16 <= pos + boxSize {
                    let count = Int(readUInt32BE(raw, at: pos + 12))
                    if pos + 16 + count * 8 <= pos + boxSize {
                        layout.chunkOffsets.reserveCapacity(count)
                        for idx in 0..<count {
                            layout.chunkOffsets.append(Int(readUInt64BE(raw, at: pos + 16 + idx * 8)))
                        }
                    }
                }
            case "stsc":
                if pos + 16 <= pos + boxSize {
                    let count = Int(readUInt32BE(raw, at: pos + 12))
                    if pos + 16 + count * 12 <= pos + boxSize {
                        layout.sampleToChunks.reserveCapacity(count)
                        for idx in 0..<count {
                            let off = pos + 16 + idx * 12
                            layout.sampleToChunks.append(
                                .init(
                                    firstChunk: Int(readUInt32BE(raw, at: off)),
                                    samplesPerChunk: Int(readUInt32BE(raw, at: off + 4))
                                )
                            )
                        }
                    }
                }
            case "senc":
                layout.sencOffset = pos
                layout.sencLength = boxSize
                layout.neutralizeTypeOffsets.append(pos + 4)
            case "sinf", "saio", "saiz":
                if boxType == "sinf" {
                    walk(raw: raw, start: pos + headerSize, end: pos + boxSize, layout: &layout)
                }
                layout.neutralizeTypeOffsets.append(pos + 4)
            default:
                if containerBoxes.contains(boxType) {
                    walk(raw: raw, start: pos + headerSize, end: pos + boxSize, layout: &layout)
                }
            }
            pos += boxSize
        }
    }

    static func readUInt16BE(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt16 {
        (UInt16(raw[offset]) << 8) | UInt16(raw[offset + 1])
    }

    static func readUInt32BE(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt32 {
        (UInt32(raw[offset]) << 24)
            | (UInt32(raw[offset + 1]) << 16)
            | (UInt32(raw[offset + 2]) << 8)
            | UInt32(raw[offset + 3])
    }

    static func readUInt64BE(_ raw: UnsafeRawBufferPointer, at offset: Int) -> UInt64 {
        (UInt64(readUInt32BE(raw, at: offset)) << 32) | UInt64(readUInt32BE(raw, at: offset + 4))
    }

    static func readFourCC(_ raw: UnsafeRawBufferPointer, at offset: Int) -> String {
        String(decoding: raw[offset ..< offset + 4], as: UTF8.self)
    }
}
