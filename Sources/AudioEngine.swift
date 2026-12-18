import CoreAudio
import Foundation

/// Captura l'àudio del Mac amb "process taps" (l'original queda silenciat), el
/// processa i el reprodueix en una sortida. Cada font (una aplicació, o tota la
/// resta) té el seu tap i el seu canal.
final class AudioEngine {
    private static let maxFrames = 16384
    private var taps: [AudioObjectID] = []
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let mix = UnsafeMutablePointer<Float>.allocate(capacity: maxFrames * 2)

    struct Failure: Error { let message: String }
    enum Capture { case allExcept([AudioObjectID]), only([AudioObjectID]) }
    typealias Source = (strip: Strip, capture: Capture)

    /// `continuous`: reprodueix encara que cap app soni (cal per a l'emmascarador).
    func start(outputUID: String, sources: [Source], equalizer: Equalizer, booster: Booster, isolation: Isolation,
               tone: ToneGenerator? = nil, delay: DelayLine? = nil, continuous: Bool) throws {
        stop()
        do {
            let descriptions = sources.map { source in
                switch source.capture {
                // El nostre procés sempre queda fora: faria un bucle.
                case .allExcept(let ids): return CATapDescription(stereoGlobalTapButExcludeProcesses: ownProcess() + ids)
                case .only(let ids): return CATapDescription(stereoMixdownOfProcesses: ids)
                }
            }
            for description in descriptions {
                description.name = "Routa"
                description.isPrivate = true
                description.muteBehavior = .mutedWhenTapped
                var tap = AudioObjectID(kAudioObjectUnknown)
                try check(AudioHardwareCreateProcessTap(description, &tap), tr("crear la captura"))
                taps.append(tap)
            }

            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "Routa",
                kAudioAggregateDeviceUIDKey: OutputDevice.ownPrefix + UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceTapAutoStartKey: !continuous,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: descriptions.map {
                    [kAudioSubTapUIDKey: $0.uuid.uuidString, kAudioSubTapDriftCompensationKey: true] as [String: Any]
                },
            ]
            try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID),
                      tr("crear el dispositiu intern"))

            // Menys mostres per cicle, menys retard: 128 són 2,7 ms a 48 kHz.
            var range = AudioValueRange(mMinimum: 0, mMaximum: 0)
            range = read(deviceID, kAudioDevicePropertyBufferFrameSizeRange, range)
            var frames = UInt32(min(max(128, range.mMinimum), max(range.mMaximum, 128)))
            var address = propertyAddress(kAudioDevicePropertyBufferFrameSize)
            AudioObjectSetPropertyData(deviceID, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &frames)

            let strips = sources.map(\.strip)
            let mix = mix
            let rate = read(deviceID, kAudioDevicePropertyNominalSampleRate, Float64(48000))
            var timebase = mach_timebase_info_data_t()
            mach_timebase_info(&timebase)
            let tick = Double(timebase.numer) / Double(timebase.denom) / 1e9
            try check(AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, nil) { _, input, _, output, time in
                let host = time.pointee.mFlags.contains(.hostTimeValid) ? Double(time.pointee.mHostTime) * tick : nil
                Self.render(input, output, mix, strips, tone, delay, rate, host, equalizer, booster, isolation)
            }, tr("preparar el processament"))
            try check(AudioDeviceStart(deviceID, procID), tr("iniciar l'àudio"))
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if let procID {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
        procID = nil
        if deviceID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(deviceID) }
        deviceID = AudioObjectID(kAudioObjectUnknown)
        taps.forEach { AudioHardwareDestroyProcessTap($0) }
        taps = []
    }

    private static func render(_ input: UnsafePointer<AudioBufferList>,
                               _ output: UnsafeMutablePointer<AudioBufferList>,
                               _ mix: UnsafeMutablePointer<Float>, _ strips: [Strip],
                               _ tone: ToneGenerator?, _ delay: DelayLine?, _ rate: Double, _ host: Double?,
                               _ eq: Equalizer, _ booster: Booster, _ isolation: Isolation) {
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs {
            if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
        }

        // Localitzem on s'escriuen els canals esquerre i dret.
        typealias Target = (data: UnsafeMutablePointer<Float>, stride: Int, frames: Int)
        var left: Target?, right: Target?
        for buffer in outputs {
            let width = Int(buffer.mNumberChannels)
            guard let raw = buffer.mData, width > 0 else { continue }
            let out = raw.assumingMemoryBound(to: Float.self)
            let count = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * width)
            for c in 0..<width {
                if left == nil { left = (out + c, width, count) }
                else if right == nil { right = (out + c, width, count) }
            }
        }
        // Els taps són els últims fluxos d'entrada, en l'ordre en què s'han creat.
        let first = inputs.count - strips.count
        guard let left, first >= 0 else { return }
        let frames = min(left.frames, maxFrames)
        memset(mix, 0, frames * 2 * MemoryLayout<Float>.size)

        for index in first..<inputs.count {
            let buffer = inputs[index]
            let channels = Int(buffer.mNumberChannels)
            guard let raw = buffer.mData, channels > 0 else { continue }
            let samples = raw.assumingMemoryBound(to: Float.self)
            let count = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels))
            strips[index - first].add(samples, channels: channels, to: mix, frames: count)
        }

        tone?.add(to: mix, frames: frames, rate: rate, hostSeconds: host)
        let lag = Int(((delay?.seconds ?? 0) * rate).rounded())

        eq.beginBlock()
        booster.beginBlock()
        isolation.beginBlock()
        for f in 0..<frames {
            let loud = booster.process(eq.process(mix[2 * f], channel: 0), eq.process(mix[2 * f + 1], channel: 1))
            let quiet = isolation.process(loud.0, loud.1)
            let final = delay?.process(quiet.0, quiet.1, delay: lag) ?? quiet
            left.data[f * left.stride] = final.0
            if let right, f < right.frames { right.data[f * right.stride] = final.1 }
        }
    }

    private func ownProcess() -> [AudioObjectID] {
        var address = propertyAddress(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid()
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? [object] : []
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        if status != noErr { throw Failure(message: tr("No s'ha pogut \(step) (error \(status)).")) }
    }
}

// MARK: - Dispositiu de sortida

func propertyAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                               mElement: kAudioObjectPropertyElementMain)
}

func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T) -> T {
    var address = propertyAddress(selector)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    _ = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
    }
    return value
}

struct OutputDevice: Equatable {
    let id: AudioObjectID
    let uid: String
    let name: String
    let modelUID: String
    let sampleRate: Double

    /// CoreAudio identifica els dispositius Bluetooth com "AA-BB-CC-DD-EE-FF:output".
    var bluetoothAddress: String? {
        let address = uid.prefix(17)
        return address.split(separator: "-").count == 6 ? String(address) : nil
    }

    static var current: OutputDevice? {
        let id = read(AudioObjectID(kAudioObjectSystemObject),
                      kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown))
        guard id != kAudioObjectUnknown else { return nil }
        return OutputDevice(id: id)
    }
}

extension OutputDevice {
    init(id: AudioObjectID) {
        self.init(id: id,
                  uid: read(id, kAudioDevicePropertyDeviceUID, "" as CFString) as String,
                  name: read(id, kAudioObjectPropertyName, "" as CFString) as String,
                  modelUID: read(id, kAudioDevicePropertyModelUID, "" as CFString) as String,
                  sampleRate: read(id, kAudioDevicePropertyNominalSampleRate, Float64(48000)))
    }
}
