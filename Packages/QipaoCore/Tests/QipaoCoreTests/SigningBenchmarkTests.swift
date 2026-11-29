import Darwin
import Foundation
import QipaoNativeBridge
import Testing
@testable import QipaoCore

/// 可复现的签名后端基准测试（默认跳过）。
///
/// 运行方式（建议单独进程，以便测得真实冷启动）：
/// ```bash
/// QIPAO_SIGNING_BENCH=1 swift test --filter SigningBenchmark
/// QIPAO_SIGNING_BENCH=1 QIPAO_LIVE_BENCH=1 swift test --filter SigningBenchmark   # 追加真实 API 往返拆分
/// ```
/// 结果以 JSON 打印（前缀 `QIPAO_BENCH_JSON`），并在设置 `QIPAO_BENCH_OUT` 时写入文件。
@Suite("SigningBenchmark：原生 MetaSec 签名性能基准", .serialized)
struct SigningBenchmarkTests {
    static var enabled: Bool { ProcessInfo.processInfo.environment["QIPAO_SIGNING_BENCH"] == "1" }
    static var liveEnabled: Bool { ProcessInfo.processInfo.environment["QIPAO_LIVE_BENCH"] == "1" }

    private static let deviceID = "7481920394817263105"

    // MARK: 采样工具

    private static func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

    private static func cpuTimeNanos() -> UInt64 {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let user = UInt64(usage.ru_utime.tv_sec) * 1_000_000_000 + UInt64(usage.ru_utime.tv_usec) * 1_000
        let sys = UInt64(usage.ru_stime.tv_sec) * 1_000_000_000 + UInt64(usage.ru_stime.tv_usec) * 1_000
        return user + sys
    }

