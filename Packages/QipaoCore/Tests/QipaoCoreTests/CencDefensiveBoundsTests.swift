import Foundation
import Testing
@testable import QipaoCore

/// 合成最小 CENC 加密 `.m4a`（单音轨、`enca` + `sinf/frma/schi/tenc` + `stsz/stsc/stco/senc` + `mdat`）。
private enum SyntheticCencFile {
    static func box(_ type: String, _ payload: Data) -> Data {
        var out = Data()
        out.append(be32(UInt32(8 + payload.count)))
        out.append(Data(type.utf8))
        out.append(payload)
        return out
    }

    static func be32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }
    static func be16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }

    /// - Parameters:
    ///   - samples: 已加密的样本数据。
    ///   - ivs: 写入 `senc` 的 8 字节 IV（可少于样本数以模拟截断）。
    ///   - declaredSampleCount: 覆盖 `stsz` 声明的样本数（用于模拟损坏文件）。
    static func make(samples: [Data], ivs: [Data], declaredSampleCount: UInt32? = nil) -> Data {
        let ftyp = box("ftyp", Data("M4A ".utf8) + be32(0) + Data("M4A isom".utf8))

        func moov(chunkOffset: UInt32) -> Data {
            let frma = box("frma", Data("mp4a".utf8))
            var tencPayload = be32(0)                       // version / flags
            tencPayload.append(contentsOf: [0, 0, 1, 8])    // reserved, reserved, isProtected, perSampleIVSize = 8
            tencPayload.append(Data(repeating: 0xAB, count: 16)) // KID
            let schi = box("schi", box("tenc", tencPayload))
            let sinf = box("sinf", frma + schi)
            let encaPayload = Data(repeating: 0, count: 28) + sinf
            let stsd = box("stsd", be32(0) + be32(1) + box("enca", encaPayload))

            var stszPayload = be32(0) + be32(0)
            if let declared = declaredSampleCount {
                stszPayload = be32(0) + be32(1) + be32(declared)
            } else {
                stszPayload.append(be32(UInt32(samples.count)))
                for s in samples { stszPayload.append(be32(UInt32(s.count))) }
            }
            let stsz = box("stsz", stszPayload)
            let stsc = box("stsc", be32(0) + be32(1) + be32(1) + be32(UInt32(samples.count)) + be32(1))
            let stco = box("stco", be32(0) + be32(1) + be32(chunkOffset))
            var sencPayload = be32(0) + be32(UInt32(ivs.count))
            for iv in ivs { sencPayload.append(iv) }
            let senc = box("senc", sencPayload)

            let stbl = box("stbl", stsd + stsz + stsc + stco + senc)
            return box("moov", box("trak", box("mdia", box("minf", stbl))))
        }

        let mdatPayload = samples.reduce(Data(), +)
        let probeMoov = moov(chunkOffset: 0)
        let chunkOffset = UInt32(ftyp.count + probeMoov.count + 8)
        return ftyp + moov(chunkOffset: chunkOffset) + box("mdat", mdatPayload)
    }
}

@Suite("CENC 解析防御性边界与 senc 完整性回归")
struct CencDefensiveBoundsTests {
    private let key = Data((0..<16).map { UInt8($0 &* 7 &+ 3) })

    private func encrypt(_ plain: Data, iv: Data) throws -> Data {
        var out = plain
        try out.withUnsafeMutableBytes { buf in
            try AesCtrCryptor.decryptInPlace(buffer: buf, ranges: [0..<plain.count], key: key, iv: iv)
        }
        return out
    }

    @Test("合成加密文件逐样本解密还原明文，并将 enca 恢复为 mp4a")
    func syntheticRoundTrip() throws {
        let plains = [Data("QipaoSampleFrameOne".utf8), Data("QipaoSampleFrameTwo!!".utf8)]
        let ivs = [Data([1, 2, 3, 4, 5, 6, 7, 8]), Data([8, 7, 6, 5, 4, 3, 2, 1])]
        let encrypted = try zip(plains, ivs).map { try encrypt($0, iv: $1) }
        let file = SyntheticCencFile.make(samples: encrypted, ivs: ivs)

        let output = try CencMp4Decryptor.decrypt(file, keyBytes: key)
        let expectedTail = plains.reduce(Data(), +)
        #expect(output.suffix(expectedTail.count) == expectedTail)
        #expect(output.range(of: Data("mp4a".utf8)) != nil)
        #expect(output.range(of: Data("enca".utf8)) == nil)
    }

    @Test("senc 记录少于样本数时显式报错，而不是把剩余密文当明文写出")
    func truncatedSencIsRejected() throws {
        let plains = [Data("FrameA-Payload".utf8), Data("FrameB-Payload".utf8)]
        let iv = Data([9, 9, 9, 9, 9, 9, 9, 9])
        let encrypted = try plains.map { try encrypt($0, iv: iv) }
        let file = SyntheticCencFile.make(samples: encrypted, ivs: [iv])
        #expect(throws: CencMp4Decryptor.Error.malformedSampleTable) {
            _ = try CencMp4Decryptor.decrypt(file, keyBytes: key)
        }
    }

    @Test("stsz 声明约 43 亿样本时不申请巨量内存，解析为空表并报 malformedSampleTable")
    func hugeDeclaredSampleCountDoesNotAllocate() throws {
        let iv = Data(repeating: 1, count: 8)
        let file = SyntheticCencFile.make(samples: [Data("x".utf8)], ivs: [iv], declaredSampleCount: 0xFFFF_FFFF)
        let layout = IsoBmffReader.parseCencLayout(in: file)
        #expect(layout.sampleSizes.isEmpty)
        #expect(throws: CencMp4Decryptor.Error.malformedSampleTable) {
            _ = try CencMp4Decryptor.decrypt(file, keyBytes: key)
        }
    }
}
