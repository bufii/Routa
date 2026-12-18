import SwiftUI
import CoreAudio
import AudioToolbox
import CoreBluetooth
import IOBluetooth
import UserNotifications
import ServiceManagement

enum Mode: String, CaseIterable, Identifiable {
    case silence, music, cancelling, ambient, off
    var id: String { rawValue }

    var name: String {
        switch self {
        case .silence: return tr("Silenci")
        case .music: return tr("Música")
        case .cancelling: return tr("Cancel·lació")
        case .ambient: return tr("Ambient")
        case .off: return tr("Apagat")
        }
    }
    var icon: String {
        switch self {
        case .silence: return "moon.fill"
        case .music: return "music.note"
        case .cancelling: return "ear.badge.waveform"
        case .ambient: return "wind"
        case .off: return "power"
        }
    }
    /// El color triat a Personalització (per defecte índigo, rosa, blau, turquesa i gris).
    var color: Color { Theme.color(Theme.Item(rawValue: rawValue)!) }
    var title: String {
        switch self {
        case .silence: return tr("Silenci màxim, sense música")
        case .music: return tr("Aïllament amb música")
        case .cancelling: return tr("Només cancel·lació de soroll")
        case .ambient: return tr("Sents el que t'envolta")
        case .off: return tr("Sense cancel·lació ni so ambient")
        }
    }
    var detail: String {
        switch self {
        case .silence: return tr("Cancel·la el soroll i hi afegeix un so suau que tapa la resta. Si poses música, desapareix.")
        case .music: return tr("Cancel·la el soroll i apuja les parts fluixes de la música perquè no se't coli res.")
        case .cancelling: return tr("La cancel·lació dels auriculars, sense afegir-hi res més.")
        case .ambient: return tr("Deixa entrar veus i sons de fora. Tria quant en vols sentir.")
        case .off: return tr("Els auriculars només reprodueixen el so.")
        }
    }
}

enum Tab: String, CaseIterable, Identifiable {
    case sound = "So", mix = "Apps i sortides", advanced = "Avançat"
    var id: String { rawValue }
    /// "Avançat" s'obre des de l'engranatge.
    static let main: [Tab] = [.sound, .mix]
}

/// Les freqüències de la prova d'oïda. La de 1 kHz és la referència.
let hearingFrequencies: [Double] = [250, 500, 1000, 2000, 4000, 8000]

enum Connection { case ready, connecting, noResponse, bluetoothOff, unassigned, noBluetooth, failed }

