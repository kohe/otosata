import AudioToolbox
import AVFoundation
import CoreAudio
import Foundation

struct InputDevice: Equatable, Identifiable {
    let id: AudioDeviceID
    let uid: String
    let name: String

    static func available() -> [InputDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              size >= MemoryLayout<AudioDeviceID>.size,
              Int(size) % MemoryLayout<AudioDeviceID>.size == 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        let result = ids.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0.baseAddress!)
        }
        guard result == noErr else { return [] }
        return ids.compactMap(read).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func current() -> InputDevice? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr else { return nil }
        return read(id)
    }

    /// An explicit choice must never silently fall back to a different microphone.
    static func resolve(uid: String, devices: [InputDevice], systemDefault: InputDevice?) -> InputDevice? {
        uid.isEmpty ? systemDefault : devices.first { $0.uid == uid }
    }

    private static func read(_ id: AudioDeviceID) -> InputDevice? {
        guard id != kAudioObjectUnknown, isPublicDevice(id) else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsAlive,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var alive: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &alive) == noErr, alive != 0 else { return nil }
        address.mSelector = kAudioDevicePropertyStreams
        address.mScope = kAudioDevicePropertyScopeInput
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0,
              let uid = stringProperty(kAudioDevicePropertyDeviceUID, on: id), !uid.isEmpty else { return nil }
        return InputDevice(id: id, uid: uid, name: stringProperty(kAudioObjectPropertyName, on: id) ?? "マイク")
    }

    private static func isPublicDevice(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyIsHidden,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var hidden: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(id, &address, 0, nil, &size, &hidden) == noErr, hidden != 0 { return false }
        address.mSelector = kAudioAggregateDevicePropertyComposition
        guard AudioObjectHasProperty(id, &address) else { return true }
        var value: Unmanaged<CFDictionary>?
        size = UInt32(MemoryLayout<Unmanaged<CFDictionary>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr,
              let value else { return true }
        let composition = value.takeRetainedValue() as NSDictionary
        // AVAudioEngine's process-private aggregate is an implementation detail,
        // not a stable microphone choice. User-created public aggregates remain.
        return (composition[kAudioAggregateDeviceIsPrivateKey] as? NSNumber)?.boolValue != true
    }

    private static func stringProperty(_ selector: AudioObjectPropertySelector, on id: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    /// Sets this engine's I/O unit only; never changes the macOS default device.
    func bind(to node: AVAudioInputNode) throws {
        guard let unit = node.audioUnit else { throw RoutingError.noAudioUnit }
        var device = id
        let result = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                          0, &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard result == noErr else { throw RoutingError.property(result) }
        try verifyBinding(to: node)
    }

    func verifyBinding(to node: AVAudioInputNode) throws {
        guard let unit = node.audioUnit else { throw RoutingError.noAudioUnit }
        var actual = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let result = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                          0, &actual, &size)
        guard result == noErr else { throw RoutingError.property(result) }
        guard actual == id else { throw RoutingError.differentDevice }
    }

    private enum RoutingError: LocalizedError {
        case noAudioUnit, property(OSStatus), differentDevice
        var errorDescription: String? {
            switch self {
            case .noAudioUnit: return "マイク入力の接続先を設定できません。"
            case .property(let code): return "選択したマイクに接続できません（エラー \(code)）。"
            case .differentDevice: return "選択したマイクとの接続を確認できません。再接続してください。"
            }
        }
    }
}
