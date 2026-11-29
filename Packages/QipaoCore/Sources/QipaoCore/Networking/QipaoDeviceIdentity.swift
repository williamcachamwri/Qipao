import CryptoKit
import Foundation
import QipaoNativeBridge
import zlib

/// Generates and persists stable ByteDance `device_id` / `iid` identifiers for both GoAPI
/// (importing registered `DeviceV1` `did`/`iid` when present on macOS)
/// and Passport QR authentication (`16`-digit `device_id` + `15`-digit `install_id`, first digit `1-8`, matching `sodam`/`libresoda`).
public struct QipaoDeviceIdentity: Equatable, Sendable, Codable {
    public let deviceID: String
    public let installID: String
    public let passportDeviceID: String
    public let passportInstallID: String
    public let osVersion: String
    public let hostName: String

    private static let defaultsDeviceKey = "local.qipao.device_id"
    private static let defaultsInstallKey = "local.qipao.install_id"
    private static let defaultsPassportDeviceKey = "local.qipao.passport_device_id"
    private static let defaultsPassportInstallKey = "local.qipao.passport_install_id"

    public static func current(defaults: UserDefaults = .standard) -> QipaoDeviceIdentity {
        let officialPair = (defaults === UserDefaults.standard) ? readOfficialRegisteredDeviceV1() : nil

        let did: String
        if let officialDID = officialPair?.did, officialDID.count >= 14 {
            if defaults.string(forKey: defaultsDeviceKey) != officialDID {
                defaults.set(officialDID, forKey: defaultsDeviceKey)
            }
            did = officialDID
        } else if let saved = defaults.string(forKey: defaultsDeviceKey), saved.count >= 14 {
            did = saved
        } else {
            let generated = deriveFixedDigitID(salt: "did", length: 15)
            defaults.set(generated, forKey: defaultsDeviceKey)
            did = generated
        }

        let iid: String
        if let officialIID = officialPair?.iid, officialIID.count >= 14 {
            if defaults.string(forKey: defaultsInstallKey) != officialIID {
                defaults.set(officialIID, forKey: defaultsInstallKey)
            }
            iid = officialIID
        } else if let saved = defaults.string(forKey: defaultsInstallKey), saved.count >= 14 {
            iid = saved
        } else {
            let generated = deriveFixedDigitID(salt: "iid", length: 15)
            defaults.set(generated, forKey: defaultsInstallKey)
            iid = generated
        }

        let passportDID: String
        if let saved = defaults.string(forKey: defaultsPassportDeviceKey),
           Self.isValidNumericID(saved, length: 16) {
            passportDID = saved
        } else {
            let generated = deriveFixedDigitID(salt: "passport_did", length: 16)
            defaults.set(generated, forKey: defaultsPassportDeviceKey)
            passportDID = generated
        }

        let passportIID: String
        if let saved = defaults.string(forKey: defaultsPassportInstallKey),
           Self.isValidNumericID(saved, length: 15) {
            passportIID = saved
        } else {
            let generated = deriveFixedDigitID(salt: "passport_iid", length: 15)
            defaults.set(generated, forKey: defaultsPassportInstallKey)
            passportIID = generated
        }

        let ver = ProcessInfo.processInfo.operatingSystemVersion
        let osVer = "\(ver.majorVersion).\(ver.minorVersion).\(ver.patchVersion)"
        let host = Host.current().localizedName ?? ProcessInfo.processInfo.hostName

        return QipaoDeviceIdentity(
            deviceID: did,
            installID: iid,
            passportDeviceID: passportDID,
            passportInstallID: passportIID,
            osVersion: osVer,
            hostName: host
        )
    }

    public static func isValidNumericID(_ value: String, length: Int) -> Bool {
        guard value.count == length,
              let first = value.first,
              first != "0" else {
            return false
        }
        return value.utf8.allSatisfy { $0 >= 48 && $0 <= 57 }
    }

    private static func hardwareSeed() -> String {
        var hwBuf = [CChar](repeating: 0, count: 128)
        if qipao_read_platform_uuid(&hwBuf, hwBuf.count) {
            return String(
                decoding: hwBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
                as: UTF8.self
            )
        }
        return UUID().uuidString
    }

    private static func derive19DigitID(salt: String) -> String {
        let seed = hardwareSeed()
        let digest = SHA256.hash(data: Data("\(seed):\(salt)".utf8))
        var value: UInt64 = 0
        for byte in digest.prefix(8) {
            value = (value << 8) | UInt64(byte)
        }
        let bounded = 7_100_000_000_000_000_000 + (value % 500_000_000_000_000_000)
        return String(bounded)
    }

    private static func deriveFixedDigitID(salt: String, length: Int) -> String {
        let seed = hardwareSeed()
        let bytes = Array(SHA256.hash(data: Data("\(seed):\(salt)".utf8)))
        var out = String(1 + Int(bytes[0] % 8))
        var idx = 1
        while out.count < length {
            let b = bytes[idx % bytes.count]
            out.append(Character(UnicodeScalar(48 + Int(b % 10))!))
            idx += 1
        }
        return out
    }

    /// Reads registered `did` & `iid` from `~/Library/Application Support/汽水音乐/DeviceV1` (gzipped JSON) if present.
    private static func readOfficialRegisteredDeviceV1() -> (did: String, iid: String)? {
        guard let appSup = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let fileURL = appSup.appendingPathComponent("汽水音乐/DeviceV1")
        guard let compressed = try? Data(contentsOf: fileURL), compressed.count > 10 else {
            return nil
        }
        guard let decompressed = gunzip(compressed),
              let obj = try? JSONSerialization.jsonObject(with: decompressed) as? [String: Any],
              let did = obj["did"] as? String, did.count >= 14,
              let iid = obj["iid"] as? String, iid.count >= 14 else {
            return nil
        }
        return (did, iid)
    }

    private static func gunzip(_ data: Data) -> Data? {
        guard data.count > 18 else { return nil }
        return data.withUnsafeBytes { rawBuf -> Data? in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return nil }
            var stream = z_stream()
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)
            guard inflateInit2_(&stream, 15 + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                return nil
            }
            defer { inflateEnd(&stream) }
            var output = Data(capacity: data.count * 2)
            var chunk = [UInt8](repeating: 0, count: 4096)
            while true {
                let status = chunk.withUnsafeMutableBufferPointer { buf -> Int32 in
                    stream.next_out = buf.baseAddress
                    stream.avail_out = uInt(buf.count)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunk.count - Int(stream.avail_out)
                if produced > 0 {
                    output.append(chunk, count: produced)
                }
                if status == Z_STREAM_END { break }
                if status != Z_OK { return nil }
            }
            return output
        }
    }
}
