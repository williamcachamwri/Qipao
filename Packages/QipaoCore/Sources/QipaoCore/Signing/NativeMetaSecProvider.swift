import Foundation
import QipaoNativeBridge

/// 基于官方 arm64 `libMetaSecML.dylib` + 现有 C++17 桥接（`QipaoMetaSecBridge.cpp`）的签名后端。
///
/// - 进程内直接调用，无 IPC、无 HTTP 服务、无额外序列化（仅 C 字符串与 CRLF 头展开）。
/// - 桥接层以全局 `std::mutex` 串行化 SDK 回调，因此本类型可安全地被并发调用。
/// - dylib 句柄由桥接层持有至进程退出（SDK 注册了 ObjC 运行时状态，不可安全卸载）。
public final class NativeMetaSecProvider: QipaoSignatureProvider, @unchecked Sendable {
    public static let backendIdentifier = "native-metasec"

    /// 签名输出缓冲上限（与历史实现一致）。
    static let outputCapacity = 16_384

    /// 初始化校验时使用的固定探测 URL（不会发出网络请求）。
    static let probeURL = URL(string: "https://api.qishui.com/luna/pc/me?aid=386088&app_name=luna_pc")!

    public var backendID: String { Self.backendIdentifier }

    /// 显式指定的 dylib 路径；为 `nil` 时由桥接层按「应用包 → 环境变量 → 源码树」顺序解析。
    private let explicitDylibPath: String?
    private let lock = NSLock()
    private var validatedDeviceIDs: Set<String> = []

    public init(dylibPath: String? = nil) {
        self.explicitDylibPath = dylibPath
    }

    // MARK: QipaoSignatureProvider

    public func prepare(deviceID: String) throws(QipaoSignatureError) {
        let did = deviceID.isEmpty ? "" : deviceID
        if lock.withLock({ validatedDeviceIDs.contains(did) }) {
            return
        }
        try initializeBridge(deviceID: did)

        // 校验：初始化成功不代表能产出合法签名，必须实际签一次。
        do {
            let probe = QipaoSignatureRequest(
                url: Self.probeURL,
                method: "GET",
                headers: ["User-Agent": QipaoConstants.userAgent],
                deviceID: did
            )
            _ = try signSynchronously(probe)
        } catch {
            throw .backendUnavailable(backend: backendID, reason: "初始化校验失败：\(error.localizedDescription)")
        }
        lock.withLock { _ = validatedDeviceIDs.insert(did) }
    }

    public func sign(_ request: QipaoSignatureRequest) async throws(QipaoSignatureError) -> QipaoSignature {
        if Task.isCancelled { throw .cancelled }
        try prepare(deviceID: request.deviceID)
        return try signSynchronously(request)
    }

    // MARK: 同步签名路径（供兼容层与基准测试使用）

    /// 同步执行一次签名；调用方需确保 `prepare(deviceID:)` 已成功或接受首次初始化开销。
    func signSynchronously(_ request: QipaoSignatureRequest) throws(QipaoSignatureError) -> QipaoSignature {
        guard let scheme = request.url.scheme?.lowercased(), scheme == "https",
              let host = request.url.host, !host.isEmpty else {
            throw .invalidInput("URL 必须是带主机名的 HTTPS 地址")
        }
        var crlfParts: [String] = []
        crlfParts.reserveCapacity(request.headers.count * 2)
        for (key, value) in request.headers {
            guard !key.isEmpty, !key.contains(where: \.isNewline), !value.contains(where: \.isNewline) else {
                throw .invalidInput("请求头名称或值包含换行符")
            }
            crlfParts.append(key)
            crlfParts.append(value)
        }
        let crlfInput = crlfParts.joined(separator: "\r\n")

        // 设备号变化时由桥接层快速路径完成 `mgr_set_device_id` 重绑定（仅互斥锁 + 字符串比较）。
        try initializeBridge(deviceID: request.deviceID)

        var outBuffer = [CChar](repeating: 0, count: Self.outputCapacity)
        let written = request.url.absoluteString.withCString { urlPtr in
            crlfInput.withCString { hdrPtr in
                qipao_metasec_sign_http(urlPtr, hdrPtr, &outBuffer, outBuffer.count)
            }
        }
        guard written > 0 else {
            throw .signingFailed(backend: backendID, reason: "qipao_metasec_sign_http 返回 \(written)")
        }

        let raw = String(
            decoding: outBuffer.prefix(Int(written)).map { UInt8(bitPattern: $0) },
            as: UTF8.self
        )
        return try QipaoSignature.validated(Self.parseSignatureLines(raw), backendID: backendID)
    }

    /// 解析桥接层返回的 `名称\r\n值\r\n名称\r\n值…` 成对格式，只保留 `x-` 前缀的签名头。
    static func parseSignatureLines(_ raw: String) -> [String: String] {
        let lines = raw.components(separatedBy: "\r\n").filter { !$0.isEmpty }
        var signed: [String: String] = [:]
        var idx = 0
        while idx + 1 < lines.count {
            let key = lines[idx]
            if key.lowercased().hasPrefix("x-") {
                signed[key] = lines[idx + 1]
            }
            idx += 2
        }
        return signed
    }

    // MARK: 初始化

    private func initializeBridge(deviceID: String) throws(QipaoSignatureError) {
        if let path = explicitDylibPath, !FileManager.default.fileExists(atPath: path) {
            // 显式路径缺失时不回退到其他候选路径，保证行为可预测、可测试。
            throw .backendUnavailable(backend: backendID, reason: "dylib 不存在：\(path)")
        }
        let status: Int32 = deviceID.withCString { didPtr in
            if let path = explicitDylibPath {
                return path.withCString { qipao_metasec_init_status($0, didPtr) }
            }
            return qipao_metasec_init_status(nil, didPtr)
        }
        guard status == Int32(QIPAO_METASEC_INIT_OK.rawValue) else {
            throw .backendUnavailable(backend: backendID, reason: Self.describe(initStatus: status))
        }
    }

    static func describe(initStatus status: Int32) -> String {
        switch UInt32(bitPattern: status) {
        case QIPAO_METASEC_INIT_DYLIB_NOT_FOUND.rawValue: return "未找到 libMetaSecML.dylib"
        case QIPAO_METASEC_INIT_DLOPEN_FAILED.rawValue: return "dlopen 失败（架构或代码签名不匹配）"
        case QIPAO_METASEC_INIT_SYMBOL_MISSING.rawValue: return "缺少 o0o0 / MSBridgeML 导出符号（ABI 不兼容）"
        case QIPAO_METASEC_INIT_VTABLE_INVALID.rawValue: return "o0o0() 派发表无效"
        case QIPAO_METASEC_INIT_CONFIG_FAILED.rawValue: return "SDK 配置初始化失败"
        case QIPAO_METASEC_INIT_CALLBACK_MISSING.rawValue: return "MSBridgeML 未回传 HTTP 签名回调"
        default: return "未知初始化状态 \(status)"
        }
    }
}
