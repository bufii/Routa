// Genera les captures de docs/ sense tocar el so. L'executa tools/screenshots.sh
import SwiftUI

NSApplication.shared.setActivationPolicy(.accessory)
// Segon argument: l'idioma de les captures (per defecte, anglès, el del README).
Language.current = Language(rawValue: CommandLine.arguments.dropFirst(2).first ?? "en") ?? .en
/// Els noms d'exemple, en català o en anglès segons l'idioma de les captures.
func sample(_ ca: String, _ en: String) -> String { Language.current == .ca ? ca : en }
func shot(_ file: String, device: String, model: String?, mode: Mode, tab: Tab, open: Set<String>, dark: Bool, same: Bool = true) {
    let output = OutputDevice(id: 0, uid: "captura", name: device, modelUID: "", sampleRate: 48000)
    let m = Model(preview: (output, model.flatMap(HeadphoneModel.find), [
        AudioApp(id: "a", name: sample("Música", "Music"), path: "/System/Applications/Music.app", processes: [], playing: true),
        AudioApp(id: "b", name: "FaceTime", path: "/System/Applications/FaceTime.app", processes: [], playing: false),
        AudioApp(id: "c", name: "Safari", path: "/Applications/Safari.app", processes: [], playing: true),
    ], [OutputDevice(id: 0, uid: "altres", name: "WH-CH520", modelUID: "ead 54c", sampleRate: 48000),
        OutputDevice(id: 0, uid: "mac", name: sample("Altaveus del MacBook Pro", "MacBook Pro Speakers"), modelUID: "", sampleRate: 48000)]))
    m.tab = tab
    m.expanded = open
    m.panelHeight = 6000   // sencer: les captures no han de tallar res
    m.sameEverywhere = same
    m.leveling = true
    m.tapsOn = tab == .advanced
    if tab == .advanced {
        var o = Headphones.Options()
        (o.left, o.right, o.cycle, o.pauseWhenRemoved, o.powerOffWhenRemoved, o.speakToChat) = (.noise, .playback, .cancellingAmbient, false, true, false)
        (o.battery, o.caseBattery) = ((80, 75), 60)
        m.pretendLinked(o)
        (m.autoStyles, m.networkModes, m.hotKeysOn) = (true, true, true)
        m.networkRules = [NetworkRule(id: "casa", name: sample("Casa", "Home"), mode: "music"), NetworkRule(id: "uni", name: sample("Biblioteca", "Library"), mode: "silence")]
    }
    m.setRoute(Route(active: true, all: false, exceptions: ["a"]), m.outputs[1])
    m.setSound(AppSound(volume: 0.6), of: m.apps[0])
    m.setSound(AppSound(volume: 1.3, style: 1), of: m.apps[1])
    m.enabled = true
    m.boosting = false
    m.advancedEQ = file == "panel-altres.png"
    m.eqLine = file == "panel-altres.png"
    if file == "panel-altres.png" { m.fine = [4, 3, 1.5, 0, -1, 0, 1.5, 2.5, 1, -1] }
    m.profiles.forEach(m.deleteProfile)   // els perfils es desen: no arrossegar els d'una altra passada
    if file == "panel-so.png" { [sample("Estudiar", "Study"), sample("Tren", "Train"), sample("Nit", "Night")].forEach(m.saveProfile) }
    m.select(mode)
    let view = NSHostingView(rootView: Panel(model: m).background(Color(nsColor: .windowBackgroundColor)))
    let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: view.fittingSize),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = view
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date() + 0.6)
    // El panell mesura el contingut després del primer dibuix: ajusta la finestra a la mida final.
    window.setContentSize(view.fittingSize)
    RunLoop.main.run(until: Date() + 0.4)
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(file))
}
shot("panel-fosc.png", device: "WF-1000XM5", model: "wf-1000xm5", mode: .silence, tab: .sound, open: ["noise", "eq"], dark: true)
shot("panel-so.png", device: "WF-1000XM5", model: "wf-1000xm5", mode: .cancelling, tab: .sound, open: ["eq", "better"], dark: true)
shot("panel-apps.png", device: "WF-1000XM5", model: "wf-1000xm5", mode: .cancelling, tab: .mix, open: ["apps", "outputs", "app.a"], dark: true)
shot("panel-sortides.png", device: "WF-1000XM5", model: "wf-1000xm5", mode: .cancelling, tab: .mix, open: ["outputs", "out.altres"], dark: true, same: false)
shot("panel-avancat.png", device: "WF-1000XM5", model: "wf-1000xm5", mode: .cancelling, tab: .advanced, open: [], dark: true)
shot("panel-altres.png", device: sample("Els meus auriculars", "My headphones"), model: "other", mode: .off, tab: .sound, open: ["noise", "eq"], dark: true)
shot("panel-altaveus.png", device: sample("Altaveus del MacBook Pro", "MacBook Pro Speakers"), model: "macbook-speakers", mode: .off, tab: .sound, open: ["eq"], dark: true)
