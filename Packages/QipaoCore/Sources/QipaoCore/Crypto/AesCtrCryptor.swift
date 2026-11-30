import CommonCrypto
import Foundation

/// 复用单次硬件密钥扩展的高吞吐大端计数器流式解密器
public enum AesCtrCryptor {
    public enum Failure: Error, Equatable {
        case invalidKeyLength(Int)
        case invalidIVLength(Int)
        case cryptorStatus(CCCryptorStatus)
    }

    /// 单密钥可复用流式密钥流生成器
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

        /// 按指定字节偏移对目标内存区执行原地流式异或解密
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

            // 栈上临时分配四千零九十六字节缓冲以实现零堆分配批处理
            try withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 4096) { scratch in
                guard let scratchBase = scratch.baseAddress else { return }
                let scratchRaw = UnsafeMutableRawPointer(scratchBase)

                // 先处理块内未对齐的前导残余字节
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

                // 按四千零九十六字节批次执行硬件加速整块与尾块解密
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

    /// 使用十六字节密钥与初始向量对缓冲区指定区间执行原地解密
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