    private static func physFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return kr == KERN_SUCCESS ? info.phys_footprint : 0
    }

    private static func openFileDescriptorCount() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? -1
    }

    private static func percentiles(_ samplesNs: [UInt64]) -> [String: Double] {
        let sorted = samplesNs.sorted()
        func pick(_ p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            let idx = min(sorted.count - 1, Int((p * Double(sorted.count - 1)).rounded()))
            return Double(sorted[idx]) / 1_000.0
        }
        let mean = sorted.isEmpty ? 0 : Double(sorted.reduce(0, +)) / Double(sorted.count) / 1_000.0
        return ["p50_us": pick(0.50), "p95_us": pick(0.95), "p99_us": pick(0.99),
                "min_us": pick(0), "max_us": pick(1), "mean_us": mean]
    }

    private static func request(_ i: Int) -> QipaoSignatureRequest {
        QipaoSignatureRequest(
            url: URL(string: "https://api.qishui.com/luna/pc/me?aid=386088&app_name=luna_pc&device_id=\(deviceID)&n=\(i)")!,
            method: "GET",
            headers: [
                "User-Agent": QipaoConstants.userAgent,
                "Accept": "application/json, text/plain, */*",
                "Cookie": "sessionid=bench_placeholder; ttwid=bench_placeholder"
            ],
            deviceID: deviceID
        )
    }

    // MARK: 基准

    @Test("原生 MetaSec：冷启动、热签名分位数、并发吞吐、CPU、内存、失败率与资源回收", .enabled(if: SigningBenchmarkTests.enabled))
    func nativeMetaSecBenchmark() async throws {
        var report: [String: Any] = [:]
        let hw = ProcessInfo.processInfo
        report["environment"] = [
            "os": hw.operatingSystemVersionString,
            "cpu_count": hw.activeProcessorCount,
            "memory_gb": Double(hw.physicalMemory) / 1_073_741_824.0,
            "arch": "arm64",
            "bridge_already_initialized": qipao_metasec_is_initialized()
        ]

        // 1. 冷启动（dlopen + SDK 配置 + 回调注册 + 一次校验签名）
        let footprintBefore = Self.physFootprintBytes()
        let fdBefore = Self.openFileDescriptorCount()
        let provider = NativeMetaSecProvider()
        let coldStart = Self.now()
        try provider.prepare(deviceID: Self.deviceID)
        let coldNs = Self.now() - coldStart
        let footprintAfterInit = Self.physFootprintBytes()
        report["cold_initialization_ms"] = Double(coldNs) / 1_000_000.0
        report["memory_init_delta_kb"] = (Double(footprintAfterInit) - Double(footprintBefore)) / 1024.0

        // 2. 预热
        for i in 0..<200 { _ = try provider.signSynchronously(Self.request(i)) }

        // 3. 热签名：原生桥接同步路径 vs Provider 异步路径 vs 兼容层（衡量抽象层开销）
        let iterations = 5_000
        var failures = 0
        var bridgeSamples: [UInt64] = []
        bridgeSamples.reserveCapacity(iterations)
        let cpuStart = Self.cpuTimeNanos()
        let wallStart = Self.now()
        for i in 0..<iterations {
            let t0 = Self.now()
            do { _ = try provider.signSynchronously(Self.request(i)) } catch { failures += 1 }
            bridgeSamples.append(Self.now() - t0)
        }
        let wallNs = Self.now() - wallStart
        let cpuNs = Self.cpuTimeNanos() - cpuStart
        report["warm_sync_bridge"] = Self.percentiles(bridgeSamples)
        report["warm_single_thread_cpu_utilization"] = Double(cpuNs) / Double(wallNs)

        var asyncSamples: [UInt64] = []
        asyncSamples.reserveCapacity(iterations)
        for i in 0..<iterations {
            let t0 = Self.now()
            do { _ = try await provider.sign(Self.request(i)) } catch { failures += 1 }
            asyncSamples.append(Self.now() - t0)
        }
        report["warm_async_provider"] = Self.percentiles(asyncSamples)

        let selector = QipaoSignatureBackendSelector(candidates: [provider])
        var selectorSamples: [UInt64] = []
        selectorSamples.reserveCapacity(iterations)
        for i in 0..<iterations {
            let t0 = Self.now()
            do { _ = try await selector.sign(Self.request(i)) } catch { failures += 1 }
            selectorSamples.append(Self.now() - t0)
        }
        report["warm_async_selector"] = Self.percentiles(selectorSamples)

        var legacySamples: [UInt64] = []
        legacySamples.reserveCapacity(iterations)
        for i in 0..<iterations {
            let req = Self.request(i)
            let t0 = Self.now()
            let headers = MetaSecSigner.shared.signHeaders(for: req.url, existingHeaders: req.headers, deviceID: Self.deviceID)
            legacySamples.append(Self.now() - t0)
            if headers.isEmpty { failures += 1 }
        }
        report["warm_legacy_facade"] = Self.percentiles(legacySamples)

        // 4. 并发吞吐（桥接层全局互斥：预期吞吐接近单线程上限，验证无竞争崩溃）
        for workers in [1, 4, 8, 16] {
            let perWorker = 1_000
            let cpu0 = Self.cpuTimeNanos()
            let t0 = Self.now()
            let concurrentFailures = await withTaskGroup(of: Int.self) { group in
                for w in 0..<workers {
                    group.addTask {
                        var workerFailures = 0
                        for i in 0..<perWorker {
                            do { _ = try await provider.sign(Self.request(w * perWorker + i)) }
                            catch { workerFailures += 1 }
                        }
                        return workerFailures
                    }
                }
                var sum = 0
                for await count in group { sum += count }
                return sum
            }
            let elapsed = Self.now() - t0
            let cpu = Self.cpuTimeNanos() - cpu0
            let total = workers * perWorker
            failures += concurrentFailures
            report["concurrent_\(workers)_workers"] = [
                "ops": total,
                "ops_per_sec": Double(total) / (Double(elapsed) / 1_000_000_000.0),
                "cpu_utilization_cores": Double(cpu) / Double(elapsed)
            ]
        }

        // 5. 资源回收：再签 20,000 次后比较内存占用与文件描述符
        let footprintBeforeSoak = Self.physFootprintBytes()
        for i in 0..<20_000 {
            do { _ = try provider.signSynchronously(Self.request(i)) } catch { failures += 1 }
        }
        let footprintAfterSoak = Self.physFootprintBytes()
        report["memory_footprint_after_init_mb"] = Double(footprintAfterInit) / 1_048_576.0
        report["memory_soak_20k_delta_kb"] = (Double(footprintAfterSoak) - Double(footprintBeforeSoak)) / 1024.0
        report["fd_delta"] = Self.openFileDescriptorCount() - fdBefore

        let totalOps = iterations * 4 + (1 + 4 + 8 + 16) * 1_000 + 20_000
        report["total_sign_operations"] = totalOps
        report["failures"] = failures
        report["failure_rate"] = Double(failures) / Double(totalOps)
        report["rust_backend"] = "不适用：libresoda 未以 Rust 实现 X-Helios/X-Medusa，仅委托外部签名服务"

        // 6. 真实 API：拆分签名耗时与网络 + 服务端耗时
        if Self.liveEnabled {
            report["live_api"] = try await Self.liveBreakdown(native: provider)
        }

        #expect(failures == 0)
        Self.emit(report)
    }

    private static func liveBreakdown(native: NativeMetaSecProvider) async throws -> [String: Any] {
        let timing = TimingSignatureProvider(inner: native)
        let suite = UserDefaults(suiteName: "qipao.bench.live")!
        let client = QipaoHTTPClient(
            cookieJar: QipaoCookieJar(loadPersisted: false),
            identity: .current(defaults: suite),
            signatureProvider: timing
        )
        var totals: [UInt64] = []
        var errors = 0
        for i in 0..<15 {
            let t0 = now()
            do {
                _ = try await client.sendRaw(method: "GET", path: "/luna/pc/sug", query: ["q": i % 2 == 0 ? "周杰伦" : "陈奕迅"])
            } catch {
                errors += 1
            }
            totals.append(now() - t0)
        }
        let signs = timing.samples
        let signMean = signs.isEmpty ? 0 : Double(signs.reduce(0, +)) / Double(signs.count) / 1_000.0
        let total = percentiles(totals)
        return [
            "requests": totals.count,
            "errors": errors,
            "end_to_end": total,
            "signing_mean_us": signMean,
            "signing_share_of_mean_request": signMean / max(1, total["mean_us"] ?? 1),
            "ipc_overhead_us": 0
        ]
    }

    private static func emit(_ report: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return }
        print("QIPAO_BENCH_JSON\n\(text)")
        if let out = ProcessInfo.processInfo.environment["QIPAO_BENCH_OUT"] {
            try? data.write(to: URL(fileURLWithPath: out))
        }
    }
}

/// 记录每次签名耗时的包装后端（只记录耗时，不记录签名内容）。
private final class TimingSignatureProvider: QipaoSignatureProvider, @unchecked Sendable {
    private let inner: any QipaoSignatureProvider
    private let lock = NSLock()
    private var recorded: [UInt64] = []

    init(inner: any QipaoSignatureProvider) { self.inner = inner }

    var backendID: String { inner.backendID }
    var samples: [UInt64] {
        lock.withLock { recorded }
    }

    func prepare(deviceID: String) throws(QipaoSignatureError) {
        try inner.prepare(deviceID: deviceID)
    }

    func sign(_ request: QipaoSignatureRequest) async throws(QipaoSignatureError) -> QipaoSignature {
        let t0 = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        defer {
            let dt = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t0
            lock.withLock { recorded.append(dt) }
        }
        return try await inner.sign(request)
    }
}
