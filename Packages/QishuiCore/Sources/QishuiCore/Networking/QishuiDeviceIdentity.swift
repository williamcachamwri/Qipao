import CryptoKit
import Foundation
import QishuiNativeBridge

/// Generates and persists stable ByteDance `device_id` / `iid` identifiers for both GoAPI (`19` digits)
/// and Passport QR authentication (`16`-digit `device_id` + `15`-digit `install_id`, first digit `1-8`, matching `sodam`/`libresoda`).
public struct QishuiDeviceIdentity: Equatable, Sendable, Codable {
    public let deviceID: String
    public let installID: String
    public let passportDeviceID: String
    public let passportInstallID: String
    public let osVersion: String
    public let hostName: String

    private static let defaultsDeviceKey = "local.qishuimac.device_id"
    private static let defaultsInstallKey = "local.qishuimac.install_id"
    private static let defaultsPassportDeviceKey = "local.qishuimac.passport_device_id"
    private static let defaultsPassportInstallKey = "local.qishuimac.passport_install_id"

    public static func current(defaults: UserDefaults = .standard) -> QishuiDeviceIdentity {
        let did: String
        if let saved = defaults.string(forKey: defaultsDeviceKey), saved.count >= 15 {
            did = saved
        } else {
            let generated = derive19DigitID(salt: "did")
            defaults.set(generated, forKey: defaultsDeviceKey)
            did = generated
        }

        let iid: String
        if let saved = defaults.string(forKey: defaultsInstallKey), saved.count >= 15 {
            iid = saved
        } else {
            let generated = derive19DigitID(salt: "iid")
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

        return QishuiDeviceIdentity(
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
        if qishui_read_platform_uuid(&hwBuf, hwBuf.count) {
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
}
