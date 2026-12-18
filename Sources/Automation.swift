import AppKit
import Carbon.HIToolbox

// MARK: Estil automàtic per app

/// Tipus d'app, per posar-li un estil sense que l'hagis de triar.
enum AppKind: String, CaseIterable, Identifiable {
    case calls, music, spoken, video
    var id: String { rawValue }

    var name: String {
        switch self {
        case .calls: return tr("Trucades i reunions")
        case .music: return tr("Música")
        case .spoken: return tr("Pòdcasts i llibres")
        case .video: return tr("Vídeo")
        }
    }

    var examples: String {
        switch self {
        case .calls: return tr("Zoom, Teams, FaceTime, Discord, WhatsApp…")
        case .music: return tr("Spotify, Música, Tidal, Deezer…")
        case .spoken: return tr("Podcasts, Llibres, Pocket Casts…")
        case .video: return tr("TV, VLC, IINA, QuickTime…")
        }
    }

    /// Estil (índex d'`appStyles`) per defecte.
    var defaultStyle: Int { self == .calls || self == .spoken ? 1 : 0 }

    private static let apps: [String: AppKind] = [
        "us.zoom.xos": .calls, "com.microsoft.teams2": .calls, "com.microsoft.teams": .calls,
        "com.apple.FaceTime": .calls, "com.hnc.Discord": .calls, "com.tinyspeck.slackmacgap": .calls,
        "net.whatsapp.WhatsApp": .calls, "desktop.WhatsApp": .calls, "Cisco-Systems.Spark": .calls,
        "com.cisco.webexmeetingsapp": .calls, "com.skype.skype": .calls, "ru.keepcoder.Telegram": .calls,
        "org.whispersystems.signal-desktop": .calls,
        "com.spotify.client": .music, "com.apple.Music": .music, "com.tidal.desktop": .music,
        "com.deezer.deezer-desktop": .music, "com.amazon.music": .music, "com.apple.iTunes": .music,
        "com.apple.podcasts": .spoken, "com.apple.iBooksX": .spoken, "au.com.shiftyjelly.PocketCasts": .spoken,
        "com.apple.TV": .video, "org.videolan.vlc": .video, "com.colliderli.iina": .video,
        "com.apple.QuickTimePlayerX": .video, "tv.plex.desktop": .video,
    ]

    static func of(_ bundleID: String) -> AppKind? { apps[bundleID] }
}

// MARK: Mode de soroll segons la xarxa

/// Una xarxa on vols un mode de soroll concret. La reconeixem pel router (la seva adreça MAC),
/// que no demana cap permís; el nom el poses tu.
struct NetworkRule: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var mode: String
}

enum Network {
    /// L'identificador del router de la xarxa on ets ara. Tarda una mica: crida-ho fora del fil principal.
    static func current() -> String? {
        guard let route = run("/sbin/route", ["-n", "get", "default"]),
              let gateway = route.split(separator: "\n").first(where: { $0.contains("gateway:") })?
                .split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces),
              let arp = run("/usr/sbin/arp", ["-n", gateway]),
              let mac = arp.split(separator: " ").first(where: { $0.filter { $0 == ":" }.count == 5 })
        else { return nil }
        return String(mac).lowercased()
    }

    private static func run(_ tool: String, _ arguments: [String]) -> String? {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
    }
}

// MARK: Bateria

/// Una de les bateries d'un dispositiu: l'auricular esquerre, el dret, l'estoig o l'única que té.
struct BatteryPart: Equatable {
    let label: String   // "E", "D", "estoig" o ""
    let level: Int

    var text: String {
        switch label {
        case "": return "\(level) %"
        case "E": return tr("E \(level) %")
        case "D": return tr("D \(level) %")
        default: return tr("estoig \(level) %")
        }
    }
    /// Per als avisos: «L'auricular esquerre», «L'estoig»…
    var name: String {
        switch label {
        case "E": return tr("L'auricular esquerre")
        case "D": return tr("L'auricular dret")
        case "estoig": return tr("L'estoig")
        default: return tr("La bateria")
        }
    }
}

extension Array where Element == BatteryPart {
    var text: String { map(\.text).joined(separator: " · ") }
}

enum Batteries {
    /// Bateria dels dispositius Bluetooth connectats, per adreça ("aa-bb-…"). Tarda un segon:
    /// crida-ho fora del fil principal.
    static func read() -> [String: [BatteryPart]] {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return parse(data)
    }

