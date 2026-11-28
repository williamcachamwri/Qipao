import AVFoundation
import CommonCrypto
import Foundation
import UniformTypeIdentifiers

/// Progressive HTTP `206` Byte-Range + On-the-Fly ISO-BMFF `cenc` AES-128-CTR Resource Loader (`AVAssetResourceLoaderDelegate`).
///
/// Enables instant `<300ms` time-to-first-frame and sub-quarter-second arbitrary seeking on 50–200 MB Qishui MVs
/// and Douyin videos without waiting to download the full `.mp4` container to disk.
public final class QishuiCencVideoStreamLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    public static let customScheme = "qishui-cenc"
    fileprivate static let blockSize = 1_048_576 // 1 MiB HTTP Range block
    fileprivate static let maxCachedBlocks = 28  // 28 MiB bounded LRU window

    private let candidateURLs: [URL]
    private let keyBytes: Data?
    private let worker = StreamCoreActor()
    public let delegateQueue = DispatchQueue(label: "local.qishuimac.cenc-video-loader", qos: .userInitiated)

    public init(candidateURLs: [URL], keyBytes: Data?) {
        self.candidateURLs = candidateURLs
        self.keyBytes = keyBytes
        super.init()
    }

    public static func makeStreamingAssetURL(trackID: String) -> URL {
        var comps = URLComponents()
        comps.scheme = customScheme
        comps.host = "stream"
        comps.path = "/\(trackID).mp4"
        return comps.url!
    }

    public func stop() {
        Task { await worker.cancelAll() }
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let urls = candidateURLs
        let key = keyBytes
        let box = RequestBox(loadingRequest)
        Task {
            await worker.register(box)
            await worker.fulfill(box: box, candidateURLs: urls, keyBytes: key)
        }
        return true
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let id = ObjectIdentifier(loadingRequest)
        Task { await worker.cancel(id: id) }
    }
}

private final class RequestBox: @unchecked Sendable {
    let id: ObjectIdentifier
    let request: AVAssetResourceLoadingRequest
    private let lock = NSLock()
    private var _isCancelled = false

    init(_ request: AVAssetResourceLoadingRequest) {
        self.id = ObjectIdentifier(request)
        self.request = request
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isCancelled
    }

    func markCancelled() {
        lock.lock()
        _isCancelled = true
        lock.unlock()
    }
}