final class Model: ObservableObject {
    private let defaults = UserDefaults.standard
    private let headphones = Headphones()
    private let connector = Connector()
    private var channels: [String: OutputChannel] = [:]
    private var watched: Set<AudioObjectID> = []
    private var sharing: [String: OutputDevice] = [:]   // adreça → principal que hi havia
    private let taps = TapControl()
    private var loading = false
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.refresh() }

    // Ajustos generals.
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "enabled"); refresh() } }
    @Published var boosting: Bool { didSet { defaults.set(boosting, forKey: "boosting"); refresh() } }
    @Published var boost: Double { didSet { defaults.set(boost, forKey: "boost"); applySound() } }
    @Published var maskLevel: Double { didSet { defaults.set(maskLevel, forKey: "maskLevel"); applySound() } }
    @Published var deepMask: Bool { didSet { defaults.set(deepMask, forKey: "deepMask"); applySound() } }

    /// Si els auriculars es desconnecten sols, el Mac no es posa a sonar pels altaveus.
    @Published var muteOnDisconnect: Bool { didSet { defaults.set(muteOnDisconnect, forKey: "muteOnDisconnect") } }
    private var mutedSpeakers: OutputDevice?

    // Ajustos de cada model d'auriculars.
    @Published var preset = 0 { didSet { saveSettings() } }
    @Published var tones = Model.flat { didSet { saveSettings() } }
    /// Les deu bandes de l'equalitzador avançat.
    @Published var fine = Model.flatFine { didSet { saveSettings() } }
    /// Deu bandes en lloc de cinc barres.
    @Published var advancedEQ: Bool { didSet { defaults.set(advancedEQ, forKey: "advancedEQ"); refresh() } }
    /// Equalitzador avançat com una línia que pots arrossegar, en lloc de barres.
    @Published var eqLine: Bool { didSet { defaults.set(eqLine, forKey: "eqLine") } }
    /// L'idioma de l'app. «Automàtic» fa servir el del Mac (o l'anglès si no el sap parlar).
    @Published var language: Language = Language.current {
        didSet {
            Language.current = language
            defaults.set(language == .system ? nil : language.rawValue, forKey: "language")
        }
    }
    @Published private(set) var imported: [Band] = []

    // Aplicacions.
    @Published private(set) var apps: [AudioApp] = []
    @Published private var appSounds: [String: AppSound] = [:]

    // Sortides.
    @Published private(set) var outputs: [OutputDevice] = []
    @Published private var routes: [String: Route] = [:]
    @Published private(set) var paired: [PairedDevice] = []
    @Published private(set) var connecting: [String: String] = [:]   // adreça → nom
    /// Auriculars que has demanat de fer servir: quan apareguin, seran la sortida principal.
    private var switching: Set<String> = []
    /// El Bluetooth del Mac és apagat.
    @Published private(set) var bluetoothOff = false
    /// Des de quan intentem parlar amb els auriculars pel canal de Sony.
    @Published private(set) var linkSince: Date?
    /// Si és cert, a totes les sortides actives hi sona el mateix.
    @Published var sameEverywhere: Bool { didSet { defaults.set(sameEverywhere, forKey: "sameEverywhere"); refresh() } }

    // Millores de so.
    /// Retard afegit a mà a cada sortida (segons), per sobre del que es compensa sol.
    @Published private(set) var syncOffsets: [String: Double] {
        didSet { defaults.set(syncOffsets, forKey: "syncOffsets"); applySound() }
    }
    /// Un tic a cada segon a totes les sortides, per sentir si van alhora.
    @Published var syncTest = false { didSet { refresh() } }
    @Published var panelHeight: Double { didSet { defaults.set(panelHeight, forKey: "panelHeight") } }
    @Published var leveling: Bool { didSet { defaults.set(leveling, forKey: "leveling"); applySound() } }
    @Published var nightMode: Bool { didSet { defaults.set(nightMode, forKey: "nightMode"); refresh() } }
    @Published var crossfeed: Bool { didSet { defaults.set(crossfeed, forKey: "crossfeed"); refresh() } }

    // Prova d'oïda: el que cal sumar a cada freqüència, en dB.
    @Published private(set) var hearing: [Double]?
    @Published var hearingOn: Bool { didSet { defaults.set(hearingOn, forKey: "hearingOn"); refresh() } }
    @Published private(set) var testStep: Int?
    @Published var testLevel = -50.0 { didSet { updateTone() } }
    private var thresholds: [Double] = []

    // Tocs personalitzats.
    @Published var tapsOn: Bool { didSet { defaults.set(tapsOn, forKey: "tapsOn"); updateTaps() } }
    /// Què fa cada toc: "right.2" → cançó següent, etc.
    @Published var tapActions: [String: TapControl.Action] {
        didSet { defaults.set(tapActions.mapValues(\.rawValue), forKey: "tapActions"); updateTaps() }
    }
    @Published private(set) var lastTap: (gesture: TapControl.Gesture, action: TapControl.Action, at: Date)?

    // Automàtic: estil segons el tipus d'app i mode de soroll segons la xarxa.
    @Published var autoStyles: Bool { didSet { defaults.set(autoStyles, forKey: "autoStyles"); refresh() } }
    @Published var kindStyles: [String: Int] { didSet { defaults.set(kindStyles, forKey: "kindStyles"); refresh() } }
    @Published var networkModes: Bool { didSet { defaults.set(networkModes, forKey: "networkModes"); lastNetwork = nil; checkNetwork() } }
    @Published var networkRules: [NetworkRule] {
        didSet { defaults.set(try? JSONEncoder().encode(networkRules), forKey: "networkRules") }
    }
    /// El router de la xarxa on ets ara.
    @Published private(set) var network: String?
    private var lastNetwork: String?

    @Published var hotKeysOn: Bool { didSet { defaults.set(hotKeysOn, forKey: "hotKeysOn"); updateHotKeys() } }
    /// Dreceres canviades; la resta, les de sempre.
    @Published private var shortcuts: [String: Shortcut] {
        didSet { defaults.set(try? JSONEncoder().encode(shortcuts), forKey: "shortcuts"); updateHotKeys() }
    }
    /// La drecera que estàs gravant: mentre dura, les dreceres no fan res.
    @Published var recording: HotKeys.Command? { didSet { updateHotKeys() } }
    private let hotKeys = HotKeys()

    /// Bateria dels dispositius Bluetooth connectats, per adreça.
    @Published private(set) var batteries: [String: [BatteryPart]] = [:] { didSet { checkLowBattery() } }
    /// Avisa amb una notificació quan una bateria baixa del 20 %.
    @Published var batteryAlerts: Bool {
        didSet { defaults.set(batteryAlerts, forKey: "batteryAlerts"); if batteryAlerts { askForNotifications() } }
    }
    @Published private(set) var profiles: [Profile] {
        didSet { defaults.set(try? JSONEncoder().encode(profiles), forKey: "profiles") }
    }
    /// Bateries ja avisades: no tornem a avisar fins que es carreguin.
    private var warned: Set<String> = []

    /// Seccions desplegades del panell.
    @Published var expanded: Set<String> { didSet { defaults.set(Array(expanded), forKey: "expanded") } }
    @Published private(set) var connectFailed: String?

    /// SoundSource reprodueix la seva còpia de tot el so: amb les dues apps obertes, se sent doblat.
    @Published private(set) var soundSourceOpen = false

    @Published var tab = Tab.sound
    /// La sortida principal del Mac.
    @Published private(set) var device: OutputDevice?
    /// La sortida que s'ajusta a la pestanya So; per defecte, la principal.
    @Published private(set) var focusUID: String?
    @Published private(set) var headphone: HeadphoneModel?
    @Published private(set) var mode = Mode.off
    @Published private(set) var ambientLevel = 20
    @Published private(set) var linked = false
    /// Si els auriculars connectats pel canal de Sony es deixen canviar el soroll; nil mentre no ho sabem.
    @Published private(set) var noiseSupported: Bool?
    /// Cancel·lació i ambient als mateixos auriculars.
    var canControlNoise: Bool { headphone?.controlsNoise == true && noiseSupported != false }
    /// Tocs i sensor dels WF-1000XM5.
    var hasExtras: Bool { headphone?.hasExtras == true }
    @Published private(set) var options = Headphones.Options()
    @Published private(set) var failure: String?
    @Published private(set) var preamp = 0.0

    static let flat = Array(repeating: 0.0, count: toneControls.count)
    static let flatFine = Array(repeating: 0.0, count: fineControls.count)
    private let live: Bool

    /// `preview` mostra la interfície sense tocar ni l'àudio ni els auriculars.
    init(preview: (device: OutputDevice, headphone: HeadphoneModel?, apps: [AudioApp], outputs: [OutputDevice])? = nil) {
        live = preview == nil
        defaults.register(defaults: ["enabled": true, "maskLevel": 0.4, "boost": 4.0, "sameEverywhere": true, "panelHeight": 600.0,
                                     "expanded": ["noise", "eq", "apps", "outputs"]])
        enabled = defaults.bool(forKey: "enabled")
        boosting = defaults.bool(forKey: "boosting")
        boost = min(max(defaults.double(forKey: "boost"), 0), 12)
        maskLevel = defaults.double(forKey: "maskLevel")
        deepMask = defaults.bool(forKey: "deepMask")
        muteOnDisconnect = defaults.bool(forKey: "muteOnDisconnect")
        sameEverywhere = defaults.bool(forKey: "sameEverywhere")
        panelHeight = defaults.double(forKey: "panelHeight")
        syncOffsets = defaults.dictionary(forKey: "syncOffsets") as? [String: Double] ?? [:]
        leveling = defaults.bool(forKey: "leveling")
        nightMode = defaults.bool(forKey: "nightMode")
        crossfeed = defaults.bool(forKey: "crossfeed")
        hearing = defaults.array(forKey: "hearing") as? [Double]
        hearingOn = defaults.bool(forKey: "hearingOn")
        tapsOn = defaults.bool(forKey: "tapsOn")
        var actions = TapControl.defaults
        // Versions anteriors només desaven 2 i 3 tocs del costat de música.
        if let old = defaults.string(forKey: "doubleTap").flatMap(TapControl.Action.init) { actions["right.2"] = old }
        if let old = defaults.string(forKey: "tripleTap").flatMap(TapControl.Action.init) { actions["right.3"] = old }
        for (key, raw) in defaults.dictionary(forKey: "tapActions") as? [String: String] ?? [:] {
            if let action = TapControl.Action(rawValue: raw) { actions[key] = action }
        }
        tapActions = actions
        autoStyles = defaults.bool(forKey: "autoStyles")
        kindStyles = defaults.dictionary(forKey: "kindStyles") as? [String: Int] ?? [:]
        networkModes = defaults.bool(forKey: "networkModes")
        networkRules = defaults.data(forKey: "networkRules").flatMap { try? JSONDecoder().decode([NetworkRule].self, from: $0) } ?? []
        hotKeysOn = defaults.bool(forKey: "hotKeysOn")
        batteryAlerts = defaults.object(forKey: "batteryAlerts") as? Bool ?? true
        advancedEQ = defaults.bool(forKey: "advancedEQ")
        eqLine = defaults.bool(forKey: "eqLine")
        profiles = defaults.data(forKey: "profiles").flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
        shortcuts = defaults.data(forKey: "shortcuts").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [:]
        expanded = Set(defaults.stringArray(forKey: "expanded") ?? [])
        if let preview {
            (device, headphone, linked) = (preview.device, preview.headphone, true)
            apps = preview.apps
            outputs = [preview.device] + preview.outputs
            options = .init(left: .noise, right: .playback, cycle: .cancellingAmbient, pauseWhenRemoved: true,
                            powerOffWhenRemoved: true, speakToChat: false, battery: (95, 90), caseBattery: 60)
            applySound()
            return
        }
        if let data = defaults.data(forKey: "apps") {
            appSounds = (try? JSONDecoder().decode([String: AppSound].self, from: data)) ?? [:]
        }
        if let data = defaults.data(forKey: "routes") {
            routes = (try? JSONDecoder().decode([String: Route].self, from: data)) ?? [:]
        }
        taps.onReceived = { [weak self] in self?.lastTap = ($0, $1, Date()) }
        taps.onAppAction = { [weak self] in self?.tapAction($0) }
        updateTaps()
        headphones.onOptions = { [weak self] in self?.options = $0; self?.updateTaps(); self?.checkLowBattery() }
        headphones.onConnection = { [weak self] in
            self?.linked = $0
            self?.arrangedSides = false
            if $0 { self?.linkSince = nil }
            if !$0 { self?.noiseSupported = nil }
        }
        headphones.onNoiseSupport = { [weak self] in self?.noiseSupported = $0 }
        headphones.onNoise = { [weak self] in self?.headphonesReport($0, tapped: $1) }
        hotKeys.onCommand = { [weak self] in self?.hotKey($0) }
        updateHotKeys()
        readBatteries()
        checkNetwork()
        if batteryAlerts { askForNotifications() }
        Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in self?.readBatteries() }
        Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.checkNetwork(); self?.updatePaired() }
        updatePaired()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkNetwork()
        }
        var address = propertyAddress(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        address = propertyAddress(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            // Els nostres dispositius interns també avisen: només ens importen els altres.
            guard let self, OutputDevice.all != self.outputs else { return }
            self.refresh()
            // La bateria arriba uns segons després de connectar-se.
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.readBatteries() }
        }
        address = propertyAddress(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            self?.updateApps()
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.checkSoundSource()
            }
        }
        checkSoundSource()
        apps = AudioApp.list()
        refresh()
    }

    private static var soundSource: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.rogueamoeba.soundsource")
    }
    private func checkSoundSource() { soundSourceOpen = !Self.soundSource.isEmpty }
    func quitSoundSource() { Self.soundSource.forEach { $0.terminate() } }

    var connection: Connection {
        if failure != nil { return .failed }
        guard let headphone else { return .unassigned }
        if linked || !headphone.controlsNoise { return .ready }
        if bluetoothOff { return .bluetoothOff }
        if [.denied, .restricted].contains(CBManager.authorization) { return .noBluetooth }
        return linkSince.map { Date().timeIntervalSince($0) > 15 } == true ? .noResponse : .connecting
    }

    // MARK: Auriculars

    /// Els estils que es poden triar: els del model, l'original i l'importat.
    var presets: [Preset] {
        Self.presets(headphone, imported)
    }

    private static func presets(_ headphone: HeadphoneModel?, _ imported: [Band]) -> [Preset] {
        (headphone?.presets ?? []) + [.original]
            + (imported.isEmpty ? [] : [Preset(name: "Importat", detail: tr("La correcció que has importat."), bands: imported)])
    }

    /// La sortida que ajustes: la triada si encara sona, si no la principal.
    var focused: OutputDevice? {
        outputs.first { $0.uid == focusUID && isActive($0) } ?? device
    }

    /// Les sortides que sonen ara, que són les que es poden ajustar.
    var adjustable: [OutputDevice] {
        outputs.filter(isActive).sorted { isMain($0) && !isMain($1) }
    }

    func focus(_ output: OutputDevice) {
        focusUID = output.uid
        refresh()
    }

    /// Assigna un model a la sortida que ajustes; nil vol dir "no toquis el so".
    func assign(_ id: String?) {
        guard let focused else { return }
        defaults.set(id ?? "none", forKey: "model." + focused.uid)
        refresh()
    }

    /// Els Bluetooth desconeguts es tracten com "altres auriculars", per poder-los ajustar igualment.
    func assignedHeadphone(_ device: OutputDevice) -> HeadphoneModel? {
        switch defaults.string(forKey: "model." + device.uid) {
        case "none": return nil
        case let id?: return HeadphoneModel.find(id: id)
        case nil: return HeadphoneModel.detect(modelUID: device.modelUID, name: device.name)
            ?? device.bluetoothAddress.map { HeadphoneModel.unknown(speaker: Self.isSpeaker($0), modelUID: device.modelUID) }
        }
    }

    /// Si una sortida són auriculars (i no un altaveu o els altaveus del Mac).
    func isHeadphones(_ output: OutputDevice) -> Bool {
        if let model = output.uid == focused?.uid ? headphone : assignedHeadphone(output) { return !model.isSpeaker }
        if let address = output.bluetoothAddress { return !Self.isSpeaker(address) }
        return output.headphoneJack
    }

    /// Icona de la barra de menú: auriculars si n'hi ha de connectats; si no, un altaveu.
    var menuIcon: String { outputs.contains(where: isHeadphones) ? "headphones" : "hifispeaker.fill" }

    /// Icona d'una sortida a les llistes.
    func icon(_ output: OutputDevice) -> String {
        if isHeadphones(output) { return "headphones" }
        return output.bluetoothAddress != nil ? "hifispeaker" : output.icon
    }

    /// Classe Bluetooth «àudio › altaveu, cotxe o equip de música».
    private static func isSpeaker(_ address: String) -> Bool {
        guard let device = IOBluetoothDevice(addressString: address),
              device.deviceClassMajor == BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio) else { return false }
        return [kBluetoothDeviceClassMinorAudioLoudspeaker, kBluetoothDeviceClassMinorAudioCar,
                kBluetoothDeviceClassMinorAudioHiFi].map { BluetoothDeviceClassMinor($0) }.contains(device.deviceClassMinor)
    }

    /// El model d'una sortida, amb el que s'està editant si és la que ajustes.
    private func model(of output: OutputDevice) -> HeadphoneModel? {
        output.uid == focused?.uid ? headphone : assignedHeadphone(output)
    }

    /// La correcció desada d'una sortida, o la que s'està editant.
    private func correction(_ output: OutputDevice) -> [Band] {
        if output.uid == focused?.uid { return presets[preset].bands + manualBands(tones, fine) }
        let model = assignedHeadphone(output), saved = settings(output, model)
        return Self.presets(model, saved.imported)[saved.preset].bands + manualBands(saved.tones, saved.fine)
    }

    /// Els auriculars fora de la llista es distingeixen pel dispositiu.
    private func settingsKey(_ device: OutputDevice?, _ headphone: HeadphoneModel?) -> String? {
        guard let headphone, let device else { return nil }
        return [HeadphoneModel.other.id, HeadphoneModel.otherSony.id].contains(headphone.id)
            ? "settings.\(headphone.id)." + device.uid : "settings." + headphone.id
    }

    private func settings(_ device: OutputDevice?, _ headphone: HeadphoneModel?)
        -> (preset: Int, tones: [Double], fine: [Double], imported: [Band]) {
        let saved = settingsKey(device, headphone).flatMap { defaults.dictionary(forKey: $0) } ?? [:]
        let imported = Band.parse(autoEq: saved["imported"] as? String ?? "")
        let tones = saved["tones"] as? [Double] ?? [], fine = saved["fine"] as? [Double] ?? []
        let last = Self.presets(headphone, imported).count - 1
        return (min(max(saved["preset"] as? Int ?? 0, 0), last), tones.count == Self.flat.count ? tones : Self.flat,
                fine.count == Self.flatFine.count ? fine : Self.flatFine, imported)
    }

    private func loadSettings() {
        loading = true
        (preset, tones, fine, imported) = (0, Self.flat, Self.flatFine, [])
        let saved = settings(focused, headphone)
        imported = saved.imported
        (preset, tones, fine) = (saved.preset, saved.tones, saved.fine)
        loading = false
    }

    private func saveSettings(imported text: String? = nil) {
        guard !loading else { return }
        if live, let key = settingsKey(focused, headphone) {
            var saved = defaults.dictionary(forKey: key) ?? [:]
            (saved["preset"], saved["tones"], saved["fine"]) = (preset, tones, fine)
            if let text { saved["imported"] = text }
            defaults.set(saved, forKey: key)
        }
        refresh()
    }

    /// Importa un "ParametricEQ.txt" d'AutoEq. Retorna false si no s'entén.
    func importCorrection(_ text: String) -> Bool {
        let bands = Band.parse(autoEq: text)
        guard !bands.isEmpty, bands.count <= Equalizer.maxBands - toneControls.count else { return false }
        loading = true
        imported = bands
        preset = presets.count - 1
        enabled = true
        loading = false
        saveSettings(imported: text)
        return true
    }

    func removeImported() {
        loading = true
        imported = []
        preset = 0
        loading = false
        saveSettings(imported: "")
    }

    // MARK: Aplicacions

    func sound(of app: AudioApp) -> AppSound { appSounds[app.id] ?? autoSound(app.id) }

    /// L'estil que li toca pel tipus d'app, si l'estil automàtic és actiu.
    func autoSound(_ id: String) -> AppSound {
        guard autoStyles, let kind = AppKind.of(id) else { return .normal }
        var sound = AppSound()
        sound.style = kindStyle(kind)
        return sound
    }

    func kindStyle(_ kind: AppKind) -> Int { kindStyles[kind.rawValue] ?? kind.defaultStyle }
    func setKindStyle(_ style: Int, _ kind: AppKind) { kindStyles[kind.rawValue] = style }
    /// Si l'estil d'aquesta app és el que ha posat l'automàtic.
    func isAutomatic(_ app: AudioApp) -> Bool { appSounds[app.id] == nil && autoSound(app.id) != .normal }

    func setSound(_ sound: AppSound, of app: AudioApp) {
        appSounds[app.id] = sound == autoSound(app.id) ? nil : sound
        if live, let data = try? JSONEncoder().encode(appSounds) { defaults.set(data, forKey: "apps") }
        refresh()
    }

    func updateApps() {
        guard live else { return }
        let current = AudioApp.list()
        guard current != apps else { return }
        apps = current
        refresh()
    }

    // MARK: Sortides

    func isMain(_ output: OutputDevice) -> Bool { output.uid == device?.uid }
    /// Què hi sona de debò: amb "el mateix a totes", tot.
    func route(_ output: OutputDevice) -> Route {
        let saved = routes[output.uid] ?? Route()
        return sameEverywhere ? Route(active: saved.active) : saved
    }
    func isActive(_ output: OutputDevice) -> Bool { isMain(output) || route(output).active }

    func setRoute(_ route: Route, _ output: OutputDevice) {
        var route = route
        if sameEverywhere, let saved = routes[output.uid] { (route.all, route.exceptions) = (saved.all, saved.exceptions) }
        routes[output.uid] = route
        if live, let data = try? JSONEncoder().encode(routes) { defaults.set(data, forKey: "routes") }
        refresh()
    }

    func setVolume(_ volume: Double, _ output: OutputDevice) {
        output.setVolume(volume)
        objectWillChange.send()
    }

    func updatePaired() {
        guard live else { return }
        let off = IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateOFF
        if off != bluetoothOff { bluetoothOff = off }
        guard CBManager.authorization == .allowedAlways else { return }
        // Els que ja són una sortida estan connectats, encara que el Bluetooth digui el contrari.
        let present = Set(outputs.compactMap { $0.bluetoothAddress.map(Self.normalized) })
        let found = PairedDevice.disconnected().filter { !present.contains(Self.normalized($0.id)) }
        if found != paired { paired = found }
    }

    /// Connecta uns altres auriculars i els afegeix sense canviar la sortida principal.
    /// Se'n poden connectar diversos alhora.
    func isConnecting(_ other: PairedDevice) -> Bool { connecting[Self.normalized(other.id)] != nil }

    func share(with other: PairedDevice) {
        let address = Self.normalized(other.id)
        guard let device, connecting[address] == nil else { return }
        connecting[address] = other.name
        connectFailed = nil
        sharing[address] = device
        connector.connect(other.id) { [weak self] ok in
            if !ok { self?.finishSharing(address, failed: other.name) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            if self?.sharing[address] != nil { self?.finishSharing(address, failed: other.name) }
        }
    }

    func dismissConnectError() { connectFailed = nil }

    // MARK: Colors

    func setColor(_ name: String, for item: Theme.Item) { Theme.set(name, for: item); objectWillChange.send() }
    func resetColors() { Theme.reset(); objectWillChange.send() }

    // MARK: Perfils

    private func snapshot(_ name: String, id: UUID = UUID()) -> Profile {
        Profile(id: id, name: name, mode: mode.rawValue, preset: presets[preset].name, enabled: enabled, boosting: boosting,
                boost: boost, leveling: leveling, nightMode: nightMode, crossfeed: crossfeed)
    }

    func saveProfile(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        if let i = profiles.firstIndex(where: { $0.name == name }) { profiles[i] = snapshot(name, id: profiles[i].id) }
        else { profiles.append(snapshot(name)) }
    }

    func deleteProfile(_ profile: Profile) { profiles.removeAll { $0.id == profile.id } }

    /// El perfil que coincideix amb el que tens ara, si n'hi ha cap.
    var currentProfile: Profile.ID? { profiles.first { snapshot($0.name, id: $0.id) == $0 }?.id }

    func apply(_ profile: Profile) {
        (enabled, boosting, boost) = (profile.enabled, profile.boosting, profile.boost)
        (leveling, nightMode, crossfeed) = (profile.leveling, profile.nightMode, profile.crossfeed)
        // L'estil, pel nom: cada model en té de diferents.
        if let i = presets.firstIndex(where: { $0.name == profile.preset }) { preset = i }
        if let new = Mode(rawValue: profile.mode), modes.contains(new) { select(new) }
    }

    func setVoiceGuidance(_ on: Bool) { headphones.setVoiceGuidance(on) }

    /// Torna a obrir el canal de control dels auriculars.
    func retryLink() {
        linkSince = Date()
        headphones.connect(to: nil)
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.objectWillChange.send() }
    }

    /// Connecta uns auriculars enllaçats i els fa la sortida principal, com triar-los a Bluetooth.
    func use(_ other: PairedDevice) {
        let address = Self.normalized(other.id)
        guard connecting[address] == nil else { return }
        if bluetoothOff { connectFailed = other.name; return }
        connecting[address] = other.name
        connectFailed = nil
        switching.insert(address)
        connector.connect(other.id) { [weak self] ok in
            if !ok { self?.switching.remove(address); self?.finishSharing(address, failed: other.name) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let self, self.switching.contains(address) else { return }
            self.switching.remove(address)
            self.finishSharing(address, failed: other.name)
        }
    }

    private func completeSwitching() {
        for address in switching {
            guard let new = outputs.first(where: { $0.bluetoothAddress.map(Self.normalized) == address }) else { continue }
            switching.remove(address)
            finishSharing(address)
            if OutputDevice.current?.uid != new.uid { new.makeDefault() }
            focusUID = nil
        }
    }

    private func finishSharing(_ address: String, failed name: String? = nil) {
        sharing[address] = nil
        connecting[address] = nil
        if let name { connectFailed = name }
        updatePaired()
    }

    private static func normalized(_ address: String) -> String {
        address.lowercased().replacingOccurrences(of: ":", with: "-")
    }

    /// macOS sol canviar la sortida en connectar uns auriculars: la tornem on era.
    private func completeSharing() {
        for (address, main) in sharing {
            guard let new = outputs.first(where: { $0.bluetoothAddress.map(Self.normalized) == address }) else { continue }
            var saved = routes[new.uid] ?? Route()
            saved.active = true
            routes[new.uid] = saved
            if let data = try? JSONEncoder().encode(routes) { defaults.set(data, forKey: "routes") }
            finishSharing(address)
            for delay in [0.0, 1.5, 4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    if OutputDevice.current?.uid == new.uid { main.makeDefault() }
                }
            }
        }
    }

    // MARK: Prova d'oïda

    func startHearingTest() {
        thresholds = []
        testLevel = -50
        testStep = 0
        refresh()
        updateTone()
    }

    /// Desa el nivell en què el to "gairebé no se sent" i passa a la freqüència següent.
    func nextHearingStep() {
        guard let step = testStep else { return }
        thresholds.append(testLevel)
        if step + 1 < hearingFrequencies.count {
            testStep = step + 1
            testLevel = -50
        } else {
            // Si cal més volum per sentir una freqüència que la de 1 kHz, l'apugem la meitat de la diferència.
            let reference = thresholds[hearingFrequencies.firstIndex(of: 1000)!]
            hearing = thresholds.map { min(max(($0 - reference) / 2, -6), 9) }
            defaults.set(hearing, forKey: "hearing")
            testStep = nil
            hearingOn = true
        }
        updateTone()
    }

    func cancelHearingTest() {
        testStep = nil
        updateTone()
        refresh()
    }

    private func updateTone() {
        let tone = focused.flatMap { channels[$0.uid] }?.tone
        if let step = testStep {
            tone?.frequency = hearingFrequencies[step]
            tone?.level = pow(10, testLevel / 20)
        } else {
            tone?.level = 0
        }
    }

    private var hearingBands: [Band] {
        guard hearingOn, let hearing, testStep == nil else { return [] }
        return zip(hearingFrequencies, hearing).filter { $0.1 != 0 }.map { frequency, gain in
            frequency >= 8000 ? Band(kind: .highShelf, freq: 7000, gain: gain, q: 0.7)
                : frequency <= 250 ? Band(kind: .lowShelf, freq: 300, gain: gain, q: 0.7)
                : Band(kind: .peak, freq: frequency, gain: gain, q: 1.2)
        }
    }

    private static let nightBands = [Band(kind: .lowShelf, freq: 120, gain: -6, q: 0.7),
                                     Band(kind: .peak, freq: 2500, gain: 3, q: 1.0)]

    // MARK: Tocs personalitzats

    private func updateTaps() {
        guard live else { return }
        taps.actions = tapActions
        taps.musicSide = musicSide ?? .right
        if tapsOn { taps.start(); arrangeSides() } else { taps.stop() }
    }

    /// Amb control de Sony: el costat que envia ordres de reproducció.
    var musicSide: TapControl.Side? {
        guard hasExtras, linked else { return nil }
        if options.right == .playback { return .right }
        if options.left == .playback { return .left }
        return nil
    }

    /// L'altre costat, si canvia el mode de soroll: els seus tocs ens arriben pel canal de Sony.
    var noiseSide: TapControl.Side? {
        guard hasExtras, linked else { return nil }
        if options.left == .noise, options.right != .noise { return .left }
        if options.right == .noise, options.left != .noise { return .right }
        return nil
    }

    /// Per distingir esquerre i dret cal un costat de música i un de soroll. Ho posem una vegada per connexió.
    private var arrangedSides = false
    private func arrangeSides() {
        guard !arrangedSides, hasExtras, linked,
              let left = options.left, options.right != nil else { return }
        arrangedSides = true
        if musicSide != nil && noiseSide != nil { return }
        if left == .playback { setTouch(left: .playback, right: .noise) } else { setTouch(left: .noise, right: .playback) }
    }

    /// Posa la música a l'altre costat.
    func swapSides() {
        guard let left = options.left, let right = options.right else { return }
        setTouch(left: right, right: left)
    }

    /// Només per a les captures del README: fa veure que els auriculars hi són.
    func pretendLinked(_ options: Headphones.Options) { linked = true; self.options = options; arrangedSides = true }

    func tapAction(_ gesture: TapControl.Gesture) -> TapControl.Action { tapActions[gesture.key] ?? .nothing }
    func setTapAction(_ gesture: TapControl.Gesture, _ action: TapControl.Action) { tapActions[gesture.key] = action }

    /// Cada toc al costat de soroll canvia el mode als auriculars i ens n'avisa. Els comptem; quan
    /// pares, tornem al mode d'abans i fem l'acció de 1, 2 o 3 tocs.
    private var noiseTaps = 0
    private var noiseTapTimer: Timer?

    private func countNoiseTap(_ side: TapControl.Side) {
        noiseTaps += 1
        noiseTapTimer?.invalidate()
        noiseTapTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: false) { [weak self] _ in
            guard let self else { return }
            let count = min(self.noiseTaps, 3)
            self.noiseTaps = 0
            self.select(self.mode)   // desfà el canvi que han fet els auriculars
            self.taps.tapped(side, count: count)
        }
    }

    private func tapAction(_ action: TapControl.Action) {
        switch action {
        case .noise:
            let cycle = modes.filter { $0 != .off }
            if let index = cycle.firstIndex(of: mode) { select(cycle[(index + 1) % cycle.count]) }
            else if let first = cycle.first { select(first) }
        case .cancelling: select(mode == .ambient ? .cancelling : .ambient)
        case .volumeUp, .volumeDown:
            guard let device, let volume = device.volume else { return }
            device.setVolume(min(max(volume + (action == .volumeUp ? 0.0625 : -0.0625), 0), 1))
        case .boost: boosting.toggle()
        default: break
        }
    }

    // MARK: Xarxa, bateria i dreceres

    private func checkNetwork() {
        guard live else { return }
        DispatchQueue.global(qos: .utility).async {
            let current = Network.current()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.network = current
                // Només quan canvies de xarxa: si després tries un altre mode, el respectem.
                guard self.networkModes, let current, current != self.lastNetwork else { return }
                self.lastNetwork = current
                if let rule = self.networkRules.first(where: { $0.id == current }), let mode = Mode(rawValue: rule.mode),
                   self.modes.contains(mode), mode != self.mode {
                    self.select(mode)
                }
            }
        }
    }

    var currentRule: NetworkRule? { networkRules.first { $0.id == network } }

    func addCurrentNetwork() {
        guard let network, currentRule == nil else { return }
        networkRules.append(NetworkRule(id: network, name: tr("Xarxa \(networkRules.count + 1)"), mode: mode.rawValue))
        lastNetwork = network
    }

    func readBatteries() {
        guard live else { return }
        DispatchQueue.global(qos: .utility).async {
            let found = Batteries.read()
            DispatchQueue.main.async { [weak self] in if self?.batteries != found { self?.batteries = found } }
        }
    }

    /// Bateria d'una sortida: dels Sony ho diuen ells mateixos; de la resta, macOS.
    func batteryParts(_ output: OutputDevice) -> [BatteryPart] {
        if output.uid == focused?.uid, linked, headphone?.controlsNoise == true {
            var parts: [BatteryPart] = []
            if let b = options.battery {
                if b.left > 0 { parts.append(BatteryPart(label: "E", level: b.left)) }
                if b.right > 0 { parts.append(BatteryPart(label: "D", level: b.right)) }
            } else if let single = options.singleBattery, single > 0 {
                parts.append(BatteryPart(label: "", level: single))
            }
            if let level = options.caseBattery, level > 0, !parts.isEmpty { parts.append(BatteryPart(label: "estoig", level: level)) }
            if !parts.isEmpty { return parts }
        }
        return output.bluetoothAddress.flatMap { batteries[Self.normalized($0)] } ?? []
    }

    func battery(_ output: OutputDevice?) -> String? {
        guard let output else { return nil }
        let parts = batteryParts(output)
        return parts.isEmpty ? nil : parts.text
    }

    private func checkLowBattery() {
        guard live, batteryAlerts else { return }
        for output in outputs {
            for part in batteryParts(output) {
                let key = output.uid + "." + part.label
                if part.level >= 30 { warned.remove(key) }
                guard part.level <= 20, !warned.contains(key) else { continue }
                warned.insert(key)
                notify(tr("Bateria baixa: \(output.name)"), tr("\(part.name) és al \(part.level) %."))
            }
        }
    }

    private func askForNotifications() {
        guard live else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func shortcut(_ command: HotKeys.Command) -> Shortcut { shortcuts[command.name] ?? command.standard }

    /// Desa una drecera nova. Si ja la feia servir una altra ordre, s'intercanvien.
    func setShortcut(_ shortcut: Shortcut, _ command: HotKeys.Command) {
        let old = self.shortcut(command)
        var new = shortcuts
        for other in HotKeys.Command.allCases where other != command && self.shortcut(other) == shortcut {
            new[other.name] = old == other.standard ? nil : old
        }
        new[command.name] = shortcut == command.standard ? nil : shortcut
        shortcuts = new
    }

    func resetShortcuts() { shortcuts = [:] }
    var shortcutsChanged: Bool { !shortcuts.isEmpty }

    private func updateHotKeys() {
        guard live else { return }
        hotKeys.stop()
        hotKeys.shortcuts = Dictionary(uniqueKeysWithValues: HotKeys.Command.allCases.map { ($0, shortcut($0)) })
        if hotKeysOn && recording == nil { hotKeys.start() }
    }

    private func hotKey(_ command: HotKeys.Command) {
        let (symbol, text): (String, String)
        switch command {
        case .noise, .silence:
            if command == .noise { tapAction(.noise) }
            else { select(mode == .silence ? (canControlNoise ? .cancelling : .off) : .silence) }
            (symbol, text) = (mode.icon, tr("Mode: \(mode.name)"))
        case .boost:
            boosting.toggle()
            (symbol, text) = ("speaker.wave.3.fill", boosting ? tr("Volum extra activat") : tr("Volum extra apagat"))
        case .equalizer:
            enabled.toggle()
            (symbol, text) = ("slider.vertical.3", enabled ? tr("Equalitzador: \(loc(presets[preset].name))") : tr("Equalitzador apagat"))
        case .night:
            nightMode.toggle()
            (symbol, text) = ("moon.stars.fill", nightMode ? tr("Mode nit activat") : tr("Mode nit apagat"))
        }
        Hud.shared.show(symbol, text, shortcut: shortcut(command).text)
    }

    // MARK: Obrir en iniciar sessió

    var opensAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { try newValue ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            catch { NSLog("No s'ha pogut canviar l'inici automàtic: \(error)") }
            objectWillChange.send()
        }
    }

    // MARK: Modes

    /// Sense control del xip només tenen sentit els modes que fa el Mac.
    var modes: [Mode] { canControlNoise ? Mode.allCases : [.off, .silence, .music] }

    func select(_ new: Mode) {
        mode = new
        if canControlNoise {
            switch new {
            case .silence, .music:
                headphones.set(.cancelling)
                headphones.setSpeakToChat(false)
            case .cancelling: headphones.set(.cancelling)
            case .ambient: headphones.set(.ambient(level: ambientLevel))
            case .off: headphones.set(.off)
            }
        }
        refresh()
    }

    // MARK: Tocs i sensor

    func setTouch(left: Headphones.Touch, right: Headphones.Touch) { headphones.setTouch(left: left, right: right) }
    func setCycle(_ cycle: Headphones.Cycle) { headphones.setCycle(cycle) }
    func setPauseWhenRemoved(_ on: Bool) { headphones.setPauseWhenRemoved(on) }
    func setPowerOffWhenRemoved(_ on: Bool) { headphones.setPowerOffWhenRemoved(on) }
    func setSpeakToChat(_ on: Bool) { headphones.setSpeakToChat(on) }
    func readBattery() { headphones.readBattery() }

    /// Quan els auriculars desapareixen (estoig, bateria, lluny), macOS passa el so als altaveus.
    /// Si en canvi tries tu una altra sortida, els auriculars encara hi són i no toquem res.
    private func protectSpeakers(previous: OutputDevice?, hadHeadphones: Bool, current: OutputDevice?) {
        if let speakers = mutedSpeakers, current?.uid != speakers.uid {
            speakers.setMuted(false)
            mutedSpeakers = nil
        }
        guard muteOnDisconnect, hadHeadphones, let previous, previous.bluetoothAddress != nil,
              let current, current.isBuiltIn, !current.muted else { return }
        // macOS pot trigar un moment a treure de la llista els que s'han desconnectat.
        for delay in [0, 0.3, 1] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.mutedSpeakers == nil, self.device?.uid == current.uid,
                      !OutputDevice.all.contains(where: { $0.uid == previous.uid }) else { return }
                current.setMuted(true)
                self.mutedSpeakers = current
            }
        }
    }

    func setAmbientLevel(_ level: Int) {
        guard level != ambientLevel else { return }
        ambientLevel = level
        headphones.set(.ambient(level: level))
    }

    /// Els auriculars manen: si canvies de mode tocant-los, l'app ho segueix.
    private func headphonesReport(_ noise: Headphones.Noise, tapped: Bool = false) {
        if tapped, tapsOn, let side = noiseSide { return countNoiseTap(side) }
        switch noise {
        case .cancelling: if mode == .ambient || mode == .off { mode = .cancelling }
        case .ambient(let level): mode = .ambient; ambientLevel = min(max(level, 1), 20)
        case .off: mode = .off
        }
        refresh()
    }

    // MARK: So

    /// Ajusta els filtres i volums. No para ni engega res.
    /// L'equalitzador és de cada sortida; el volum extra i les millores, de totes;
    /// el so que tapa el soroll, només de la que ajustes.
    private func applySound() {
        let extra = (nightMode ? Self.nightBands : []) + hearingBands
        var shown = 0.0
        let delays = syncDelays()
        for output in outputs where isActive(output) {
            let channel = channels[output.uid]
            channel?.delay.seconds = delays[output.uid] ?? 0
            channel?.tone.ticks = syncTest
            let model = model(of: output), touch = model != nil, rate = output.sampleRate
            let bands = touch ? (enabled ? correction(output) : []) + extra : []
            let preamp = (channel?.equalizer ?? Equalizer()).update(bands: bands, sampleRate: rate)
            if output.uid == focused?.uid { shown = preamp }
            guard let channel else { continue }
            channel.booster.update(decibels: boosting && touch ? boost - preamp : 0, sampleRate: rate)
            channel.booster.setEnhancements(leveling: touch && (leveling || nightMode), crossfeed: touch && crossfeed && model?.isSpeaker != true)
            let here = output.uid == focused?.uid && touch
            channel.isolation.update(.init(masking: here && mode == .silence, deep: deepMask, maskLevel: maskLevel,
                                           liftQuiet: here && mode == .music), sampleRate: rate)

            let route = route(output)
            channel.rest.volume = route.all ? 1 : 0
            for app in apps {
                let sound = sound(of: app), strip = channel.strip(app.id)
                strip.volume = sound.muted || !route.includes(app.id) ? 0 : sound.volume
                strip.equalizer.update(bands: appStyles.indices.contains(sound.style) ? appStyles[sound.style].bands : [],
                                       sampleRate: rate)
            }
        }
        preamp = shown
    }

    func syncOffset(_ output: OutputDevice) -> Double { syncOffsets[output.uid] ?? 0 }
    func setSyncOffset(_ seconds: Double, _ output: OutputDevice) { syncOffsets[output.uid] = seconds == 0 ? nil : seconds }

    /// Retarda les sortides ràpides perquè totes sonin alhora que la més lenta.
    private func syncDelays() -> [String: Double] {
        let active = outputs.filter(isActive)
        guard active.count > 1 else { return [:] }
        let slowest = active.map(\.latency).max() ?? 0
        let wanted = Dictionary(uniqueKeysWithValues: active.map { ($0.uid, slowest - $0.latency + syncOffset($0)) })
        let least = wanted.values.min() ?? 0
        return wanted.mapValues { min($0 - least, 0.9) }
    }

    private static func manual(_ tones: [Double]) -> [Band] {
        zip(toneControls, tones).filter { $0.1 != 0 }.map { $0.0.band($0.1) }
    }

    /// Les barres que has mogut: les cinc de sempre o, amb l'equalitzador avançat, les deu bandes.
    private func manualBands(_ tones: [Double], _ fine: [Double]) -> [Band] {
        advancedEQ ? zip(fineControls, fine).filter { $0.1 != 0 }.map { $0.0.band($0.1) } : Self.manual(tones)
    }

    /// Volum de les sortides: si el canvies amb les tecles (F11, F12), el panell s'actualitza al moment.
    private var volumeWatched: Set<AudioObjectID> = []
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        guard let self, !self.volumeRefreshPending else { return }
        // Les tecles envien molts avisos seguits: n'agrupem uns quants en un sol redibuix.
        self.volumeRefreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.volumeRefreshPending = false
            self?.objectWillChange.send()
        }
    }
    private var volumeRefreshPending = false

    private static let volumeAddresses: [AudioObjectPropertyAddress] =
        [(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, 0), (kAudioDevicePropertyMute, 0),
         (kAudioDevicePropertyVolumeScalar, 0), (kAudioDevicePropertyVolumeScalar, 1), (kAudioDevicePropertyVolumeScalar, 2)]
        .map { AudioObjectPropertyAddress(mSelector: $0.0, mScope: kAudioObjectPropertyScopeOutput, mElement: $0.1) }

    private func watchVolumes(_ ids: Set<AudioObjectID>) {
        for id in volumeWatched.subtracting(ids) {
            for var address in Self.volumeAddresses { AudioObjectRemovePropertyListenerBlock(id, &address, .main, volumeListener) }
        }
        for id in ids.subtracting(volumeWatched) {
            for var address in Self.volumeAddresses where AudioObjectHasProperty(id, &address) {
                AudioObjectAddPropertyListenerBlock(id, &address, .main, volumeListener)
            }
        }
        volumeWatched = ids
    }

    private func watch(_ ids: Set<AudioObjectID>) {
        var address = propertyAddress(kAudioDevicePropertyNominalSampleRate)
        for id in watched.subtracting(ids) { AudioObjectRemovePropertyListenerBlock(id, &address, .main, listener) }
        for id in ids.subtracting(watched) { AudioObjectAddPropertyListenerBlock(id, &address, .main, listener) }
        watched = ids
    }

    /// Les fonts d'una sortida. La principal ho captura tot, fins i tot el que no hi ha
    /// de sonar (a volum 0): si no, macOS ho reproduiria igualment pel seu compte.
    private func session(for output: OutputDevice) -> OutputChannel.Session {
        let route = route(output), main = isMain(output), running = channels[output.uid]?.running
        // Un cop una app té canal propi el conserva: treure'l faria un tall en passar pel 100 %.
        let own = apps.filter { app in
            let included = route.includes(app.id)
            if !main && !included { return false }
            return !included || !route.all || sound(of: app) != .normal || running?.apps[app.id] != nil
        }
        let hidden = main ? [] : apps.filter { !route.includes($0.id) }
        return .init(device: output, continuous: syncTest || output.uid == focused?.uid && mode == .silence,
                     rest: main || route.all ? (own + hidden).flatMap(\.processes).sorted() : nil,
                     apps: Dictionary(uniqueKeysWithValues: own.map { ($0.id, $0.processes) }))
    }

    func refresh() {
        guard !loading else { return }
        guard live else { return applySound() }
        failure = nil
        let current = OutputDevice.current
        let before = (device: device, headphone: headphone, focus: focused?.uid)
        (device, outputs) = (current, OutputDevice.all)
        if current?.uid != before.device?.uid {
            protectSpeakers(previous: before.device, hadHeadphones: before.device.flatMap(assignedHeadphone) != nil,
                            current: current)
        }
        let target = focused
        let model = target.flatMap(assignedHeadphone)
        if target?.uid != before.focus || model?.id != before.headphone?.id {
            headphone = model
            mode = .off   // si els auriculars tenen control, ara ens diran el seu mode real
            loadSettings()
        }
        headphones.extras = model?.hasExtras == true
        let address = model?.controlsNoise == true ? target?.bluetoothAddress : nil
        headphones.connect(to: address)
        if address == nil || linked { linkSince = nil }
        else if linkSince == nil {
            linkSince = Date()
            // Perquè el panell digui «no responen» si passa massa estona.
            DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.objectWillChange.send() }
        }
        completeSharing()
        completeSwitching()

        // La principal només cal si hi ha alguna cosa a fer. Un cop en marxa no
        // parem en passar per 0, perquè se sentiria un tall en moure una barra.
        let extras = outputs.filter { !isMain($0) && route($0).active }
        let main = outputs.filter { isMain($0) && mainNeeded(sharing: !extras.isEmpty) }
        let wanted = main.isEmpty ? [] : main + extras
        for (uid, channel) in channels where !wanted.contains(where: { $0.uid == uid }) {
            channel.stop()
            channels[uid] = nil
        }
        watch(Set(wanted.map(\.id) + [current?.id].compactMap { $0 }))
        watchVolumes(Set(outputs.map(\.id)))
        for output in wanted where channels[output.uid] == nil { channels[output.uid] = OutputChannel() }
        applySound()
        updateTone()
        for output in wanted {
            do {
                let wanted = session(for: output)
                // Una sortida sense cap app oberta que hi hagi de sonar no té res a capturar.
                if wanted.rest == nil && wanted.apps.isEmpty { channels[output.uid]?.stop() }
                else { try channels[output.uid]?.run(wanted) }
            } catch {
                failure = "\(output.name): " + ((error as? AudioEngine.Failure)?.message ?? "\(error)")
            }
        }
    }

    private func mainNeeded(sharing: Bool) -> Bool {
        guard let device else { return false }
        let route = route(device), running = channels[device.uid]?.running != nil
        let touch = model(of: device) != nil
        let equalizing = enabled && (running || !correction(device).isEmpty)
        let here = device.uid == focused?.uid
        return sharing || !route.all || apps.contains { !route.includes($0.id) || sound(of: $0) != .normal }
            || touch && (equalizing || boosting || leveling || nightMode || crossfeed || !hearingBands.isEmpty
                         || here && (mode == .silence || mode == .music || testStep != nil))
    }
}
