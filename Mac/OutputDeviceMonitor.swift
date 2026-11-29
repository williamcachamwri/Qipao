import CoreAudio
import Foundation
import Support

struct AudioOutputDeviceItem: Identifiable, Equatable, Sendable {
    let id: AudioDeviceID
    let name: String
    let isCurrentDefault: Bool
}

/// CoreAudio output device monitor, live route switcher, and Bit-Perfect hardware nominal sample-rate controller.
/// Uses event-driven in-memory caching so SwiftUI `Menu` / `Popover` evaluation performs zero `AudioObjectGetPropertyData` IPC calls.
@MainActor
enum OutputDeviceMonitor {
    private static var isListening = false
    private static var cachedDeviceIDs: [AudioDeviceID] = []
    private static var cachedDefaultID: AudioDeviceID?
    private static var cachedOutputDevices: [AudioOutputDeviceItem] = []
    private static var cachedNominalSampleRate: Double?

    private static var observedSampleRateDeviceID: AudioDeviceID?
    private static var sampleRateListenerBlock: AudioObjectPropertyListenerBlock?

    /// Remembers the user's original nominal sample rate per device UID before Qipao switches it for the first time,
    /// allowing clean restoration when Bit-Perfect mode is turned off or when the app quits.
    private static var baselineSampleRatesByDeviceKey: [String: (deviceID: AudioDeviceID, rateHz: Double)] = [:]

    /// Invoked on `@MainActor` whenever the system default audio output device changes, passing `(deviceStorageKey, deviceDisplayName)`.
    static var onDefaultDeviceChanged: ((_ deviceKey: String, _ deviceName: String) -> Void)?

    /// Invoked on `@MainActor` whenever the active output device's hardware nominal sample rate changes.
    static var onSampleRateChanged: ((_ deviceHz: Double) -> Void)?