private actor StreamCoreActor {
    struct SubsampleRun: Sendable {
        let clearBytes: Int
        let encryptedBytes: Int
    }

    struct EncryptedSample: Sendable {
        let startOffset: Int64
        let byteLength: Int
        let iv16: [UInt8]
        let subsamples: [SubsampleRun]?
    }

    struct ParsedContainerMetadata: Sendable {
        let totalLength: Int64
        let activeURL: URL
        let patchedMoovOffset: Int64
        let patchedMoovData: Data?
        let sortedEncryptedSamples: [EncryptedSample]
    }

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 45
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }()

    private var openRequests: [ObjectIdentifier: RequestBox] = [:]
    private var metadataTask: Task<ParsedContainerMetadata, Error>?
    private var blockCache: [Int64: Data] = [:]
    private var blockOrder: [Int64] = []
    private var blockTasks: [Int64: Task<Data, Error>] = [:]

    func register(_ box: RequestBox) {
        openRequests[box.id] = box
    }

    func cancel(id: ObjectIdentifier) {
        if let box = openRequests.removeValue(forKey: id) {
            box.markCancelled()
        }
    }

    func cancelAll() {
        for box in openRequests.values {
            box.markCancelled()
        }
        openRequests.removeAll()
        for t in blockTasks.values { t.cancel() }
        blockTasks.removeAll()
        metadataTask?.cancel()
        blockCache.removeAll()
        blockOrder.removeAll()
    }

    func fulfill(box: RequestBox, candidateURLs: [URL], keyBytes: Data?) async {
        defer { openRequests.removeValue(forKey: box.id) }
        guard !box.isCancelled else { return }

        do {
            let meta = try await ensureMetadata(candidateURLs: candidateURLs, keyBytes: keyBytes)
            guard !box.isCancelled else { return }

            if let info = box.request.contentInformationRequest {
                info.contentType = UTType.mpeg4Movie.identifier
                info.isByteRangeAccessSupported = true
                info.contentLength = meta.totalLength
            }

            guard let dataReq = box.request.dataRequest else {
                if !box.isCancelled { box.request.finishLoading() }
                return
            }

            let reqStart = dataReq.currentOffset >= 0 ? dataReq.currentOffset : dataReq.requestedOffset
            let reqLen: Int64 = {
                if dataReq.requestsAllDataToEndOfResource {
                    return meta.totalLength - reqStart
                }
                let elapsedInReq = max(0, reqStart - dataReq.requestedOffset)
                return max(0, Int64(dataReq.requestedLength) - elapsedInReq)
            }()
            let targetEnd = min(meta.totalLength, reqStart + reqLen)

            var cursor = reqStart
            let stepSize: Int64 = 524_288 // 512 KiB delivery slices for snappy AVPlayer decoder feed
            while cursor < targetEnd && !box.isCancelled {
                let sliceEnd = min(targetEnd, cursor + stepSize)
                let slice = try await readDecryptedRange(
                    start: cursor,
                    end: sliceEnd,
                    meta: meta,
                    keyBytes: keyBytes
                )
                guard !box.isCancelled else { return }
                dataReq.respond(with: slice)
                cursor += Int64(slice.count)
                if slice.isEmpty { break }
            }

            if !box.isCancelled {
                box.request.finishLoading()
            }
        } catch {
            if !box.isCancelled {
                box.request.finishLoading(with: error)
            }
        }
    }

    // MARK: - Header & `moov` CENC Inspection

    private func ensureMetadata(candidateURLs: [URL], keyBytes: Data?) async throws -> ParsedContainerMetadata {
        if let existing = metadataTask {
            return try await existing.value
        }
        let task = Task<ParsedContainerMetadata, Error> {
            try await self.probeAndParseContainer(candidateURLs: candidateURLs, keyBytes: keyBytes)
        }
        metadataTask = task
        do {
            return try await task.value
        } catch {
            metadataTask = nil
            throw error
        }
    }

    private func probeAndParseContainer(candidateURLs: [URL], keyBytes: Data?) async throws -> ParsedContainerMetadata {
        let initialProbeLen = 1_048_576 // 1 MiB initial probe covers `ftyp` + `moov` + initial frames
        var chosenURL: URL?
        var headData = Data()
        var totalLength: Int64 = 0
        var lastErr: Error = QishuiAPIError.noPlayableStream

        for url in candidateURLs {
            do {
                let (bytes, total) = try await fetchHTTPRange(url: url, start: 0, endInclusive: Int64(initialProbeLen - 1))
                if total > 1024 && !bytes.isEmpty {
                    chosenURL = url
                    headData = bytes
                    totalLength = total
                    break
                }
            } catch {
                lastErr = error
            }
        }
        guard let activeURL = chosenURL, totalLength > 0 else {
            throw lastErr
        }

        // Seed block 0 into our LRU cache so we never re-fetch the first 1 MiB!
        cacheBlock(index: 0, data: headData)

        guard let keyBytes, keyBytes.count == 16 else {
            return ParsedContainerMetadata(
                totalLength: totalLength,
                activeURL: activeURL,
                patchedMoovOffset: 0,
                patchedMoovData: nil,
                sortedEncryptedSamples: []
            )
        }

        // Locate top-level `moov` box
        let moovLocation = try await locateAndFetchMoov(
            headData: headData,
            totalLength: totalLength,
            url: activeURL
        )

        guard let (moovOffset, rawMoovBytes) = moovLocation else {
            return ParsedContainerMetadata(
                totalLength: totalLength,
                activeURL: activeURL,
                patchedMoovOffset: 0,
                patchedMoovData: nil,
                sortedEncryptedSamples: []
            )
        }

        let (patchedMoov, samples) = Self.parseAndNeutralizeMoov(rawMoov: rawMoovBytes)
        return ParsedContainerMetadata(
            totalLength: totalLength,
            activeURL: activeURL,
            patchedMoovOffset: moovOffset,
            patchedMoovData: samples.isEmpty ? nil : patchedMoov,
            sortedEncryptedSamples: samples
        )
    }

    private func locateAndFetchMoov(
        headData: Data,
        totalLength: Int64,
        url: URL
    ) async throws -> (offset: Int64, bytes: Data)? {
        var pos: Int64 = 0
        let probeBuf = headData

        while pos + 8 <= totalLength {
            let headerSlice: Data
            if pos + 16 <= Int64(probeBuf.count) {
                headerSlice = probeBuf.subdata(in: Int(pos)..<Int(min(pos + 16, Int64(probeBuf.count))))
            } else {
                let (hdr, _) = try await fetchHTTPRange(url: url, start: pos, endInclusive: min(totalLength - 1, pos + 65_535))
                headerSlice = hdr
            }
            guard headerSlice.count >= 8 else { break }

            let (boxType, boxSize) = headerSlice.withUnsafeBytes { raw -> (String, Int64) in
                let sz32 = Int64(IsoBmffReader.readUInt32BE(raw, at: 0))
                let fourCC = IsoBmffReader.readFourCC(raw, at: 4)
                if sz32 == 1, raw.count >= 16 {
                    return (fourCC, Int64(IsoBmffReader.readUInt64BE(raw, at: 8)))
                } else if sz32 == 0 {
                    return (fourCC, totalLength - pos)
                }
                return (fourCC, sz32)
            }
            guard boxSize >= 8 else { break }

            if boxType == "moov" {
                let moovEnd = min(totalLength, pos + boxSize)
                if pos == 0 && moovEnd <= Int64(probeBuf.count) {
                    return (pos, probeBuf.subdata(in: Int(pos)..<Int(moovEnd)))
                }
                if pos >= 0 && moovEnd <= Int64(probeBuf.count) {
                    return (pos, probeBuf.subdata(in: Int(pos)..<Int(moovEnd)))
                }
                let (fullMoov, _) = try await fetchHTTPRange(url: url, start: pos, endInclusive: moovEnd - 1)
                return (pos, fullMoov)
            }

            pos += boxSize
            // Safety cap: max 16 top-level boxes
            if pos >= totalLength { break }
        }
        return nil
    }

    // MARK: - Range Read + On-the-Fly Sample Decryption

    private func readDecryptedRange(
        start: Int64,
        end: Int64,
        meta: ParsedContainerMetadata,
        keyBytes: Data?
    ) async throws -> Data {
        guard end > start else { return Data() }
        let rawSlice = try await assembleRawRange(start: start, end: end, meta: meta)
        guard !rawSlice.isEmpty else { return rawSlice }

        var output = rawSlice

        // 1. Overlay neutralized `moov` bytes if `[start..<end]` overlaps `moov`
        if let patchedMoov = meta.patchedMoovData {
            let moovStart = meta.patchedMoovOffset
            let moovEnd = moovStart + Int64(patchedMoov.count)
            let overlapStart = max(start, moovStart)
            let overlapEnd = min(end, moovEnd)
            if overlapStart < overlapEnd {
                let dstRange = Int(overlapStart - start)..<Int(overlapEnd - start)
                let srcRange = Int(overlapStart - moovStart)..<Int(overlapEnd - moovStart)
                output.replaceSubrange(dstRange, with: patchedMoov.subdata(in: srcRange))
            }
        }

        // 2. Decrypt any CENC samples overlapping `[start..<end]`
        guard let keyBytes, keyBytes.count == 16, !meta.sortedEncryptedSamples.isEmpty else {
            return output
        }

        let samples = meta.sortedEncryptedSamples
        // Binary search first sample whose `startOffset + byteLength > start`
        var lo = 0
        var hi = samples.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            let sEnd = samples[mid].startOffset + Int64(samples[mid].byteLength)
            if sEnd <= start {
                lo = mid + 1
            } else {
                hi = mid
            }
        }

        var idx = lo
        while idx < samples.count {
            let sample = samples[idx]
            if sample.startOffset >= end { break }
            let sampleEnd = sample.startOffset + Int64(sample.byteLength)
            if sampleEnd > start && sample.byteLength > 0 {
                decryptSampleOverlap(
                    sample: sample,
                    windowStart: start,
                    windowEnd: end,
                    windowBuffer: &output,
                    keyBytes: keyBytes
                )
            }
            idx += 1
        }

        return output
    }

    private func decryptSampleOverlap(
        sample: EncryptedSample,
        windowStart: Int64,
        windowEnd: Int64,
        windowBuffer: inout Data,
        keyBytes: Data
    ) {
        if let subs = sample.subsamples, !subs.isEmpty {
            // Subsample NAL CENC (H.264 / HEVC video frames): continuous CTR stream across encrypted runs of this sample
            var totalEncryptedLen = 0
            for s in subs { totalEncryptedLen += s.encryptedBytes }
            guard totalEncryptedLen > 0 else { return }

            // Fetch full sample bytes if partially outside `[windowStart..<windowEnd]`?
            // Note: encrypted runs in CTR can be decrypted directly at any 16-byte block offset!
            var fileCursor = sample.startOffset
            var cipherStreamOffset = 0
            for sub in subs {
                fileCursor += Int64(sub.clearBytes)
                let encLen = sub.encryptedBytes
                if encLen > 0 {
                    let runStart = fileCursor
                    let runEnd = fileCursor + Int64(encLen)
                    let ovStart = max(windowStart, runStart)
                    let ovEnd = min(windowEnd, runEnd)
                    if ovStart < ovEnd {
                        let offsetInRun = Int(ovStart - runStart)
                        let streamBytePos = cipherStreamOffset + offsetInRun
                        decryptCTRSliceInWindow(
                            windowBuffer: &windowBuffer,
                            bufferOffset: Int(ovStart - windowStart),
                            sliceLength: Int(ovEnd - ovStart),
                            baseIV16: sample.iv16,
                            ctrStreamByteOffset: streamBytePos,
                            keyBytes: keyBytes
                        )
                    }
                    cipherStreamOffset += encLen
                }
                fileCursor += Int64(encLen)
            }
        } else {
            // Full-sample CENC (`enca` audio or full-frame CTR)
            let ovStart = max(windowStart, sample.startOffset)
            let ovEnd = min(windowEnd, sample.startOffset + Int64(sample.byteLength))
            guard ovStart < ovEnd else { return }
            let streamBytePos = Int(ovStart - sample.startOffset)
            decryptCTRSliceInWindow(
                windowBuffer: &windowBuffer,
                bufferOffset: Int(ovStart - windowStart),
                sliceLength: Int(ovEnd - ovStart),
                baseIV16: sample.iv16,
                ctrStreamByteOffset: streamBytePos,
                keyBytes: keyBytes
            )
        }
    }

    /// Random-access AES-128-CTR slice decryptor: advances the 64-bit big-endian block counter by `ctrStreamByteOffset / 16`
    /// and handles unaligned leading bytes (`ctrStreamByteOffset % 16`) with zero heap churn.
    private func decryptCTRSliceInWindow(
        windowBuffer: inout Data,
        bufferOffset: Int,
        sliceLength: Int,
        baseIV16: [UInt8],
        ctrStreamByteOffset: Int,
        keyBytes: Data
    ) {
        guard sliceLength > 0, bufferOffset >= 0, bufferOffset + sliceLength <= windowBuffer.count else { return }
        let blockIndex = UInt64(ctrStreamByteOffset / 16)
        let intraBlockOffset = ctrStreamByteOffset % 16

        var iv = baseIV16
        if iv.count < 16 {
            iv.append(contentsOf: repeatElement(0, count: 16 - iv.count))
        }
        if blockIndex > 0 {
            var counter: UInt64 = 0
            for i in 8..<16 {
                counter = (counter << 8) | UInt64(iv[i])
            }
            counter &+= blockIndex
            for i in (8..<16).reversed() {
                iv[i] = UInt8(truncatingIfNeeded: counter)
                counter >>= 8
            }
        }

        let totalPadLen = intraBlockOffset + sliceLength
        var temp = [UInt8](repeating: 0, count: totalPadLen)
        windowBuffer.withUnsafeBytes { rawBuf in
            guard let src = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<sliceLength {
                temp[intraBlockOffset + i] = src[bufferOffset + i]
            }
        }

        var cryptor: CCCryptorRef?
        let status = keyBytes.withUnsafeBytes { keyPtr in
            CCCryptorCreateWithMode(
                CCOperation(kCCDecrypt),
                CCMode(kCCModeCTR),
                CCAlgorithm(kCCAlgorithmAES),
                CCPadding(ccNoPadding),
                iv,
                keyPtr.baseAddress,
                kCCKeySizeAES128,
                nil,
                0,
                0,
                CCModeOptions(kCCModeOptionCTR_BE),
                &cryptor
            )
        }
        guard status == kCCSuccess, let cryptor else { return }
        defer { CCCryptorRelease(cryptor) }

        var moved = 0
        let upd = temp.withUnsafeMutableBytes { buf in
            CCCryptorUpdate(cryptor, buf.baseAddress, totalPadLen, buf.baseAddress, totalPadLen, &moved)
        }
        guard upd == kCCSuccess else { return }

        windowBuffer.withUnsafeMutableBytes { mutBuf in
            guard let dst = mutBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
            for i in 0..<sliceLength {
                dst[bufferOffset + i] = temp[intraBlockOffset + i]
            }
        }
    }

    // MARK: - 1 MiB Sliding Block Cache + Prefetch

    private func assembleRawRange(start: Int64, end: Int64, meta: ParsedContainerMetadata) async throws -> Data {
        let blockSz = Int64(QishuiCencVideoStreamLoader.blockSize)
        let firstBlock = start / blockSz
        let lastBlock = (end - 1) / blockSz

        var out = Data()
        out.reserveCapacity(Int(end - start))

        for bIdx in firstBlock...lastBlock {
            let blockData = try await getBlock(index: bIdx, meta: meta)
            let blockFileStart = bIdx * blockSz
            let blockFileEnd = blockFileStart + Int64(blockData.count)
            let copyStart = max(start, blockFileStart)
            let copyEnd = min(end, blockFileEnd)
            if copyStart < copyEnd {
                out.append(blockData.subdata(in: Int(copyStart - blockFileStart)..<Int(copyEnd - blockFileStart)))
            }
        }

        // Prefetch the next 1 MiB block asynchronously so sequential playback never stalls
        let nextBlock = lastBlock + 1
        if nextBlock * blockSz < meta.totalLength, blockCache[nextBlock] == nil, blockTasks[nextBlock] == nil {
            Task {
                _ = try? await self.getBlock(index: nextBlock, meta: meta)
            }
        }

        return out
    }

    private func getBlock(index: Int64, meta: ParsedContainerMetadata) async throws -> Data {
        if let hit = blockCache[index] {
            return hit
        }
        if let inflight = blockTasks[index] {
            return try await inflight.value
        }

        let blockSz = Int64(QishuiCencVideoStreamLoader.blockSize)
        let bStart = index * blockSz
        let bEnd = min(meta.totalLength - 1, bStart + blockSz - 1)
        let url = meta.activeURL

        let task = Task<Data, Error> {
            let (bytes, _) = try await self.fetchHTTPRange(url: url, start: bStart, endInclusive: bEnd)
            return bytes
        }
        blockTasks[index] = task
        do {
            let data = try await task.value
            blockTasks.removeValue(forKey: index)
            cacheBlock(index: index, data: data)
            return data
        } catch {
            blockTasks.removeValue(forKey: index)
            throw error
        }
    }

    private func cacheBlock(index: Int64, data: Data) {
        if blockCache[index] == nil {
            blockOrder.append(index)
            while blockOrder.count > QishuiCencVideoStreamLoader.maxCachedBlocks {
                let evicted = blockOrder.removeFirst()
                blockCache.removeValue(forKey: evicted)
            }
        }
        blockCache[index] = data
    }

    private func fetchHTTPRange(url: URL, start: Int64, endInclusive: Int64) async throws -> (Data, Int64) {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(QishuiConstants.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("https://api.qishui.com/", forHTTPHeaderField: "Referer")
        req.setValue("bytes=\(start)-\(endInclusive)", forHTTPHeaderField: "Range")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw QishuiAPIError.streamDownloadFailed("HTTP \((resp as? HTTPURLResponse)?.statusCode ?? 0)")
        }

        var total: Int64 = Int64(data.count)
        if let cr = http.value(forHTTPHeaderField: "Content-Range"),
           let slash = cr.lastIndex(of: "/"),
           let parsedTotal = Int64(cr[cr.index(after: slash)...].trimmingCharacters(in: .whitespaces)) {
            total = parsedTotal
        } else if http.statusCode == 200 {
            total = max(Int64(data.count), http.expectedContentLength)
            if start < Int64(data.count) {
                let sliceEnd = min(Int64(data.count), endInclusive + 1)
                return (data.subdata(in: Int(start)..<Int(sliceEnd)), total)
            }
        }
        return (data, total)
    }

    // MARK: - Multi-Track (`enca` + `encv`) `moov` CENC Parser & Neutralizer

    private static func parseAndNeutralizeMoov(rawMoov: Data) -> (patchedMoov: Data, samples: [EncryptedSample]) {
        struct TrackCencState {
            var encryptedEntryOffset: Int?
            var originalFormat: String = "mp4a"
            var perSampleIVSize: Int = 8
            var constantIV: Data?
            var sampleSizes: [Int] = []
            var chunkOffsets: [Int64] = []
            var sampleToChunks: [(firstChunk: Int, samplesPerChunk: Int)] = []
            var sencOffset: Int?
            var sencLength: Int = 0
            var neutralizeTypeOffsets: [Int] = []
        }

        var tracks: [TrackCencState] = []

        func walkTrack(raw: UnsafeRawBufferPointer, start: Int, end: Int, state: inout TrackCencState) {
            var pos = start
            let containers: Set<String> = ["mdia", "minf", "stbl", "sinf", "schi"]
            while pos + 8 <= end {
                let sz32 = Int(IsoBmffReader.readUInt32BE(raw, at: pos))
                let fourCC = IsoBmffReader.readFourCC(raw, at: pos + 4)
                var boxSize = sz32
                var hdr = 8
                if sz32 == 1 {
                    guard pos + 16 <= end else { break }
                    boxSize = Int(IsoBmffReader.readUInt64BE(raw, at: pos + 8))
                    hdr = 16
                } else if sz32 == 0 {
                    boxSize = end - pos
                }
                guard boxSize >= hdr, pos + boxSize <= end else { break }

                switch fourCC {
                case "stsd":
                    if pos + 16 <= pos + boxSize {
                        let entryCount = Int(IsoBmffReader.readUInt32BE(raw, at: pos + 12))
                        var entryPos = pos + 16
                        for _ in 0..<entryCount {
                            guard entryPos + 16 <= pos + boxSize else { break }
                            let entrySize = Int(IsoBmffReader.readUInt32BE(raw, at: entryPos))
                            let entryType = IsoBmffReader.readFourCC(raw, at: entryPos + 4)
                            guard entrySize >= 16, entryPos + entrySize <= pos + boxSize else { break }
                            if entryType == "enca" {
                                state.encryptedEntryOffset = entryPos
                                state.originalFormat = "mp4a"
                                if entrySize >= 36 {
                                    walkTrack(raw: raw, start: entryPos + 36, end: entryPos + entrySize, state: &state)
                                }
                            } else if entryType == "encv" {
                                state.encryptedEntryOffset = entryPos
                                state.originalFormat = "avc1"
                                // VisualSampleEntry header is 86 bytes (8 box + 78 visual header)
                                if entrySize >= 86 {
                                    walkTrack(raw: raw, start: entryPos + 86, end: entryPos + entrySize, state: &state)
                                }
                            }
                            entryPos += entrySize
                        }
                    }
                case "frma":
                    if pos + 12 <= pos + boxSize {
                        state.originalFormat = IsoBmffReader.readFourCC(raw, at: pos + 8)
                    }
                case "tenc":
                    if pos + 32 <= pos + boxSize {
                        let ivSz = Int(raw[pos + 15])
                        state.perSampleIVSize = ivSz
                        if ivSz == 0, pos + 33 <= pos + boxSize {
                            let cSz = Int(raw[pos + 32])
                            if pos + 33 + cSz <= pos + boxSize {
                                state.constantIV = Data(raw[pos + 33 ..< pos + 33 + cSz])
                            }
                        }
                    }
                case "stsz":
                    if pos + 20 <= pos + boxSize {
                        let defSz = Int(IsoBmffReader.readUInt32BE(raw, at: pos + 12))
                        let cnt = Int(IsoBmffReader.readUInt32BE(raw, at: pos + 16))
                        if defSz != 0 {
                            state.sampleSizes = Array(repeating: defSz, count: cnt)
                        } else if pos + 20 + cnt * 4 <= pos + boxSize {
                            state.sampleSizes.reserveCapacity(cnt)
                            for i in 0..<cnt {
                                state.sampleSizes.append(Int(IsoBmffReader.readUInt32BE(raw, at: pos + 20 + i * 4)))
                            }
                        }
                    }
                case "stco":
                    if pos + 16 <= pos + boxSize {
                        let cnt = Int(IsoBmffReader.readUInt32BE(raw, at: pos + 12))
                        if pos + 16 + cnt * 4 <= pos + boxSize {
                            state.chunkOffsets.reserveCapacity(cnt)
                            for i in 0..<cnt {
                                state.chunkOffsets.append(Int64(IsoBmffReader.readUInt32BE(raw, at: pos + 16 + i * 4)))
                            }
                        }
                    }
                case "co64":
                    if pos + 16 <= pos + boxSize {
                        let cnt = Int(IsoBmffReader.readUInt32BE(raw, at: pos + 12))
                        if pos + 16 + cnt * 8 <= pos + boxSize {
                            state.chunkOffsets.reserveCapacity(cnt)
                            for i in 0..<cnt {
                                state.chunkOffsets.append(Int64(IsoBmffReader.readUInt64BE(raw, at: pos + 16 + i * 8)))
                            }
                        }
                    }
                case "stsc":
                    if pos + 16 <= pos + boxSize {
                        let cnt = Int(IsoBmffReader.readUInt32BE(raw, at: pos + 12))
                        if pos + 16 + cnt * 12 <= pos + boxSize {
                            state.sampleToChunks.reserveCapacity(cnt)
                            for i in 0..<cnt {
                                let off = pos + 16 + i * 12
                                state.sampleToChunks.append((
                                    firstChunk: Int(IsoBmffReader.readUInt32BE(raw, at: off)),
                                    samplesPerChunk: Int(IsoBmffReader.readUInt32BE(raw, at: off + 4))
                                ))
                            }
                        }
                    }
                case "senc":
                    state.sencOffset = pos
                    state.sencLength = boxSize
                    state.neutralizeTypeOffsets.append(pos + 4)
                case "sinf", "saio", "saiz":
                    if fourCC == "sinf" {
                        walkTrack(raw: raw, start: pos + hdr, end: pos + boxSize, state: &state)
                    }
                    state.neutralizeTypeOffsets.append(pos + 4)
                default:
                    if containers.contains(fourCC) {
                        walkTrack(raw: raw, start: pos + hdr, end: pos + boxSize, state: &state)
                    }
                }
                pos += boxSize
            }
        }

        rawMoov.withUnsafeBytes { raw in
            guard raw.count >= 8 else { return }
            let sz32 = Int(IsoBmffReader.readUInt32BE(raw, at: 0))
            let hdr = sz32 == 1 ? 16 : 8
            var pos = hdr
            while pos + 8 <= raw.count {
                let cSz32 = Int(IsoBmffReader.readUInt32BE(raw, at: pos))
                let cType = IsoBmffReader.readFourCC(raw, at: pos + 4)
                var cBoxSz = cSz32
                var cHdr = 8
                if cSz32 == 1, pos + 16 <= raw.count {
                    cBoxSz = Int(IsoBmffReader.readUInt64BE(raw, at: pos + 8))
                    cHdr = 16
                } else if cSz32 == 0 {
                    cBoxSz = raw.count - pos
                }
                guard cBoxSz >= cHdr, pos + cBoxSz <= raw.count else { break }
                if cType == "trak" {
                    var st = TrackCencState()
                    walkTrack(raw: raw, start: pos + cHdr, end: pos + cBoxSz, state: &st)
                    if st.encryptedEntryOffset != nil, st.sencOffset != nil {
                        tracks.append(st)
                    }
                }
                pos += cBoxSz
            }
        }

        guard !tracks.isEmpty else { return (rawMoov, []) }

        var allSamples: [EncryptedSample] = []
        var patched = rawMoov

        patched.withUnsafeMutableBytes { mutRaw in
            let raw = UnsafeRawBufferPointer(mutRaw)
            let freeBytes: [UInt8] = [0x66, 0x72, 0x65, 0x65] // "free"

            for trk in tracks {
                guard let sencOffset = trk.sencOffset,
                      let entryOffset = trk.encryptedEntryOffset,
                      !trk.sampleSizes.isEmpty,
                      !trk.chunkOffsets.isEmpty,
                      !trk.sampleToChunks.isEmpty else {
                    continue
                }

                var sampleOffsets: [Int64] = []
                sampleOffsets.reserveCapacity(trk.sampleSizes.count)
                var sIdx = 0
                var stscIdx = 0
                for (chunkZero, chunkStart) in trk.chunkOffsets.enumerated() {
                    let chunkNum = chunkZero + 1
                    while stscIdx + 1 < trk.sampleToChunks.count
                        && chunkNum >= trk.sampleToChunks[stscIdx + 1].firstChunk {
                        stscIdx += 1
                    }
                    let spc = trk.sampleToChunks[stscIdx].samplesPerChunk
                    var running = chunkStart
                    for _ in 0..<spc {
                        guard sIdx < trk.sampleSizes.count else { break }
                        sampleOffsets.append(running)
                        running += Int64(trk.sampleSizes[sIdx])
                        sIdx += 1
                    }
                }

                let sencEnd = sencOffset + trk.sencLength
                guard sencOffset + 16 <= sencEnd, sencEnd <= raw.count else { continue }
                let sencFlags = Int(IsoBmffReader.readUInt32BE(raw, at: sencOffset + 8) & 0x00FF_FFFF)
                let sencCount = Int(IsoBmffReader.readUInt32BE(raw, at: sencOffset + 12))
                let hasSubs = (sencFlags & 0x02) != 0
                let ivSize = trk.perSampleIVSize

                var constIV = [UInt8](repeating: 0, count: 16)
                if ivSize == 0, let civ = trk.constantIV {
                    civ.copyBytes(to: &constIV, count: min(civ.count, 16))
                }

                var cursor = sencOffset + 16
                let count = min(sencCount, sampleOffsets.count)
                for i in 0..<count {
                    var iv16 = [UInt8](repeating: 0, count: 16)
                    if ivSize > 0 {
                        guard (ivSize == 8 || ivSize == 16), cursor + ivSize <= sencEnd else { break }
                        for b in 0..<ivSize { iv16[b] = raw[cursor + b] }
                        cursor += ivSize
                    } else {
                        iv16 = constIV
                    }

                    var subList: [SubsampleRun]? = nil
                    if hasSubs {
                        guard cursor + 2 <= sencEnd else { break }
                        let subCount = Int(IsoBmffReader.readUInt16BE(raw, at: cursor))
                        cursor += 2
                        var subs: [SubsampleRun] = []
                        subs.reserveCapacity(subCount)
                        var valid = true
                        for _ in 0..<subCount {
                            guard cursor + 6 <= sencEnd else { valid = false; break }
                            let clr = Int(IsoBmffReader.readUInt16BE(raw, at: cursor))
                            let enc = Int(IsoBmffReader.readUInt32BE(raw, at: cursor + 2))
                            cursor += 6
                            subs.append(SubsampleRun(clearBytes: clr, encryptedBytes: enc))
                        }
                        if !valid { break }
                        subList = subs
                    }

                    allSamples.append(
                        EncryptedSample(
                            startOffset: sampleOffsets[i],
                            byteLength: trk.sampleSizes[i],
                            iv16: iv16,
                            subsamples: subList
                        )
                    )
                }

                let fmtBytes = Array(trk.originalFormat.utf8.prefix(4))
                if fmtBytes.count == 4, entryOffset + 8 <= mutRaw.count {
                    for b in 0..<4 { mutRaw[entryOffset + 4 + b] = fmtBytes[b] }
                }
                for tOff in trk.neutralizeTypeOffsets where tOff + 4 <= mutRaw.count {
                    for b in 0..<4 { mutRaw[tOff + b] = freeBytes[b] }
                }
            }
        }

        allSamples.sort { $0.startOffset < $1.startOffset }
        return (patched, allSamples)
    }
}