    static func parse(_ data: Data) -> [String: [BatteryPart]] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [:] }
        var result: [String: [BatteryPart]] = [:]
        for section in sections {
            for entry in section["device_connected"] as? [[String: Any]] ?? [] {
                for case let properties as [String: Any] in entry.values {
                    guard let address = properties["device_address"] as? String,
                          case let parts = describe(properties), !parts.isEmpty else { continue }
                    result[address.lowercased().replacingOccurrences(of: ":", with: "-")] = parts
                }
            }
        }
        return result
    }

    private static func describe(_ p: [String: Any]) -> [BatteryPart] {
        func part(_ key: String, _ label: String) -> BatteryPart? {
            guard let raw = p[key] as? String, let value = Int(raw.filter(\.isNumber)), value > 0 else { return nil }
            return BatteryPart(label: label, level: value)
        }
        return [part("device_batteryLevelLeft", "E"), part("device_batteryLevelRight", "D"),
                part("device_batteryLevelMain", ""), part("device_batteryLevel", ""),
                part("device_batteryLevelCase", "estoig")].compactMap { $0 }
    }
}

// MARK: Dreceres de teclat

/// Una combinació de tecles: codi de tecla i modificadors de Carbon.
struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String

    var text: String {
        (modifiers & UInt32(controlKey) != 0 ? "⌃" : "") + (modifiers & UInt32(optionKey) != 0 ? "⌥" : "")
            + (modifiers & UInt32(shiftKey) != 0 ? "⇧" : "") + (modifiers & UInt32(cmdKey) != 0 ? "⌘" : "") + key
    }

    /// Una tecla premuda amb ⌘, ⌃ o ⌥ (sense, qualsevol lletra que escrius la dispararia).
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        var modifiers = 0
        if flags.contains(.command) { modifiers |= cmdKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        let names: [UInt16: String] = [123: "←", 124: "→", 125: "↓", 126: "↑", 49: tr("Espai"), 36: "↩", 51: "⌫",
                                       122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6"]
        guard let key = names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), key: key)
    }

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        (self.keyCode, self.modifiers, self.key) = (keyCode, modifiers, key)
    }
}

/// Dreceres globals. Funcionen encara que l'app no estigui al davant, i no demanen cap permís.
final class HotKeys {
    enum Command: UInt32, CaseIterable, Identifiable {
        case noise = 1, silence, boost, equalizer, night
        var id: UInt32 { rawValue }

        var letter: String {
            switch self {
            case .noise: return "N"
            case .silence: return "S"
            case .boost: return "B"
            case .equalizer: return "E"
            case .night: return "M"
            }
        }

        var name: String {
            switch self {
            case .noise: return tr("Canvia el mode de soroll")
            case .silence: return tr("Silenci (activa/desactiva)")
            case .boost: return tr("Volum extra")
            case .equalizer: return tr("Equalitzador")
            case .night: return tr("Mode nit")
            }
        }

        /// ⌃⌥⌘ i una lletra.
        var standard: Shortcut { Shortcut(keyCode: UInt32(keyCode), modifiers: UInt32(controlKey | optionKey | cmdKey), key: letter) }

        fileprivate var keyCode: Int {
            switch self {
            case .noise: return kVK_ANSI_N
            case .silence: return kVK_ANSI_S
            case .boost: return kVK_ANSI_B
            case .equalizer: return kVK_ANSI_E
            case .night: return kVK_ANSI_M
            }
        }
    }

    var onCommand: ((Command) -> Void)?
    var shortcuts: [Command: Shortcut] = [:]
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?

    func start() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let keys = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            if let command = Command(rawValue: id.id) { DispatchQueue.main.async { keys.onCommand?(command) } }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for command in Command.allCases {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x524F_5554), id: command.rawValue)   // "ROUT"
            let shortcut = shortcuts[command] ?? command.standard
            if RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
            }
        }
    }

    func stop() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

// MARK: Perfils

/// Un conjunt d'ajustos amb nom («Estudiar», «Tren»…) que s'apliquen d'un clic.
struct Profile: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var mode: String
    var preset: String
    var enabled: Bool
    var boosting: Bool
    var boost: Double
    var leveling: Bool
    var nightMode: Bool
    var crossfeed: Bool
}
