import CommonCrypto
import Foundation

/// 将通用加密音频与视频容器原地还原为系统原生可播容器的解密器
public enum CencMp4Decryptor {
    public enum Error: Swift.Error, Equatable {
        case invalidKeyHex
        case malformedSampleTable
        case sampleOutOfBounds(index: Int, offset: Int, size: Int, total: Int)
        case cryptorFailure(AesCtrCryptor.Failure)
    }

    /// 使用三十二位十六进制密钥解密容器数据，未加密流直接透传
    public static func decrypt(_ encryptedData: consuming Data, hexKey: String) throws -> Data {
        guard let keyBytes = Data(hexString: hexKey.trimmingCharacters(in: .whitespacesAndNewlines)),
              keyBytes.count == 16 else {
            throw Error.invalidKeyHex
        }
        return try decrypt(encryptedData, keyBytes: keyBytes)
    }

    /// 使用十六字节原始密钥与单次密钥流上下文原地解密全部音频样本
    public static func decrypt(_ encryptedData: consuming Data, keyBytes: Data) throws -> Data {
        guard keyBytes.count == 16 else {
            throw Error.invalidKeyHex
        }

        let layout = IsoBmffReader.parseCencLayout(in: encryptedData)
        guard let encaOffset = layout.encaOffset else {
            // 未加密媒体流直接原样返回
            return encryptedData
        }
        guard let sencOffset = layout.sencOffset,
              !layout.sampleSizes.isEmpty,
              !layout.chunkOffsets.isEmpty,
              !layout.sampleToChunks.isEmpty else {
            throw Error.malformedSampleTable
        }

        // 线性扫描计算媒体数据盒内每个样本的精确字节偏移
        var sampleOffsets: [Int] = []
        sampleOffsets.reserveCapacity(layout.sampleSizes.count)
        var sampleIndex = 0
        var stscIdx = 0
        let stscCount = layout.sampleToChunks.count
        for (chunkZeroIdx, chunkStart) in layout.chunkOffsets.enumerated() {
            let chunkNumber = chunkZeroIdx + 1
            while stscIdx + 1 < stscCount && chunkNumber >= layout.sampleToChunks[stscIdx + 1].firstChunk {
                stscIdx += 1
            }
            let samplesPerChunk = layout.sampleToChunks[stscIdx].samplesPerChunk
            var runningOffset = chunkStart
            for _ in 0..<samplesPerChunk {
                guard sampleIndex < layout.sampleSizes.count else { break }
                sampleOffsets.append(runningOffset)
                runningOffset += layout.sampleSizes[sampleIndex]
                sampleIndex += 1
            }
        }

        let keystream: AesCtrCryptor.KeystreamContext
        do {
            keystream = try AesCtrCryptor.KeystreamContext(key: keyBytes)
        } catch let cryptoError as AesCtrCryptor.Failure {
            throw Error.cryptorFailure(cryptoError)
        }

        var output = encryptedData
        try output.withUnsafeMutableBytes { mutableRaw in
            let raw = UnsafeRawBufferPointer(mutableRaw)
            guard let basePtr = mutableRaw.baseAddress, let rawBase = raw.baseAddress else { return }
            let sencEnd = sencOffset + layout.sencLength
            guard sencOffset + 16 <= sencEnd, sencEnd <= raw.count else {
                throw Error.malformedSampleTable
            }

            let sencFlags = Int(IsoBmffReader.readUInt32BE(raw, at: sencOffset + 8) & 0x00FF_FFFF)
            let sencCount = Int(IsoBmffReader.readUInt32BE(raw, at: sencOffset + 12))
            let hasSubsamples = (sencFlags & 0x02) != 0
            let ivSize = layout.perSampleIVSize

            var constantIV16: (UInt64, UInt64) = (0, 0)
            let hasConstantIV: Bool
            if ivSize == 0, let constantIV = layout.constantIV, (constantIV.count == 8 || constantIV.count == 16) {
                withUnsafeMutableBytes(of: &constantIV16) { dst in
                    _ = constantIV.copyBytes(to: dst)
                }
                hasConstantIV = true
            } else {
                hasConstantIV = false
            }

            // 校验样本加密表记录数完整，防止截断样本输出刺耳噪声
            guard sencCount >= sampleOffsets.count else {
                throw Error.malformedSampleTable
            }
            var cursor = sencOffset + 16
            let totalSamples = sampleOffsets.count
            var iv16: (UInt64, UInt64) = (0, 0)

            for idx in 0..<totalSamples {
                if ivSize > 0 {
                    guard (ivSize == 8 || ivSize == 16), cursor + ivSize <= sencEnd else {
                        throw Error.malformedSampleTable
                    }
                    iv16 = (0, 0)
                    withUnsafeMutableBytes(of: &iv16) { dst in
                        dst.baseAddress?.copyMemory(from: rawBase.advanced(by: cursor), byteCount: ivSize)
                    }
                    cursor += ivSize
                } else if hasConstantIV {
                    iv16 = constantIV16
                } else {
                    throw Error.malformedSampleTable
                }

                let sampleStart = sampleOffsets[idx]
                let sampleLen = layout.sampleSizes[idx]
                guard sampleStart >= 0, sampleLen >= 0, sampleStart + sampleLen <= raw.count else {
                    throw Error.sampleOutOfBounds(
                        index: idx,
                        offset: sampleStart,
                        size: sampleLen,
                        total: raw.count
                    )
                }

                if !hasSubsamples {
                    if sampleLen > 0 {
                        do {
                            try withUnsafeBytes(of: &iv16) { ivBuf in
                                try keystream.decryptSliceInPlace(
                                    targetPtr: basePtr.advanced(by: sampleStart),
                                    length: sampleLen,
                                    iv16Ptr: ivBuf.baseAddress!,
                                    ctrStreamByteOffset: 0
                                )
                            }
                        } catch let cryptoError as AesCtrCryptor.Failure {
                            throw Error.cryptorFailure(cryptoError)
                        }
                    }
                } else {
                    guard cursor + 2 <= sencEnd else { throw Error.malformedSampleTable }
                    let subCount = Int(IsoBmffReader.readUInt16BE(raw, at: cursor))
                    cursor += 2

                    var subPos = sampleStart
                    var cipherStreamOffset = 0
                    for _ in 0..<subCount {
                        guard cursor + 6 <= sencEnd else { throw Error.malformedSampleTable }
                        let clearBytes = Int(IsoBmffReader.readUInt16BE(raw, at: cursor))
                        let encBytes = Int(IsoBmffReader.readUInt32BE(raw, at: cursor + 2))
                        cursor += 6
                        subPos += clearBytes
                        if encBytes > 0 {
                            guard subPos + encBytes <= sampleStart + sampleLen else {
                                throw Error.malformedSampleTable
                            }
                            do {
                                try withUnsafeBytes(of: &iv16) { ivBuf in
                                    try keystream.decryptSliceInPlace(
                                        targetPtr: basePtr.advanced(by: subPos),
                                        length: encBytes,
                                        iv16Ptr: ivBuf.baseAddress!,
                                        ctrStreamByteOffset: cipherStreamOffset
                                    )
                                }
                            } catch let cryptoError as AesCtrCryptor.Failure {
                                throw Error.cryptorFailure(cryptoError)
                            }
                            cipherStreamOffset += encBytes
                        }
                        subPos += encBytes
                    }
                }
            }

            // 将加密样本条目四字符编码还原为标准音频编码标识
            let formatBytes = Array(layout.originalFormat.utf8.prefix(4))
            if formatBytes.count == 4, encaOffset + 8 <= mutableRaw.count {
                for bIdx in 0..<4 {
                    mutableRaw[encaOffset + 4 + bIdx] = formatBytes[bIdx]
                }
            }

            // 将加密元数据盒原地覆写为空闲盒以保持块偏移不变
            let freeBytes: [UInt8] = [0x66, 0x72, 0x65, 0x65] // 空闲盒四字符常量
            for typeOffset in layout.neutralizeTypeOffsets where typeOffset + 4 <= mutableRaw.count {
                for bIdx in 0..<4 {
                    mutableRaw[typeOffset + bIdx] = freeBytes[bIdx]
                }
            }
        }

        return output
    }
}
