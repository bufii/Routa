import Foundation
import IOBluetooth

/// Controla la cancel·lació de soroll dels auriculars pel canal Bluetooth de Sony.
/// Protocol no oficial, documentat per Gadgetbridge i SonyHeadphonesClient. Serveix per a qualsevol
/// model de Sony: en connectar-nos preguntem de totes les maneres conegudes i ens quedem amb la que respon.
/// Tot s'executa al fil principal.
final class Headphones: NSObject, IOBluetoothRFCOMMChannelDelegate {
    enum Noise: Equatable { case cancelling, ambient(level: Int), off }

    /// Com parla de soroll cada model: v1 (WH-1000XM3…) o v2 amb el subtipus 0x15 o 0x17,
    /// i amb un byte de més si té reducció del soroll del vent.
    enum Variant: Equatable {
        case v1(wind: Bool)
        case v2(sub: UInt8, wind: Bool)

        var get: [UInt8] {
            switch self {
            case .v1: return [0x66, 0x02]
            case .v2(let sub, _): return [0x66, sub]
            }
        }

        func set(_ noise: Noise) -> [UInt8] {
            let level: UInt8
            if case .ambient(let l) = noise { level = UInt8(min(max(l, 1), 20)) } else { level = 20 }
            switch self {
            case .v1(let wind):
                let on: UInt8 = noise == .off ? 0 : 0x11, cancelling = noise == .cancelling
                return [0x68, 0x02, on, wind ? 0x02 : 0x00, cancelling ? (wind ? 0x02 : 0x01) : 0x00, 0x01, 0x00,
                        cancelling ? 0 : level]
            case .v2(let sub, let wind):
                let on: UInt8 = noise == .off ? 0 : 1, ambient: UInt8 = { if case .ambient = noise { return 1 }; return 0 }()
                return [0x68, sub, 0x01, on, ambient] + (wind ? [0x02] : []) + [0x00, level]
            }
        }

        /// Llegeix una resposta o un avís de soroll; nil si no n'és cap.
        static func parse(_ p: [UInt8]) -> (Noise, Variant)? {
            guard p.count >= 6, p[0] == 0x67 || p[0] == 0x69 else { return nil }
            switch p[1] {
            case 0x15, 0x17, 0x22:
                guard p.count <= 8 else { return nil }
                let wind = p[1] == 0x17 && p.count == 8
                let ambient = p[1] == 0x22 || (wind ? p[5] == 0x02 && p[4] == 1 : p[4] == 1)
                let noise: Noise = p[3] == 0 ? .off : ambient ? .ambient(level: Int(p[p.count - 1])) : .cancelling
                return (noise, .v2(sub: p[1] == 0x22 ? 0x17 : p[1], wind: wind))
            case 0x02 where p.count == 8:
                let noise: Noise = p[2] == 0 ? .off : p[4] == 0 ? .ambient(level: Int(p[7])) : .cancelling
                return (noise, .v1(wind: p[3] == 0x02))
            default: return nil
            }
        }
    }

    /// Què fan els tocs d'un costat. Els codis són els que anuncien els WF-1000XM5.
    enum Touch: UInt8, CaseIterable, Identifiable {
        case playback = 0x20, noise = 0x35, nothing = 0xFF
        var id: UInt8 { rawValue }
    }

    /// Entre quins modes alterna un toc quan el costat és `.noise`.
    enum Cycle: UInt8, CaseIterable, Identifiable {
        case cancellingAmbientOff = 1, cancellingAmbient, cancellingOff, ambientOff
        var id: UInt8 { rawValue }
    }

    /// Ajustos desats als auriculars; nil mentre no els han comunicat.
    struct Options: Equatable {
        var left: Touch?
        var right: Touch?
        var cycle: Cycle?
        var pauseWhenRemoved: Bool?
        var powerOffWhenRemoved: Bool?
        var speakToChat: Bool?
        var battery: (left: Int, right: Int)?
        var caseBattery: Int?
        /// Auriculars de diadema: una sola bateria.
        var singleBattery: Int?
        /// Si diuen «Noise canceling», «Ambient sound»… en canviar de mode.
        var voiceGuidance: Bool?
        /// Els v1 i els v2 diuen l'avís de veu al revés.
        var v1 = false

        static func == (a: Options, b: Options) -> Bool {
            a.left == b.left && a.right == b.right && a.cycle == b.cycle && a.pauseWhenRemoved == b.pauseWhenRemoved
                && a.powerOffWhenRemoved == b.powerOffWhenRemoved && a.speakToChat == b.speakToChat
                && a.battery?.left == b.battery?.left && a.battery?.right == b.battery?.right && a.caseBattery == b.caseBattery
                && a.singleBattery == b.singleBattery && a.voiceGuidance == b.voiceGuidance
        }

