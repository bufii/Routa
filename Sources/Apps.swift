import AppKit
import CoreAudio

/// Una aplicació que pot fer so, amb tots els seus processos d'àudio.
struct AudioApp: Identifiable, Equatable {
    let id: String
    let name: String
    let path: String
    var processes: [AudioObjectID]
    var playing: Bool

    /// Les aplicacions amb àudio obert, ordenades per nom.
    static func list() -> [AudioApp] {
        var address = propertyAddress(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &objects) == noErr else { return [] }

        var apps: [String: AudioApp] = [:]
        for object in objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size) {
            let pid = read(object, kAudioProcessPropertyPID, pid_t(0))
            guard pid > 0, pid != getpid() else { continue }
            let owner = responsible(for: pid)
            guard let path = bundlePath(owner) ?? bundlePath(pid),
                  !path.hasPrefix("/System/Library/CoreServices"),
                  let bundle = Bundle(path: path), let id = bundle.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier else { continue }
            let playing = read(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0
            let name = FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
            var app = apps[id] ?? AudioApp(id: id, name: name, path: path, processes: [], playing: false)
            app.processes = (app.processes + [object]).sorted()
            app.playing = app.playing || playing
            apps[id] = app
        }
        return apps.values
            .filter { app in
                app.playing || NSRunningApplication.runningApplications(withBundleIdentifier: app.id)
                    .contains { $0.activationPolicy == .regular }
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Safari, per exemple, sona des d'un procés de WebKit: busquem l'app que n'és responsable.
    /// És una funció del sistema sense documentar; si desapareix, fem servir el procés mateix.
    private static func responsible(for pid: pid_t) -> pid_t {
        typealias Function = @convention(c) (pid_t) -> pid_t
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return pid }
        let owner = unsafeBitCast(symbol, to: Function.self)(pid)
        return owner > 0 ? owner : pid
    }

    /// El .app més exterior que conté l'executable.
    private static func bundlePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        guard let end = path.range(of: ".app/") else { return nil }
        return String(path[..<end.lowerBound]) + ".app"
    }
}

/// Ajustos de so d'una aplicació.
struct AppSound: Codable, Equatable {
    var volume = 1.0      // 0...2
    var muted = false
    var style = 0
    static let normal = AppSound()
}

/// Estils per a cada aplicació. Se sumen a la correcció dels auriculars.
let appStyles: [(name: String, bands: [Band])] = [
    ("Normal", []),
    ("Veu clara", [Band(kind: .lowShelf, freq: 150, gain: -5, q: 0.7), Band(kind: .peak, freq: 3000, gain: 4, q: 0.9)]),
    ("Més greus", [Band(kind: .lowShelf, freq: 100, gain: 5, q: 0.7)]),
    ("Suau", [Band(kind: .peak, freq: 3500, gain: -3, q: 0.8), Band(kind: .highShelf, freq: 8000, gain: -5, q: 0.7)]),
]
