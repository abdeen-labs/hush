#if os(macOS)
import CoreAudio
import Foundation

/// What the Mac is playing through right now.
nonisolated struct AudioOutputDevice: Equatable, Sendable {
    let id: AudioObjectID
    /// Only the listener hears it: headphones, earbuds, a headset.
    let isPrivateListening: Bool

    static var current: AudioOutputDevice? {
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &deviceID),
              deviceID != kAudioObjectUnknown else { return nil }

        var transport: UInt32 = 0
        _ = read(deviceID, kAudioDevicePropertyTransportType, into: &transport)
        var source: UInt32 = 0
        _ = read(deviceID, kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput, into: &source)
        var terminal: UInt32 = 0
        if let stream = firstOutputStream(of: deviceID) {
            _ = read(stream, kAudioStreamPropertyTerminalType, into: &terminal)
        }
        return AudioOutputDevice(
            id: deviceID,
            isPrivateListening: isPrivateListening(transport: transport, dataSource: source, terminal: terminal)
        )
    }

    /// The headphone jack reports itself through its data source ("hdpn") or
    /// its stream's terminal type. Bluetooth devices often describe
    /// themselves as neither; AirPods and headsets far outnumber Bluetooth
    /// speakers, so those count as headphones unless they say "speaker".
    /// Pure, for tests.
    static func isPrivateListening(transport: UInt32, dataSource: UInt32, terminal: UInt32) -> Bool {
        let headphoneSource: UInt32 = 0x6864_706E // 'hdpn'
        if dataSource == headphoneSource || terminal == kAudioStreamTerminalTypeHeadphones { return true }
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return terminal != kAudioStreamTerminalTypeSpeaker
        default:
            return false
        }
    }

    private static func firstOutputStream(of device: AudioObjectID) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return nil }
        var streams = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr else { return nil }
        return streams.first
    }

    private static func read(
        _ object: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
        into value: inout UInt32
    ) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(object, &address) else { return false }
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }
}

/// Watches the default output device and reports each change on the main
/// queue, with what it was before.
final class AudioOutputMonitor {
    var onChange: ((_ previous: AudioOutputDevice?, _ current: AudioOutputDevice?) -> Void)?
    /// Posted alongside `onChange`, for views that show headphone state.
    nonisolated static let didChange = Notification.Name("dev.abdeen.hush.audioOutputDidChange")

    private var last: AudioOutputDevice?
    private var isRunning = false

    func start() {
        guard !isRunning else { return }
        isRunning = true
        last = AudioOutputDevice.current
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject), &address, .main
        ) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.deviceChanged() }
        }
    }

    private func deviceChanged() {
        let current = AudioOutputDevice.current
        guard current != last else { return }
        let previous = last
        last = current
        onChange?(previous, current)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
#endif
