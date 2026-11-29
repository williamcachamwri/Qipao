import CommonCrypto
import Foundation

/// High-throughput CommonCrypto `AES-128-CTR` big-endian counter decryptor for ISO/IEC 23001-7 CENC samples.
///
/// Reuses a single hardware-accelerated `AES-128-ECB` key schedule (`1` `CCCryptorRef` per file/block instead of
/// `25,000` `CCCryptorCreateWithMode` + `CCCryptorRelease` calls per lossless/Hi-Res/Spatial stream) to generate
/// 4 KiB batches of CTR keystream blocks on the stack and XOR 64-bit words directly in-place with zero heap churn.
public enum AesCtrCryptor {
    public enum Failure: Error, Equatable {
        case invalidKeyLength(Int)
        case invalidIVLength(Int)
        case cryptorStatus(CCCryptorStatus)
    }

    /// Reusable single-key AES-128-CTR keystream generator (`1` key expansion total).
    public final class KeystreamContext {
        private var cryptor: CCCryptorRef?

        public init(keyPtr: UnsafeRawPointer, keyLength: Int) throws {
            guard keyLength == kCCKeySizeAES128 else {
                throw Failure.invalidKeyLength(keyLength)
            }
            var ref: CCCryptorRef?
            let status = CCCryptorCreate(
                CCOperation(kCCEncrypt),
                CCAlgorithm(kCCAlgorithmAES),
                CCOptions(kCCOptionECBMode),
                keyPtr,
                kCCKeySizeAES128,
                nil,
                &ref
            )
            guard status == kCCSuccess, let ref else {
                throw Failure.cryptorStatus(status)
            }
            self.cryptor = ref
        }

        public convenience init(key: Data) throws {
            guard key.count == kCCKeySizeAES128 else {
                throw Failure.invalidKeyLength(key.count)
            }
            try self.init(
                keyPtr: key.withUnsafeBytes { $0.baseAddress! },
                keyLength: key.count
            )
        }

        deinit {
            if let cryptor {
                CCCryptorRelease(cryptor)
            }
        }

        /// Decrypts `length` bytes in-place at `targetPtr`, starting at `ctrStreamByteOffset` bytes into the CTR stream
        /// defined by 16-byte big-endian `iv16Ptr` (`ISO/IEC 23001-7` / `kCCModeCTR | kCCModeOptionCTR_BE`).
        @inline(__always)
        public func decryptSliceInPlace(
            targetPtr: UnsafeMutableRawPointer,
            length: Int,
            iv16Ptr: UnsafeRawPointer,
            ctrStreamByteOffset: Int = 0
        ) throws {
            guard length > 0, let cryptor else { return }

            let hiBE = iv16Ptr.loadUnaligned(fromByteOffset: 0, as: UInt64.self)
            let loBE = iv16Ptr.loadUnaligned(fromByteOffset: 8, as: UInt64.self)
            var ctrLo = UInt64(bigEndian: loBE)

            let blockSkip = UInt64(max(0, ctrStreamByteOffset) >> 4)
            let intraBlockOffset = max(0, ctrStreamByteOffset) & 15
            if blockSkip > 0 {
                ctrLo &+= blockSkip
            }

            var dstBytes = targetPtr.assumingMemoryBound(to: UInt8.self)
            var remaining = length

            // 256 AES blocks = 4,096 bytes stack buffer (zero heap allocation)
            try withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 4096) { scratch in
                guard let scratchBase = scratch.baseAddress else { return }
                let scratchRaw = UnsafeMutableRawPointer(scratchBase)

                // 1. Handle unaligned leading partial block (`intraBlockOffset > 0`)
                if intraBlockOffset > 0 {
                    scratchRaw.storeBytes(of: hiBE, toByteOffset: 0, as: UInt64.self)
                    scratchRaw.storeBytes(of: ctrLo.bigEndian, toByteOffset: 8, as: UInt64.self)
                    ctrLo &+= 1

                    var moved = 0
                    let st = CCCryptorUpdate(cryptor, scratchRaw, 16, scratchRaw, 16, &moved)
                    if st != kCCSuccess {
                        throw Failure.cryptorStatus(st)
                    }
                    let take = min(remaining, 16 - intraBlockOffset)
                    for i in 0..<take {
                        dstBytes[i] ^= scratchBase[intraBlockOffset + i]
                    }
                    dstBytes = dstBytes.advanced(by: take)
                    remaining -= take
                }

                // 2. Process full/tail blocks in up-to-4096-byte hardware-AES batches
                while remaining > 0 {
                    let blocksNeeded = min(256, (remaining + 15) >> 4)
                    let batchByteLen = blocksNeeded << 4

                    for b in 0..<blocksNeeded {
                        let off = b << 4
                        scratchRaw.storeBytes(of: hiBE, toByteOffset: off, as: UInt64.self)
                        scratchRaw.storeBytes(of: ctrLo.bigEndian, toByteOffset: off + 8, as: UInt64.self)
                        ctrLo &+= 1
                    }

                    var moved = 0
                    let st = CCCryptorUpdate(cryptor, scratchRaw, batchByteLen, scratchRaw, batchByteLen, &moved)
                    if st != kCCSuccess {
                        throw Failure.cryptorStatus(st)
                    }

                    let bytesToXOR = min(remaining, batchByteLen)
                    let dstRaw = UnsafeMutableRawPointer(dstBytes)
                    let wordCount = bytesToXOR >> 3
                    for w in 0..<wordCount {
                        let byteOff = w << 3
                        let ctWord = dstRaw.loadUnaligned(fromByteOffset: byteOff, as: UInt64.self)
                        let ksWord = scratchRaw.loadUnaligned(fromByteOffset: byteOff, as: UInt64.self)
                        dstRaw.storeBytes(of: ctWord ^ ksWord, toByteOffset: byteOff, as: UInt64.self)
                    }
                    let tailStart = wordCount << 3
                    if tailStart < bytesToXOR {
                        for i in tailStart..<bytesToXOR {
                            dstBytes[i] ^= scratchBase[i]
                        }
                    }

                    dstBytes = dstBytes.advanced(by: bytesToXOR)
                    remaining -= bytesToXOR
                }
            }
        }
    }

    /// Decrypts `ciphertext` in-place at `ranges` inside `buffer` using 16-byte `key` and 8-or-16-byte `iv`.
    public static func decryptInPlace(
        buffer: UnsafeMutableRawBufferPointer,
        ranges: [Range<Int>],
        key: Data,
        iv: Data
    ) throws {
        guard key.count == kCCKeySizeAES128 else {
            throw Failure.invalidKeyLength(key.count)
        }
        guard iv.count == 8 || iv.count == 16 else {
            throw Failure.invalidIVLength(iv.count)
        }
        guard !ranges.isEmpty, let base = buffer.baseAddress else { return }

        var iv16: (UInt64, UInt64) = (0, 0)
        withUnsafeMutableBytes(of: &iv16) { dst in
            _ = iv.copyBytes(to: dst)
        }

        let ctx = try KeystreamContext(key: key)
        var streamOffset = 0
        try withUnsafeBytes(of: &iv16) { ivBuf in
            let ivPtr = ivBuf.baseAddress!
            for range in ranges where !range.isEmpty {
                try ctx.decryptSliceInPlace(
                    targetPtr: base.advanced(by: range.lowerBound),
                    length: range.count,
                    iv16Ptr: ivPtr,
                    ctrStreamByteOffset: streamOffset
                )
                streamOffset += range.count
            }
        }
    }
}
