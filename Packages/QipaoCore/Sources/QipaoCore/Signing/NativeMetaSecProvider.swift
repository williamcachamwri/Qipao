import Foundation
import QipaoNativeBridge

/// 基于官方原生动态库与进程内桥接层的应用请求签名提供者
public final class NativeMetaSecProvider: QipaoSignatureProvider, @unchecked Sendable {
    public static let backendIdentifier = "native-metasec"

    /// 签名输出缓冲上限（与历史实现一致）。
    static let outputCapacity = 16_384

    /// 签名后端初始化自检使用的固定探测地址（不发起网络请求）
    static let probeURL = URL(string: "https://api.qishui.com/luna/pc/me?aid=386088&app_name=luna_pc")!

    public var backendID: String { Self.backendIdentifier }

    /// 显式指定的动态库路径，为空时按应用包、环境变量与源码树顺序查找
    private let explicitDylibPath: String?
    private let lock = NSLock()
    private var validatedDeviceIDs: Set<String> = []

    public init(dylibPath: String? = nil) {
        self.explicitDylibPath = dylibPath
    }

    // MARK: - 签名提供者协议实现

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

    // MARK: - 供兼容层与基准测试调用的同步签名路径

    /// 同步执行单次请求签名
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

        // 设备号变更时由桥接层快速重绑定当前签名设备标识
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

    /// 解析桥接层按行返回的键值对并筛选签名请求头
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

    // MARK: - 动态库初始化与自检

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
