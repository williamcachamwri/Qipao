import CoreAudio
import Foundation

struct AudioOutputDeviceItem: Identifiable, Equatable, Sendable {
    let id: AudioDeviceID
    let name: String
    let isCurrentDefault: Bool
}

/// CoreAudio output device monitor and live output route switcher with event-driven in-memory caching
/// so SwiftUI `Menu` / `Popover` evaluation performs zero `AudioObjectGetPropertyData` IPC calls.
@MainActor
enum OutputDeviceMonitor {
    private static var isListening = false
    private static var cachedDeviceIDs: [AudioDeviceID] = []
    private static var cachedDefaultID: AudioDeviceID?
    private static var cachedOutputDevices: [AudioOutputDeviceItem] = []

    /// Invoked on `@MainActor` whenever the system default audio output device changes, passing `(deviceStorageKey, deviceDisplayName)`.
    static var onDefaultDeviceChanged: ((_ deviceKey: String, _ deviceName: String) -> Void)?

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

        if previousDefault != cur, cur != nil {
            let key = currentDeviceStorageKey()
            let name = currentDeviceName()
            onDefaultDeviceChanged?(key, name)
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
