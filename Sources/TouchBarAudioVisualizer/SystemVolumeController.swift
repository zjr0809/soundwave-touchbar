import CoreAudio
import Foundation

enum SystemVolumeController {
    static func outputVolume() -> Float {
        guard let device = defaultOutputDevice() else { return 0 }
        if let value = scalar(device: device, element: kAudioObjectPropertyElementMain) {
            return value
        }
        let channels = (1...2).compactMap {
            scalar(device: device, element: AudioObjectPropertyElement($0))
        }
        guard !channels.isEmpty else { return 0 }
        return channels.reduce(0, +) / Float(channels.count)
    }

    static func setOutputVolume(_ value: Float) {
        guard let device = defaultOutputDevice() else { return }
        let clamped = min(max(value, 0), 1)
        if setScalar(
            device: device,
            element: kAudioObjectPropertyElementMain,
            value: clamped
        ) {
            return
        }
        for channel in 1...2 {
            _ = setScalar(
                device: device,
                element: AudioObjectPropertyElement(channel),
                value: clamped
            )
        }
    }

    private static func defaultOutputDevice() -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &device
        )
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func scalar(
        device: AudioObjectID,
        element: AudioObjectPropertyElement
    ) -> Float? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        let status = AudioObjectGetPropertyData(
            device,
            &address,
            0,
            nil,
            &size,
            &value
        )
        return status == noErr ? value : nil
    }

    @discardableResult
    private static func setScalar(
        device: AudioObjectID,
        element: AudioObjectPropertyElement,
        value: Float
    ) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
        )
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr,
              settable.boolValue else {
            return false
        }
        var mutableValue = value
        let size = UInt32(MemoryLayout<Float>.size)
        return AudioObjectSetPropertyData(
            device,
            &address,
            0,
            nil,
            size,
            &mutableValue
        ) == noErr
    }
}
