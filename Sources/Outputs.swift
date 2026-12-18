import AudioToolbox
import CoreAudio
import IOBluetooth

/// Què sona en una sortida: "tot menys…" o "només…", segons `all`.
struct Route: Codable, Equatable {
    var active = false            // la sortida principal sempre ho està
    var all = true                // les apps que no són a `exceptions`
    var exceptions: Set<String> = []

    func includes(_ app: String) -> Bool { all != exceptions.contains(app) }

    mutating func set(_ app: String, included: Bool) {
        if included == all { exceptions.remove(app) } else { exceptions.insert(app) }
    }

    /// Canvia què passa amb la resta d'apps sense tocar les que es veuen a la llista.
    mutating func setRest(_ included: Bool, keeping apps: [String]) {
        let current = apps.filter { includes($0) }
        all = included
        exceptions = included ? Set(apps).subtracting(current) : Set(current)
    }
}

extension OutputDevice {
    static let ownPrefix = "local.xm5eq."

    /// Totes les sortides que macOS deixa triar, sense els dispositius interns de l'app.
    static var all: [OutputDevice] {
        var address = propertyAddress(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { id in
            var selectable = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                                        mScope: kAudioObjectPropertyScopeOutput, mElement: 0)
            var value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &selectable, 0, nil, &size, &value) == noErr, value != 0 else { return nil }
            let device = OutputDevice(id: id)
            return device.uid.isEmpty || device.uid.hasPrefix(ownPrefix) ? nil : device
        }
    }

    func makeDefault() {
        var address = propertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
        var id = id
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                   UInt32(MemoryLayout<AudioObjectID>.size), &id)
    }

    private static var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioObjectPropertyScopeOutput, mElement: 0)
    }

    /// El volum del sistema d'aquesta sortida; nil si no es pot canviar (p. ex. HDMI).
    var volume: Double? {
        var address = Self.volumeAddress
        var value = Float32(0), size = UInt32(MemoryLayout<Float32>.size), settable = DarwinBoolean(false)
        guard AudioObjectIsPropertySettable(id, &address, &settable) == noErr, settable.boolValue,
              AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return Double(value)
    }

    func setVolume(_ volume: Double) {
        var address = Self.volumeAddress
        var value = Float32(min(max(volume, 0), 1))
        AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }

    var isBuiltIn: Bool {
        read(id, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn
    }

    private static var muteAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioObjectPropertyScopeOutput, mElement: 0)
    }

    var muted: Bool {
        var address = Self.muteAddress, value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    func setMuted(_ on: Bool) {
        var address = Self.muteAddress, value = UInt32(on ? 1 : 0)
        AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    /// El retard que declara el dispositiu, en segons. El Bluetooth sol tenir-ne més del que diu.
    var latency: Double {
        func output(_ selector: AudioObjectPropertySelector) -> UInt32 {
            var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeOutput,
                                                     mElement: kAudioObjectPropertyElementMain)
            var value = UInt32(0), size = UInt32(4)
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value)
            return value
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size)
        var streams = [AudioObjectID](repeating: 0, count: Int(size) / 4)
        AudioObjectGetPropertyData(id, &address, 0, nil, &size, &streams)
        let stream = streams.map { read($0, kAudioStreamPropertyLatency, UInt32(0)) }.max() ?? 0
        let frames = output(kAudioDevicePropertyLatency) + output(kAudioDevicePropertySafetyOffset) + stream
        return Double(frames) / max(sampleRate, 1)
    }

    /// La sortida interna del Mac amb uns auriculars endollats a la presa de 3,5 mm.
    var headphoneJack: Bool {
        guard read(id, kAudioDevicePropertyTransportType, UInt32(0)) == kAudioDeviceTransportTypeBuiltIn else { return false }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource, mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var source = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &source) == noErr else { return false }
        return source == 0x6864_706E   // 'hdpn'
    }

    var icon: String {
        switch read(id, kAudioDevicePropertyTransportType, UInt32(0)) {
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        default: return "hifispeaker"
        }
    }
}

/// Auriculars i altaveus Bluetooth enllaçats amb el Mac però no connectats.
struct PairedDevice: Identifiable, Equatable {
    let id: String      // adreça "aa-bb-cc-dd-ee-ff"
    let name: String

    static func disconnected() -> [PairedDevice] {
        ((IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? [])
            .filter { !$0.isConnected() && $0.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) }
            .compactMap { device in device.addressString.map { PairedDevice(id: $0, name: device.name ?? $0) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Connecta un dispositiu enllaçat sense bloquejar la interfície.
final class Connector: NSObject {
    private var done: ((Bool) -> Void)?

    func connect(_ address: String, done: @escaping (Bool) -> Void) {
        self.done = done
        guard let device = IOBluetoothDevice(addressString: address),
              device.openConnection(self) == kIOReturnSuccess else { return finish(false) }
    }

    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) { finish(status == kIOReturnSuccess) }

    private func finish(_ ok: Bool) { done?(ok); done = nil }
}

/// Tot el que cal per fer sonar una sortida.
final class OutputChannel {
    struct Session: Equatable {
        let device: OutputDevice
        let continuous: Bool
        let rest: [AudioObjectID]?              // processos exclosos de "la resta"; nil si no es captura
        let apps: [String: [AudioObjectID]]     // apps amb canal propi
    }

    let equalizer = Equalizer()
    let booster = Booster()
    let isolation = Isolation()
    let rest = Strip()
    let tone = ToneGenerator()
    let delay = DelayLine()
    private let engine = AudioEngine()
    private var strips: [String: Strip] = [:]
    private(set) var running: Session?

    func strip(_ app: String) -> Strip {
        let strip = strips[app] ?? Strip()
        strips[app] = strip
        return strip
    }

    func run(_ session: Session) throws {
        guard session != running else { return }
        running = nil
        var sources: [AudioEngine.Source] = []
        if let excluded = session.rest { sources.append((rest, .allExcept(excluded))) }
        for (app, processes) in session.apps.sorted(by: { $0.key < $1.key }) {
            sources.append((strip(app), .only(processes)))
        }
        try engine.start(outputUID: session.device.uid, sources: sources, equalizer: equalizer, booster: booster,
                         isolation: isolation, tone: tone, delay: delay, continuous: session.continuous)
        running = session
    }

    func stop() {
        engine.stop()
        running = nil
    }
}