        /// Incorpora una resposta o un avís dels auriculars. Retorna false si no és cap d'aquests ajustos.
        /// `command2`: la trama era del tipus 0x0E, on viuen els avisos de veu.
        mutating func read(_ p: [UInt8], command2: Bool = false) -> Bool {
            guard p.count >= 3 else { return false }
            if command2 {
                // v1: 47 01 01 <estat>; v2: 47 01 <estat> (alguns models hi afegeixen més bytes).
                guard p[0] == 0x47 || p[0] == 0x49, p[1] == 0x01 else { return false }
                if v1 { guard p.count >= 4 else { return false }; voiceGuidance = p[3] == 0x01 }
                else { voiceGuidance = p[2] == 0x00 }
                return true
            }
            switch (p[0], p[1]) {
            case (0xF7, 0x03), (0xF9, 0x03):
                guard p.count == 5, p[2] == 2 else { return false }
                (left, right) = (Touch(rawValue: p[3]), Touch(rawValue: p[4]))
            case (0xFB, 0x03), (0xFD, 0x03):
                guard p.count == 7 else { return false }
                cycle = Cycle(rawValue: p[6])
            case (0xF7, 0x01), (0xF9, 0x01): pauseWhenRemoved = p[2] == 0
            case (0xF7, 0x0C), (0xF9, 0x0C): speakToChat = p[2] == 0
            case (0x27, 0x05), (0x29, 0x05): powerOffWhenRemoved = p[2] == 0x10
            // Bateria: v2 0x23/0x25, v1 0x11/0x13. 0 = aquell auricular no hi és.
            case (0x23, 0x09), (0x25, 0x09), (0x23, 0x01), (0x25, 0x01), (0x11, 0x01), (0x13, 0x01):
                guard p.count >= 6 else { return false }
                battery = (Int(p[2]), Int(p[4]))
            case (0x23, 0x0A), (0x25, 0x0A), (0x11, 0x02), (0x13, 0x02): caseBattery = Int(p[2])
            case (0x23, 0x00), (0x25, 0x00), (0x11, 0x00), (0x13, 0x00): singleBattery = Int(p[2])
            default: return false
            }
            return true
        }
    }

    /// Estat real comunicat pels auriculars.
    /// `tapped`: el canvi el va fer un toc a l'auricular, no l'app.
    var onNoise: ((Noise, _ tapped: Bool) -> Void)?
    var onConnection: ((Bool) -> Void)?
    var onOptions: ((Options) -> Void)?
    /// Després de connectar: si aquests auriculars es deixen canviar el mode de soroll.
    var onNoiseSupport: ((Bool) -> Void)?
    /// Tocs i sensor: només els WF-1000XM5, que són els que hem pogut provar.
    var extras = false
    private var options = Options()
    private(set) var variant: Variant?
    private var pending: Noise?
    private var probed = false

    /// El servei v2 i, per a models antics, el v1.
    private static let services: [[UInt8]] = [
        [0x95, 0x6C, 0x7B, 0x26, 0xD4, 0x9A, 0x4B, 0xA8, 0xB0, 0x3F, 0xB1, 0x7D, 0x39, 0x3C, 0xB6, 0xE2],
        [0x96, 0xCC, 0x20, 0x3E, 0x50, 0x68, 0x46, 0xAD, 0xB3, 0x2D, 0xE3, 0x16, 0xF5, 0xE0, 0x69, 0xBA],
    ]
    private static let getTouch: [UInt8] = [0xF6, 0x03], getCycle: [UInt8] = [0xFA, 0x03]
    private static let getPause: [UInt8] = [0xF6, 0x01], getPower: [UInt8] = [0x26, 0x05]
    private static let getChat: [UInt8] = [0xF6, 0x0C]
    private static let getBattery: [UInt8] = [0x22, 0x09], getCase: [UInt8] = [0x22, 0x0A]

    private var channel: IOBluetoothRFCOMMChannel?
    private var isOpen = false
    private var address: String?
    private var queue: [[UInt8]] = []
    private var inFlight: [UInt8]?
    private var attempts = 0
    private var timer: Timer?
    private var sequence: UInt8 = 0
    private var buffer: [UInt8] = []

    // MARK: Connexió

    /// `address` és l'adreça Bluetooth del dispositiu, o nil per desconnectar.
    func connect(to address: String?) {
        if address == self.address && (address == nil || channel != nil) { return }
        close()
        self.address = address
        if address != nil { open() }
    }

