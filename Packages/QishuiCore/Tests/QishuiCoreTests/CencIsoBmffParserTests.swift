import Foundation
import Testing
@testable import QishuiCore

@Suite("ISO-BMFF Box Reader")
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
        let out = try CencMp4Decryptor.decrypt(ftyp, hexKey: "5a7ffd821d3042c8a21504238f0ad10a")
        #expect(out == ftyp)
        ftyp.append(0x00)
    }
}
