import AppKit
import AVFoundation
import MediaPlayer

/// Rep els tocs i en fa el que triïs, per a cada costat.
/// El costat de música arriba al Mac com a ordres de reproducció (1 toc = pausa, 2 = següent,
/// 3 = anterior): macOS les dona a l'app que figura que reprodueix, així que, mentre és activat,
/// Routa es fa passar per reproductor. El costat de soroll arriba pel canal de Sony (`tapped`).
final class TapControl {
    enum Action: String, CaseIterable, Identifiable {
        case playPause, next, previous, restart, back, forward, repeatOne, shuffle, volumeUp, volumeDown,
             noise, cancelling, boost, nothing
        var id: String { rawValue }

        var name: String {
            switch self {
            case .next: return tr("Cançó següent")
            case .previous: return tr("Cançó anterior")
            case .restart: return tr("Torna a començar la cançó")
            case .back: return tr("Enrere 10 segons")
            case .forward: return tr("Endavant 10 segons")
            case .repeatOne: return tr("Bucle de la cançó (activa/desactiva)")
            case .shuffle: return tr("Aleatori (activa/desactiva)")
            case .playPause: return tr("Pausa o reprèn")
            case .volumeUp: return tr("Apuja el volum")
            case .volumeDown: return tr("Abaixa el volum")
            case .noise: return tr("Canvia el mode de soroll")
            case .cancelling: return tr("Cancel·lació ↔ ambient")
            case .boost: return tr("Volum extra (activa/desactiva)")
            case .nothing: return tr("Res")
            }
        }

        /// Accions que fa el reproductor; la resta les fa l'app.
        var player: Bool { ![.volumeUp, .volumeDown, .noise, .cancelling, .boost, .nothing].contains(self) }
    }

    enum Side: String, CaseIterable { case left, right
        var name: String { self == .left ? tr("Esquerre") : tr("Dret") }
    }

    struct Gesture: Hashable {
        let side: Side
        let count: Int
        var key: String { "\(side.rawValue).\(count)" }
        var name: String { count == 1 ? tr("\(side.name), 1 toc") : tr("\(side.name), \(count) tocs") }
    }

    /// El que fan els auriculars sense l'app: la base de cada costat.
    static let defaults: [String: Action] = ["right.1": .playPause, "right.2": .next, "right.3": .previous,
                                             "left.1": .noise, "left.2": .nothing, "left.3": .nothing]

    var actions = TapControl.defaults
    /// Quin costat envia les ordres de reproducció.
    var musicSide: Side = .right
    var onAppAction: ((Action) -> Void)?
    var onReceived: ((Gesture, Action) -> Void)?

    func action(_ gesture: Gesture) -> Action { actions[gesture.key] ?? .nothing }
    private(set) var active = false
    private var silence: AVAudioEngine?
    private let scripts = DispatchQueue(label: "xm5eq.scripts")

    func start() {
        guard !active else { return }
        active = true
        let center = MPRemoteCommandCenter.shared()
        handle(center.nextTrackCommand) { [weak self] in self?.music(2) }
        handle(center.previousTrackCommand) { [weak self] in self?.music(3) }
        // 1 toc i el sensor (en treure-te'ls) envien la mateixa ordre: no es poden distingir.
        handle(center.togglePlayPauseCommand) { [weak self] in self?.music(1, "playpause") }
        handle(center.playCommand) { [weak self] in self?.music(1, "play") }
        handle(center.pauseCommand) { [weak self] in self?.music(1, "pause") }
        startSilence()
        claim()
        // Quan Spotify o Música comencen a sonar es queden l'ordre: la recuperem.
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            DistributedNotificationCenter.default().addObserver(self, selector: #selector(reclaim),
                                                                name: .init(name), object: nil)
        }
    }

    func stop() {
        guard active else { return }
        active = false
        let center = MPRemoteCommandCenter.shared()
        for command in [center.nextTrackCommand, center.previousTrackCommand, center.togglePlayPauseCommand,
                        center.playCommand, center.pauseCommand] {
            command.removeTarget(nil)
        }
        DistributedNotificationCenter.default().removeObserver(self)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        silence?.stop()
        silence = nil
    }

    private func handle(_ command: MPRemoteCommand, _ action: @escaping () -> Void) {
        command.isEnabled = true
        command.addTarget { _ in
            DispatchQueue.main.async(execute: action)
            return .success
        }
    }

    private func music(_ count: Int, _ command: String? = nil) {
        let gesture = Gesture(side: musicSide, count: count), action = action(gesture)
        onReceived?(gesture, action)
        // Pausa o reprèn: reenviem l'ordre exacta, perquè el sensor demana "pausa", no "alterna".
        if action == .playPause, let command { player { _ in command } } else { run(action) }
    }

    /// Tocs del costat de soroll, comptats per l'app.
    func tapped(_ side: Side, count: Int) {
        let gesture = Gesture(side: side, count: count), action = action(gesture)
        onReceived?(gesture, action)
        run(action)
    }

    private func run(_ action: Action) {
        if action.player { perform(action) } else { onAppAction?(action) }
    }

    private func perform(_ action: Action) {
        player { app in
            let spotify = app == "com.spotify.client"
            switch action {
            case .next: return "next track"
            case .previous: return "previous track"
            case .restart: return "set player position to 0"
            case .back: return "set player position to (player position - 10)"
            case .forward: return "set player position to (player position + 10)"
            case .repeatOne: return spotify ? "set repeating to not repeating"
                : "if song repeat is one then\nset song repeat to off\nelse\nset song repeat to one\nend if"
            case .shuffle: return spotify ? "set shuffling to not shuffling" : "set shuffle enabled to not shuffle enabled"
            case .playPause: return "playpause"
            default: return nil
            }
        }
    }

    /// Envia l'ordre al reproductor que sona; si no en sona cap, al primer que estigui obert.
    private func player(_ command: @escaping (String) -> String?) {
        let candidates = ["com.spotify.client", "com.apple.Music"].filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
        }
        scripts.async {
            let playing = candidates.first { app in
                Self.script("tell application id \"\(app)\" to return (player state as text)")?.stringValue == "playing"
            }
            guard let app = playing ?? candidates.first, let body = command(app) else { return }
            _ = Self.script("tell application id \"\(app)\"\n\(body)\nend tell")
        }
    }

    private static func script(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { NSLog("Routa: AppleScript: \(error)") }
        return result
    }

    @objc private func reclaim() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.active else { return }
            self.claim()
        }
    }

    private func claim() {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: "Tocs personalitzats",
            MPMediaItemPropertyArtist: "Routa",
            MPNowPlayingInfoPropertyPlaybackRate: 1,
        ]
        MPNowPlayingInfoCenter.default().playbackState = .playing
    }

    /// macOS només dona les ordres a qui fa so: un so inaudible (-100 dB) n'hi ha prou.
    private func startSilence() {
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let source = AVAudioSourceNode(format: format) { _, _, frames, buffers in
            for buffer in UnsafeMutableAudioBufferListPointer(buffers) {
                let data = buffer.mData!.assumingMemoryBound(to: Float.self)
                for i in 0..<Int(frames) { data[i] = 0.00001 }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        do { try engine.start(); silence = engine } catch { NSLog("Routa: no s'ha pogut fer so: \(error)") }
    }
}