    private func open() {
        guard channel == nil, let address else { return }
        var id: BluetoothRFCOMMChannelID = 0
        guard let device = IOBluetoothDevice(addressString: address), device.isConnected(),
              let record = Self.services.lazy.compactMap({ service -> IOBluetoothSDPServiceRecord? in
                  var bytes = service
                  return device.getServiceRecord(for: IOBluetoothSDPUUID(bytes: &bytes, length: 16))
              }).first,
              record.getRFCOMMChannelID(&id) == kIOReturnSuccess,
              device.openRFCOMMChannelAsync(&channel, withChannelID: id, delegate: self) == kIOReturnSuccess
        else { channel = nil; return retryLater() }
    }

    private func close() {
        timer?.invalidate()
        let old = channel
        channel = nil
        isOpen = false
        (queue, inFlight, buffer, sequence) = ([], nil, [], 0)
        old?.setDelegate(nil)
        old?.close()
        onConnection?(false)
    }

    private func retryLater() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.open() }
    }

    func rfcommChannelOpenComplete(_ c: IOBluetoothRFCOMMChannel!, status: IOReturn) {
        guard status == kIOReturnSuccess else { close(); return retryLater() }
        isOpen = true
        onConnection?(true)
        options = Options()
        (variant, pending, probed) = (nil, nil, false)
        queue = [[0x00, 0x00]]   // la resposta diu si parlen v1 o v2
        sendNext()
        // Si no responen a la salutació, preguntem igualment com els models actuals.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self, self.isOpen, !self.probed else { return }
            self.probe(v1: false)
        }
    }

    func rfcommChannelClosed(_ c: IOBluetoothRFCOMMChannel!) {
        close()
        retryLater()
    }

    // MARK: Ordres

    func set(_ noise: Noise) {
        guard let variant else { pending = noise; return }   // encara no sabem com parlen
        queue.removeAll { $0[0] == 0x68 || $0 == variant.get }
        enqueue(variant.set(noise))
        enqueue(variant.get)   // comprovem que s'ha aplicat de debò
    }

    /// Un cop sabem la versió, preguntem el soroll de totes les maneres i la bateria de tots els tipus.
    private func probe(v1: Bool) {
        guard !probed else { return }
        probed = true
        options.v1 = v1
        let noise: [[UInt8]] = v1 ? [[0x66, 0x02]] : [[0x66, 0x17], [0x66, 0x15]]
        let battery: [[UInt8]] = v1 ? [[0x10, 0x00], [0x10, 0x01], [0x10, 0x02]]
            : [[0x22, 0x00], [0x22, 0x01], Self.getBattery, Self.getCase]
        let extra = extras ? [Self.getTouch, Self.getCycle, Self.getPause, Self.getPower, Self.getChat] : []
        let voice: [[UInt8]] = [v1 ? [0xFF, 0x46, 0x01, 0x01] : [0xFF, 0x46, 0x01]]
        queue += noise + battery + voice + extra
        sendNext()
        // Les respostes arriben just després de cada confirmació: esperem una mica abans de decidir.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.isOpen else { return }
            self.onNoiseSupport?(self.variant != nil)
        }
    }

    /// "Speak-to-Chat" obre el so ambient quan parles (o tusses): trenca l'aïllament.
    func setSpeakToChat(_ on: Bool) { change([0xF8, 0x0C, on ? 0 : 1, 0x01], check: Self.getChat) }

    func setTouch(left: Touch, right: Touch) {
        change([0xF8, 0x03, 0x02, left.rawValue, right.rawValue], check: Self.getTouch)
    }
    func setCycle(_ cycle: Cycle) { change([0xFC, 0x03, 0x01, 0x35, 0x01, 0x00, cycle.rawValue], check: Self.getCycle) }
    func setPauseWhenRemoved(_ on: Bool) { change([0xF8, 0x01, on ? 0 : 1], check: Self.getPause) }
    /// Avisos de veu en canviar de mode. Els v2 ho diuen al revés que els v1 (0 = activat).
    func setVoiceGuidance(_ on: Bool) {
        guard probed else { return }
        if options.v1 { change([0xFF, 0x48, 0x01, 0x01, on ? 1 : 0], check: [0xFF, 0x46, 0x01, 0x01]) }
        else { change([0xFF, 0x48, 0x01, on ? 0 : 1], check: [0xFF, 0x46, 0x01]) }
    }

    func setPowerOffWhenRemoved(_ on: Bool) { change([0x28, 0x05, on ? 0x10 : 0x11, 0x00], check: Self.getPower) }
    func readBattery() {
        guard queue.isEmpty, let variant else { return }
        if case .v1 = variant { [[0x10, 0x00], [0x10, 0x01], [0x10, 0x02]].forEach(enqueue) }
        else { [[0x22, 0x00], [0x22, 0x01], Self.getBattery, Self.getCase].forEach(enqueue) }
    }

    /// Envia un canvi i torna a llegir l'ajust, perquè es vegi el que hi ha de debò.
    private func change(_ payload: [UInt8], check: [UInt8]) {
        enqueue(payload)
        enqueue(check)
    }

    private func enqueue(_ payload: [UInt8]) {
        guard isOpen else { return }
        queue.append(payload)
        sendNext()
    }

    private func sendNext() {
        guard isOpen, inFlight == nil, !queue.isEmpty else { return }
        inFlight = queue.removeFirst()
        attempts = 0
        transmit()
    }

    private func transmit() {
        guard let payload = inFlight else { return }
        guard attempts < 3 else { close(); return retryLater() }
        attempts += 1
        // Les ordres que comencen per 0xFF van en una trama del tipus 0x0E (avisos de veu).
        if payload.first == 0xFF { write(Self.frame(type: 0x0E, sequence: sequence, Array(payload.dropFirst()))) }
        else { write(Self.frame(type: 0x0C, sequence: sequence, payload)) }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in self?.transmit() }
    }

    private func write(_ bytes: [UInt8]) {
        let data = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
        data.initialize(from: bytes, count: bytes.count)
        if channel?.writeAsync(data, length: UInt16(bytes.count), refcon: data) != kIOReturnSuccess {
            data.deallocate()
        }
    }

    func rfcommChannelWriteComplete(_ c: IOBluetoothRFCOMMChannel!, refcon: UnsafeMutableRawPointer!, status: IOReturn) {
        refcon?.deallocate()
    }

    // MARK: Recepció

    func rfcommChannelData(_ c: IOBluetoothRFCOMMChannel!, data: UnsafeMutableRawPointer!, length: Int) {
        for byte in UnsafeRawBufferPointer(start: data, count: length) {
            switch byte {
            case 0x3E: buffer = []
            case 0x3C: receive(buffer); buffer = []
            default: buffer.append(byte)
            }
        }
    }

    private func receive(_ raw: [UInt8]) {
        guard let (type, seq, payload) = Self.parse(raw) else { return }
        if type == 0x01 {
            guard inFlight != nil, seq != sequence else { return }
            sequence = seq
            inFlight = nil
            timer?.invalidate()
            sendNext()
            return
        }
        write(Self.frame(type: 0x01, sequence: 1 - min(seq, 1), []))

        // Resposta a la salutació: 4 bytes = v1, 8 = v2.
        if payload.first == 0x01, payload.count == 4 || payload.count == 8, !probed {
            return probe(v1: payload.count == 4)
        }
        if options.read(payload, command2: type == 0x0E) { onOptions?(options); return }
        if type == 0x0E { return }

        // 0x67 = resposta, 0x69 = avís (p. ex. si toques l'auricular).
        guard let (noise, found) = Variant.parse(payload) else { return }
        if variant == nil {
            variant = found
            if let pending { self.pending = nil; set(pending) }
        }
        guard found == variant else { return }
        let changing = queue.contains { $0[0] == 0x68 } || inFlight?.first == 0x68
        let checking = queue.contains { $0[0] == 0x66 } || inFlight?.first == 0x66
        if changing || (payload[0] == 0x69 && checking) { return }
        onNoise?(noise, payload[0] == 0x69)
    }

    // MARK: Trames

    static func frame(type: UInt8, sequence: UInt8, _ payload: [UInt8]) -> [UInt8] {
        var message: [UInt8] = [type, sequence, 0, 0, 0, UInt8(payload.count)] + payload
        message.append(message.reduce(0, &+))
        let escaped = message.flatMap { (0x3C...0x3E).contains($0) ? [0x3D, $0 & 0xEF] : [$0] }
        return [0x3E] + escaped + [0x3C]
    }

    static func parse(_ raw: [UInt8]) -> (type: UInt8, sequence: UInt8, payload: [UInt8])? {
        var m: [UInt8] = []
        var escaped = false
        for b in raw {
            if escaped { m.append(b | 0x10); escaped = false }
            else if b == 0x3D { escaped = true }
            else { m.append(b) }
        }
        guard m.count >= 7, m.dropLast().reduce(0, &+) == m.last!, Int(m[5]) == m.count - 7 else { return nil }
        return (m[0], m[1], Array(m[6..<(m.count - 1)]))
    }
}
