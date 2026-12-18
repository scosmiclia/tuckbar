import AudioToolbox
import CoreAudio
import Foundation

/// Observe only the system's current output device. No audio stream is opened.
@MainActor
final class AudioMonitor {
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var callback: ((Int?, Signal?) -> Void)?
    private var listeners: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var level = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
    )

    func start(_ update: @escaping (Int?, Signal?) -> Void) {
        stop()
        callback = update
        connect(changed: false)
    }

    func stop() {
        removeListeners()
        callback = nil
    }

    private func removeListeners() {
        for (id, property, listener) in listeners {
            var address = property
            AudioObjectRemovePropertyListenerBlock(id, &address, .main, listener)
        }
        listeners.removeAll()
    }

    private func observe(_ id: AudioObjectID, _ property: AudioObjectPropertyAddress, route: Bool) {
        var address = property
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.callback != nil else { return }
                if route {
                    self.connect(changed: true)
                } else {
                    let level = self.readVolume()
                    self.callback?(level, level.map(Signal.volume))
                }
            }
        }
        if AudioObjectAddPropertyListenerBlock(id, &address, .main, listener) == noErr {
            listeners.append((id, address, listener))
        }
    }

    private func connect(changed: Bool) {
        removeListeners()
        var route = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                               mScope: kAudioObjectPropertyScopeGlobal,
                                               mElement: kAudioObjectPropertyElementMain)
        observe(system, route, route: true)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &route, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { callback?(nil, nil); return }
        if AudioObjectHasProperty(device, &level) { observe(device, level, route: false) }
        callback?(readVolume(), changed ? .output : nil)
    }

    private func readVolume() -> Int? {
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var writable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(device, &level, &writable) == noErr, writable.boolValue,
              AudioObjectGetPropertyData(device, &level, 0, nil, &size, &value) == noErr,
              value.isFinite else { return nil }
        return Int((min(1, max(0, value)) * 100).rounded())
    }

    func setVolume(_ volume: Float) -> Bool {
        guard callback != nil, volume.isFinite else { return false }
        var value = max(0, min(1, volume))
        return AudioObjectSetPropertyData(device, &level, 0, nil, UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }
}
