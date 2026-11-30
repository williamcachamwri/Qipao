import CommonCrypto
import Foundation
import Testing
@testable import QipaoCore

@Suite("ISO-BMFF Box Reader & AES-CTR Bit-Exact Parity")
struct CencIsoBmffParserTests {
    @Test("Passes through unencrypted MP4 container unchanged without throwing")
    func passThroughUnencrypted() throws {
        // 构造不含加密样本条目的二十四字节最小文件类型盒
        var ftyp = Data([
            0x00, 0x00, 0x00, 0x18,
            0x66, 0x74, 0x79, 0x70, // 文件类型盒四字符标识
            0x4D, 0x34, 0x41, 0x20, // 音频容器主品牌标识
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
        // 在低六十四位逼近上限处构造初始向量以验证一百二十八位跨块进位
        let ivBytes: [UInt8] = [
            0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x07, 0x18,
            0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE
        ]
        let payloadLen = 11_337 // 跨越两个四千零九十六字节批次并附带非对齐尾部残余字节
        let original = Data((0..<payloadLen).map { UInt8(($0 * 31 + 7) & 0xFF) })

        // 使用系统标准大端计数器模式生成参考密文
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

        // 验证整流一次性调用完整解密结果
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

        // 验证任意非对齐随机区间切片解密结果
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
