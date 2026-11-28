import CommonCrypto
import Foundation

/// High-throughput CommonCrypto `AES-128-CTR` big-endian counter decryptor for ISO/IEC 23001-7 CENC samples.
public enum AesCtrCryptor {
    public enum Failure: Error, Equatable {
        case invalidKeyLength(Int)
        case invalidIVLength(Int)
        case cryptorStatus(CCCryptorStatus)
    }

    /// Decrypts `ciphertext` in-place at `range` inside `buffer` using 16-byte `key` and 8-or-16-byte `iv`.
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
        guard !ranges.isEmpty else { return }

        var iv16 = [UInt8](repeating: 0, count: 16)
        iv.copyBytes(to: &iv16, count: min(iv.count, 16))

        var cryptor: CCCryptorRef?
        let createStatus = key.withUnsafeBytes { keyPtr in
            CCCryptorCreateWithMode(
                CCOperation(kCCDecrypt),
                CCMode(kCCModeCTR),
                CCAlgorithm(kCCAlgorithmAES),
                CCPadding(ccNoPadding),
                iv16,
                keyPtr.baseAddress,
                kCCKeySizeAES128,
                nil,
                0,
                0,
                CCModeOptions(kCCModeOptionCTR_BE),
                &cryptor
            )
        }
        guard createStatus == kCCSuccess, let cryptor else {
            throw Failure.cryptorStatus(createStatus)
        }
        defer { CCCryptorRelease(cryptor) }

        guard let base = buffer.baseAddress else { return }
        for range in ranges where !range.isEmpty {
            let ptr = base.advanced(by: range.lowerBound)
            var moved = 0
            let status = CCCryptorUpdate(cryptor, ptr, range.count, ptr, range.count, &moved)
            if status != kCCSuccess {
                throw Failure.cryptorStatus(status)
            }
        }
    }

    /// Zero-allocation single-range AES-128-CTR decryptor using raw pointers (`kCCModeOptionCTR_BE`).
    @inline(__always)
    static func decryptContiguousInPlace(
        base: UnsafeMutableRawPointer,
        offset: Int,
        length: Int,
        keyPtr: UnsafeRawPointer,
        iv16Ptr: UnsafeRawPointer
    ) throws {
        guard length > 0 else { return }
        var cryptor: CCCryptorRef?
        let createStatus = CCCryptorCreateWithMode(
            CCOperation(kCCDecrypt),
            CCMode(kCCModeCTR),
            CCAlgorithm(kCCAlgorithmAES),
            CCPadding(ccNoPadding),
            iv16Ptr,
            keyPtr,
            kCCKeySizeAES128,
            nil,
            0,
            0,
            CCModeOptions(kCCModeOptionCTR_BE),
            &cryptor
        )
        guard createStatus == kCCSuccess, let cryptor else {
            throw Failure.cryptorStatus(createStatus)
        }
        defer { CCCryptorRelease(cryptor) }

        let ptr = base.advanced(by: offset)
        var moved = 0
        let status = CCCryptorUpdate(cryptor, ptr, length, ptr, length, &moved)
        if status != kCCSuccess {
            throw Failure.cryptorStatus(status)
        }
    }
}
