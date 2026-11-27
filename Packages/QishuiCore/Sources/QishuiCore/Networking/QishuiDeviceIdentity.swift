import CryptoKit
import Foundation
import QishuiNativeBridge

/// Generates and persists stable 19-digit ByteDance `device_id` and `iid` (`install_id`) identifiers.
public struct QishuiDeviceIdentity: Equatable, Sendable, Codable {
    public let deviceID: String
    public let installID: String
    public let osVersion: String
    public let hostName: String

    private static let defaultsDeviceKey = "local.qishuimac.device_id"
    private static let defaultsInstallKey = "local.qishuimac.install_id"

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

        let ver = ProcessInfo.processInfo.operatingSystemVersion
        let osVer = "\(ver.majorVersion).\(ver.minorVersion).\(ver.patchVersion)"
        let host = Host.current().localizedName ?? ProcessInfo.processInfo.hostName

        return QishuiDeviceIdentity(
            deviceID: did,
            installID: iid,
            osVersion: osVer,
            hostName: host
        )
    }

    private static func derive19DigitID(salt: String) -> String {
        var hwBuf = [CChar](repeating: 0, count: 128)
        let seed: String
        if qishui_read_platform_uuid(&hwBuf, hwBuf.count) {
            seed = String(decoding: hwBuf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        } else {
            seed = UUID().uuidString
        }
        let digest = SHA256.hash(data: Data("\(seed):\(salt)".utf8))
        var value: UInt64 = 0
        for byte in digest.prefix(8) {
            value = (value << 8) | UInt64(byte)
        }
        // Keep inside valid signed 64-bit ByteDance snowflake range (7.1e18 ... 7.6e18)
        let bounded = 7_100_000_000_000_000_000 + (value % 500_000_000_000_000_000)
        return String(bounded)
    }
}
