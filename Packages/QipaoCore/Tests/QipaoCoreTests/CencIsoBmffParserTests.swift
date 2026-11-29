import CommonCrypto
import Foundation
import Testing
@testable import QipaoCore

@Suite("ISO-BMFF Box Reader & AES-CTR Bit-Exact Parity")
struct CencIsoBmffParserTests {
    @Test("Passes through unencrypted MP4 container unchanged without throwing")
    func passThroughUnencrypted() throws {
        // Minimal 24-byte `ftyp` box with no `enca` sample entry
        var ftyp = Data([
            0x00, 0x00, 0x00, 0x18,
            0x66, 0x74, 0x79, 0x70, // "ftyp"
            0x4D, 0x34, 0x41, 0x20, // "M4A "
            0x00, 0x00, 0x00, 0x00,
            0x4D, 0x34, 0x41, 0x20,
            0x69, 0x73, 0x6F, 0x6D
        ])
        let copy = ftyp
        let out = try CencMp4Decryptor.decrypt(copy, hexKey: "5a7ffd821d3042c8a21504238f0ad10a")
        #expect(out == ftyp)
        ftyp.append(0x00)
    }

    @Test("AesCtrCryptor.KeystreamContext matches CommonCrypto kCCModeCTR bit-for-bit across multi-4KB batches, unaligned offsets, and 64-bit carry")
    func keystreamContextMatchesCommonCryptoCTRBitExact() throws {
        let key = Data((0..<16).map { UInt8(($0 * 17 + 91) & 0xFF) })
        // Use an IV near UInt64.max in bytes 8..15 to exercise 128-bit counter carry across block 2!
        let ivBytes: [UInt8] = [
            0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x07, 0x18,
            0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE
        ]
        let payloadLen = 11_337 // spans >2 × 4096-byte batches + unaligned tail
        let original = Data((0..<payloadLen).map { UInt8(($0 * 31 + 7) & 0xFF) })

        // Reference CommonCrypto kCCModeCTR | kCCModeOptionCTR_BE encryption
        var refEncrypted = original
        var cryptor: CCCryptorRef?
        let st = key.withUnsafeBytes { keyBuf in
            CCCryptorCreateWithMode(
                CCOperation(kCCEncrypt),
                CCMode(kCCModeCTR),
                CCAlgorithm(kCCAlgorithmAES),
                CCPadding(ccNoPadding),
                ivBytes,
                keyBuf.baseAddress,
                kCCKeySizeAES128,
                nil,
                0,
                0,
                CCModeOptions(kCCModeOptionCTR_BE),
                &cryptor
            )
        }
        #expect(st == kCCSuccess)
        defer { if let cryptor { CCCryptorRelease(cryptor) } }

        var moved = 0
        refEncrypted.withUnsafeMutableBytes { buf in
            _ = CCCryptorUpdate(cryptor, buf.baseAddress, payloadLen, buf.baseAddress, payloadLen, &moved)
        }
        #expect(refEncrypted != original)

        // 1. Full-stream decryption in one call
        let ctx = try AesCtrCryptor.KeystreamContext(key: key)
        var fullDecrypted = refEncrypted
        try fullDecrypted.withUnsafeMutableBytes { mutBuf in
            try ivBytes.withUnsafeBytes { ivBuf in
                try ctx.decryptSliceInPlace(
                    targetPtr: mutBuf.baseAddress!,
                    length: payloadLen,
                    iv16Ptr: ivBuf.baseAddress!,
                    ctrStreamByteOffset: 0
                )
            }
        }
        #expect(fullDecrypted == original)

        // 2. Arbitrary unaligned random-access slices (e.g. subsample / HTTP range boundaries)
        var slicedDecrypted = refEncrypted
        let cuts = [0, 3, 16, 17, 31, 32, 511, 4095, 4096, 4099, 8205, payloadLen]
        try slicedDecrypted.withUnsafeMutableBytes { mutBuf in
            try ivBytes.withUnsafeBytes { ivBuf in
                for i in 0..<(cuts.count - 1) {
                    let s = cuts[i]
                    let len = cuts[i + 1] - s
                    try ctx.decryptSliceInPlace(
                        targetPtr: mutBuf.baseAddress!.advanced(by: s),
                        length: len,
                        iv16Ptr: ivBuf.baseAddress!,
                        ctrStreamByteOffset: s
                    )
                }
            }
        }
        #expect(slicedDecrypted == original)
    }
}