    private static func ensureInitialized() {
        guard !isListening else { return }
        isListening = true
        reloadCache()

        var devicesAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var defaultAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &devicesAddr,
            DispatchQueue.main
        ) { _, _ in
            MainActor.assumeIsolated {
                reloadCache()
            }
        }

        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defaultAddr,
            DispatchQueue.main
        ) { _, _ in
            MainActor.assumeIsolated {
                reloadCache()
            }
        }
    }

    private static func reloadCache() {
        let previousDefault = cachedDefaultID
        let ids = queryDevices()
        let cur = queryCurrentDefault()
        cachedDeviceIDs = ids
        cachedDefaultID = cur

        var out: [AudioOutputDeviceItem] = []
        out.reserveCapacity(ids.count)
        for devID in ids where hasOutputChannels(devID) {
            guard let name = deviceName(devID), !name.isEmpty else { continue }
            out.append(AudioOutputDeviceItem(id: devID, name: name, isCurrentDefault: devID == cur))
        }
        cachedOutputDevices = out

        if previousDefault != cur {
            attachSampleRateListener(to: cur)
        }
        let latestRate = cur.flatMap { queryNominalSampleRate($0) }
        let previousRate = cachedNominalSampleRate
        cachedNominalSampleRate = latestRate

        if previousDefault != cur, cur != nil {
            let key = currentDeviceStorageKey()
            let name = currentDeviceName()
            onDefaultDeviceChanged?(key, name)
        }
        if let latestRate, previousRate != latestRate {
            onSampleRateChanged?(latestRate)
        }
    }

    private static func attachSampleRateListener(to deviceID: AudioDeviceID?) {
        var rateAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        if let oldID = observedSampleRateDeviceID, let oldBlock = sampleRateListenerBlock {
            AudioObjectRemovePropertyListenerBlock(oldID, &rateAddr, DispatchQueue.main, oldBlock)
        }
        observedSampleRateDeviceID = nil
        sampleRateListenerBlock = nil

        guard let deviceID, deviceID != 0 else { return }
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            MainActor.assumeIsolated {
                guard let cur = cachedDefaultID, let rate = queryNominalSampleRate(cur) else { return }
                if cachedNominalSampleRate != rate {
                    cachedNominalSampleRate = rate
                    onSampleRateChanged?(rate)
                }
            }
        }
        if AudioObjectAddPropertyListenerBlock(deviceID, &rateAddr, DispatchQueue.main, block) == noErr {
            observedSampleRateDeviceID = deviceID
            sampleRateListenerBlock = block
        }
    }

    /// Whether `device` is still one of the machine's audio devices.
    static func isPresent(_ device: AudioDeviceID) -> Bool {
        ensureInitialized()
        return cachedDeviceIDs.contains(device)
    }

    /// The device sound is going to right now.
    static func current() -> AudioDeviceID? {
        ensureInitialized()
        return cachedDefaultID
    }

    static func currentDeviceName() -> String {
        ensureInitialized()
        if let hit = cachedOutputDevices.first(where: \.isCurrentDefault) {
            return hit.name
        }
        guard let cur = cachedDefaultID else { return tr("系统默认输出") }
        return deviceName(cur) ?? tr("系统默认输出")
    }

    /// Stable hardware UID (falling back to device name) used to remember custom 10-band EQ profiles per headphone/speaker.
    static func currentDeviceStorageKey() -> String {
        ensureInitialized()
        if let cur = cachedDefaultID, let uid = deviceUID(cur), !uid.isEmpty {
            return uid
        }
        let name = currentDeviceName()
        return name.isEmpty ? "default-output" : name
    }

    static func availableOutputDevices() -> [AudioOutputDeviceItem] {
        ensureInitialized()
        return cachedOutputDevices
    }

    /// Current hardware nominal sample rate in Hz (e.g. `44100`, `48000`, `96000`, `192000`).
    static func currentNominalSampleRate() -> Double? {
        ensureInitialized()
        if let cachedNominalSampleRate {
            return cachedNominalSampleRate
        }
        guard let cur = cachedDefaultID else { return nil }
        let rate = queryNominalSampleRate(cur)
        cachedNominalSampleRate = rate
        return rate
    }

    /// Returns `true` when the output device uses Bluetooth / Bluetooth LE transport (e.g. AirPods AAC),
    /// where wireless codec negotiation is fixed and switching nominal rates could trigger low-fi HFP telephony mode.
    static func isBluetoothOutputDevice(_ deviceID: AudioDeviceID? = nil) -> Bool {
        ensureInitialized()
        guard let target = deviceID ?? cachedDefaultID else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(target, &address, 0, nil, &size, &transport) == noErr else {
            return false
        }
        return transport == kAudioDeviceTransportTypeBluetooth
            || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    /// Queries the output device's supported nominal sample-rate ranges (`kAudioDevicePropertyAvailableNominalSampleRates`).
    static func availableSampleRateRanges(for deviceID: AudioDeviceID? = nil) -> [BitPerfectSampleRateMatcher.SampleRateRange] {
        ensureInitialized()
        guard let target = deviceID ?? cachedDefaultID else { return [] }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyAvailableNominalSampleRates,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(target, &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioValueRange>.size else {
            return []
        }
        let count = Int(size) / MemoryLayout<AudioValueRange>.size
        var rawRanges = [AudioValueRange](repeating: AudioValueRange(mMinimum: 0, mMaximum: 0), count: count)
        guard AudioObjectGetPropertyData(target, &address, 0, nil, &size, &rawRanges) == noErr else {
            return []
        }
        return rawRanges.map {
            BitPerfectSampleRateMatcher.SampleRateRange(min: $0.mMinimum, max: $0.mMaximum)
        }
    }

    /// Switches the active non-Bluetooth output DAC's hardware nominal sample rate to match `sourceHz`
    /// and awaits hardware clock lock (up to `~165ms`) so `AVAudioEngine` mounts cleanly with zero glitch.
    @discardableResult
    static func applyBitPerfectSampleRate(sourceHz: Double) async -> (deviceHz: Double, didSwitch: Bool) {
        ensureInitialized()
        guard let devID = cachedDefaultID else {
            return (0, false)
        }
        let currentHz = queryNominalSampleRate(devID) ?? cachedNominalSampleRate ?? 0
        guard !isBluetoothOutputDevice(devID) else {
            cachedNominalSampleRate = currentHz > 0 ? currentHz : nil
            return (currentHz, false)
        }

        let ranges = availableSampleRateRanges(for: devID)
        guard let targetHz = BitPerfectSampleRateMatcher.selectTargetSampleRate(
            sourceHz: sourceHz,
            supportedRanges: ranges
        ) else {
            return (currentHz, false)
        }

        if abs(currentHz - targetHz) < 1.0 {
            cachedNominalSampleRate = currentHz
            return (currentHz, false)
        }

        let devKey = deviceUID(devID) ?? "dev-\(devID)"
        if baselineSampleRatesByDeviceKey[devKey] == nil, currentHz >= BitPerfectSampleRateMatcher.minimumHiFiSampleRateHz {
            baselineSampleRatesByDeviceKey[devKey] = (deviceID: devID, rateHz: currentHz)
        }

        guard setNominalSampleRate(targetHz, on: devID) else {
            return (currentHz, false)
        }

        // Wait briefly for external USB DAC / Built-in CoreAudio clock lock before AVAudioEngine starts.
        var settledHz = currentHz
        for _ in 0..<11 {
            try? await Task.sleep(for: .milliseconds(15))
            if let polled = queryNominalSampleRate(devID) {
                settledHz = polled
                if abs(polled - targetHz) < 1.0 {
                    break
                }
            }
        }
        cachedNominalSampleRate = settledHz
        onSampleRateChanged?(settledHz)
        return (settledHz, abs(settledHz - currentHz) >= 1.0)
    }

    /// Restores any output device sample rates modified during the session back to their pre-switch baseline.
    static func restoreBaselineSampleRates() {
        guard !baselineSampleRatesByDeviceKey.isEmpty else { return }
        let entries = baselineSampleRatesByDeviceKey
        baselineSampleRatesByDeviceKey.removeAll()

        let activeIDs = Set(queryDevices())
        for (_, entry) in entries where activeIDs.contains(entry.deviceID) {
            if let nowHz = queryNominalSampleRate(entry.deviceID), abs(nowHz - entry.rateHz) >= 1.0 {
                _ = setNominalSampleRate(entry.rateHz, on: entry.deviceID)
            }
        }
        if let cur = cachedDefaultID, let refreshed = queryNominalSampleRate(cur) {
            cachedNominalSampleRate = refreshed
            onSampleRateChanged?(refreshed)
        }
    }

    @discardableResult
    static func selectDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        var target = deviceID
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let ok = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            size,
            &target
        ) == noErr
        if ok {
            reloadCache()
        }
        return ok
    }

    private static func queryNominalSampleRate(_ deviceID: AudioDeviceID) -> Double? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &rate) == noErr,
              rate > 0 else {
            return nil
        }
        return rate
    }

    private static func setNominalSampleRate(_ rateHz: Double, on deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var isSettable: DarwinBoolean = false
        if AudioObjectIsPropertySettable(deviceID, &address, &isSettable) == noErr, !isSettable.boolValue {
            return false
        }
        var mutableRate: Float64 = rateHz
        let size = UInt32(MemoryLayout<Float64>.size)
        return AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, &mutableRate) == noErr
    }

    private static func hasOutputChannels(_ deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioBufferList>.size else {
            return false
        }
        let rawPtr = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawPtr.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, rawPtr) == noErr else {
            return false
        }
        let bufferList = UnsafeMutableAudioBufferListPointer(rawPtr.assumingMemoryBound(to: AudioBufferList.self))
        var totalChannels: UInt32 = 0
        for buf in bufferList {
            totalChannels += buf.mNumberChannels
        }
        return totalChannels > 0
    }

    private static func deviceName(_ deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfName) == noErr,
              let unwrapped = cfName?.takeUnretainedValue() else {
            return nil
        }
        return unwrapped as String
    }

    private static func deviceUID(_ deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfUID: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfUID) == noErr,
              let unwrapped = cfUID?.takeUnretainedValue() else {
            return nil
        }
        return unwrapped as String
    }

    private static func queryCurrentDefault() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &address, 0, nil, &size, &id) == noErr, id != 0 else {
            return nil
        }
        return id
    }

    private static func queryDevices() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),
                                             &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                         &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }
}
