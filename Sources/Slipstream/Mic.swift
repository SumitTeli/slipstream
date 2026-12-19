import CoreAudio
import Foundation
import IOKit

/// Picks a microphone that can actually hear.
struct Mic: Identifiable, Hashable {
    let device: AudioObjectID
    let id: String
    let name: String
    let transport: UInt32

    private static func get<T>(_ o: AudioObjectID, _ s: AudioObjectPropertySelector, _ zero: T) -> T? {
        var a = AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v = zero, n = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(o, &a, 0, nil, &n, $0) } == noErr ? v : nil
    }
    private static func text(_ o: AudioObjectID, _ s: AudioObjectPropertySelector) -> String? {
        get(o, s, nil as Unmanaged<CFString>?)?.map { $0.takeRetainedValue() as String }
    }
    static func all() -> [Mic] {
        let sys = AudioObjectID(kAudioObjectSystemObject)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var n: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var s = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &size) == noErr, size > 0,
                  let uid = text(id, kAudioDevicePropertyDeviceUID), let name = text(id, kAudioObjectPropertyName) else { return nil }
            return Mic(device: id, id: uid, name: name, transport: get(id, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0)
        }
    }
    /// The chosen microphone, else the Mac's default, unless that is the built-in one behind a closed lid.
    static func pick() -> Mic? {
        let mics = all()
        if let want = Settings.store.string(forKey: "mic"), let m = mics.first(where: { $0.id == want }) { return m }
        let id = get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice, AudioObjectID(0))
        let usual = mics.first { $0.device == id }
        guard usual == nil || usual?.transport == kAudioDeviceTransportTypeBuiltIn && lidClosed else { return usual }
        let real = [kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeThunderbolt]
        return mics.first { real.contains($0.transport) } ?? usual
    }
    /// Apple laptops disconnect the built-in microphone when the lid is shut.
    static var lidClosed: Bool {
        let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(s) }
        return IORegistryEntryCreateCFProperty(s, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool ?? false
    }
}
