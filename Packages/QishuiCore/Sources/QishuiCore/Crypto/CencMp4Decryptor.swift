import CommonCrypto
import Foundation

/// Decrypts ISO/IEC 23001-7 `cenc` AES-128-CTR `.m4a` / `.mp4` streams from Qishui Music into standard
/// unencrypted Apple-playable `.m4a` containers (AAC `mp4a` or lossless `fLaC`) without shifting chunk offsets.
public enum CencMp4Decryptor {
    public enum Error: Swift.Error, Equatable {
        case invalidKeyHex
        case malformedSampleTable
        case sampleOutOfBounds(index: Int, offset: Int, size: Int, total: Int)
        case cryptorFailure(AesCtrCryptor.Failure)
    }

    /// Decrypts `encryptedData` using a 32-character hex AES-128 key (`spadeKeyHex`).
    /// If the input container is already unencrypted (`enca` box absent), returns `encryptedData` unchanged.
    public static func decrypt(_ encryptedData: Data, hexKey: String) throws -> Data {
        guard let keyBytes = Data(hexString: hexKey.trimmingCharacters(in: .whitespacesAndNewlines)),
              keyBytes.count == 16 else {
            throw Error.invalidKeyHex
        }
        return try decrypt(encryptedData, keyBytes: keyBytes)
    }

    /// Decrypts `encryptedData` using 16-byte raw AES-128 `keyBytes`.
    public static func decrypt(_ encryptedData: Data, keyBytes: Data) throws -> Data {
        guard keyBytes.count == 16 else {
            throw Error.invalidKeyHex
        }

        let layout = IsoBmffReader.parseCencLayout(in: encryptedData)
        guard let encaOffset = layout.encaOffset else {
            // Unencrypted stream (e.g. share/track fallback) — pass through untouched.
            return encryptedData
        }
        guard let sencOffset = layout.sencOffset,
              !layout.sampleSizes.isEmpty,
              !layout.chunkOffsets.isEmpty,
              !layout.sampleToChunks.isEmpty else {
            throw Error.malformedSampleTable
        }

        // Compute exact byte offset of every audio sample inside `mdat` in O(samples) time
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

            var constantIV16 = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                                UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)(
                0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
            )
            let hasConstantIV: Bool
            if ivSize == 0, let constantIV = layout.constantIV, (constantIV.count == 8 || constantIV.count == 16) {
                withUnsafeMutableBytes(of: &constantIV16) { dst in
                    _ = constantIV.copyBytes(to: dst)
                }
                hasConstantIV = true
            } else {
                hasConstantIV = false
            }

            var cursor = sencOffset + 16
            let totalSamples = min(sencCount, sampleOffsets.count)

            try keyBytes.withUnsafeBytes { keyBuffer in
                guard let keyPtr = keyBuffer.baseAddress else { return }

                var iv16 = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)(
                    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
                )

                for idx in 0..<totalSamples {
                    if ivSize > 0 {
                        guard (ivSize == 8 || ivSize == 16), cursor + ivSize <= sencEnd else {
                            throw Error.malformedSampleTable
                        }
                        iv16 = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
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
                                    try AesCtrCryptor.decryptContiguousInPlace(
                                        base: basePtr,
                                        offset: sampleStart,
                                        length: sampleLen,
                                        keyPtr: keyPtr,
                                        iv16Ptr: ivBuf.baseAddress!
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

                        var cryptor: CCCryptorRef?
                        let createStatus = withUnsafeBytes(of: &iv16) { ivBuf in
                            CCCryptorCreateWithMode(
                                CCOperation(kCCDecrypt),
                                CCMode(kCCModeCTR),
                                CCAlgorithm(kCCAlgorithmAES),
                                CCPadding(ccNoPadding),
                                ivBuf.baseAddress,
                                keyPtr,
                                kCCKeySizeAES128,
                                nil,
                                0,
                                0,
                                CCModeOptions(kCCModeOptionCTR_BE),
                                &cryptor
                            )
                        }
                        guard createStatus == kCCSuccess, let cryptor else {
                            throw Error.cryptorFailure(.cryptorStatus(createStatus))
                        }
                        defer { CCCryptorRelease(cryptor) }

                        var subPos = sampleStart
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
                                let ptr = basePtr.advanced(by: subPos)
                                var moved = 0
                                let status = CCCryptorUpdate(cryptor, ptr, encBytes, ptr, encBytes, &moved)
                                if status != kCCSuccess {
                                    throw Error.cryptorFailure(.cryptorStatus(status))
                                }
                            }
                            subPos += encBytes
                        }
                    }
                }
            }

            // Restore original sample entry FourCC (`enca` -> `mp4a` / `fLaC`)
            let formatBytes = Array(layout.originalFormat.utf8.prefix(4))
            if formatBytes.count == 4, encaOffset + 8 <= mutableRaw.count {
                for bIdx in 0..<4 {
                    mutableRaw[encaOffset + 4 + bIdx] = formatBytes[bIdx]
                }
            }

            // Neutralize `sinf`, `senc`, `saio`, `saiz` into harmless `free` boxes so chunk offsets never move
            let freeBytes: [UInt8] = [0x66, 0x72, 0x65, 0x65] // "free"
            for typeOffset in layout.neutralizeTypeOffsets where typeOffset + 4 <= mutableRaw.count {
                for bIdx in 0..<4 {
                    mutableRaw[typeOffset + bIdx] = freeBytes[bIdx]
                }
            }
        }

        return output
    }
}
