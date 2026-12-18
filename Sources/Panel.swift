import SwiftUI
import UniformTypeIdentifiers

struct Panel: View {
    @ObservedObject var model: Model
    @StateObject private var measure = Measure()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.tab == .advanced {
                Button { model.tab = .sound } label: { Label("Torna", systemImage: "chevron.left") }
                    .buttonStyle(.link)
            } else {
                Picker("Secció", selection: $model.tab) {
                    ForEach(Tab.main) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if model.soundSourceOpen {
                card(.orange) {
                    Text("SoundSource està obert i reprodueix una còpia del so: ho sentiràs tot doblat. Fes servir només una de les dues apps.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Button("Tanca SoundSource") { model.quitSoundSource() }
                }
            }
            scrolling(VStack(alignment: .leading, spacing: 12) {
                switch model.tab {
                case .sound: soundTab
                case .mix: mixTab
                case .advanced: advanced
                }
            })
            ResizeHandle(height: $model.panelHeight)
        }
        .padding(16)
        .padding(.bottom, -10)
        .frame(width: 380)
        .animation(.easeOut(duration: 0.15), value: model.mode)
        .animation(.easeOut(duration: 0.15), value: model.expanded)
    }

    /// Ocupa el que calgui i, si és més alt que el panell, es desplaça. Es mesura el contingut
    /// en lloc de fer servir ViewThatFits: dins la barra de menú, aquell es quedava a alçada zero.
    private func scrolling<Content: View>(_ content: Content) -> some View {
        ScrollView {
            content
                .padding(.trailing, measure.height > model.panelHeight ? 8 : 0)
                .background(GeometryReader { Color.clear.preference(key: ContentHeight.self, value: $0.size.height) })
        }
        .frame(height: max(min(measure.height, model.panelHeight), 60))
        .onPreferenceChange(ContentHeight.self) { height in
            if abs(height - measure.height) > 0.5 { measure.height = height }
        }
    }

    private func fold(_ id: String) -> Binding<Bool> {
        Binding(get: { model.expanded.contains(id) },
                set: { if $0 { model.expanded.insert(id) } else { model.expanded.remove(id) } })
    }

    /// Connecta d'un clic uns auriculars enllaçats i els fa servir, com des del menú Bluetooth.
    private var connectMenu: some View {
        Menu {
            if model.bluetoothOff {
                Text("El Bluetooth està apagat")
                Button("Obre els ajustos de Bluetooth") { open("com.apple.BluetoothSettings") }
            } else if model.paired.isEmpty {
                Text("Tots els dispositius enllaçats ja estan connectats")
                Button("Enllaça'n de nous…") { open("com.apple.BluetoothSettings") }
            } else {
                Section("Connecta i fes servir") {
                    ForEach(model.paired) { device in
                        Button(model.isConnecting(device) ? "\(device.name) (connectant…)" : device.name) { model.use(device) }
                            .disabled(model.isConnecting(device))
                    }
                }
            }
        } label: {
            Image(systemName: model.bluetoothOff ? "antenna.radiowaves.left.and.right.slash" : "antenna.radiowaves.left.and.right")
                .font(.system(size: 14))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Connecta uns auriculars")
        .accessibilityLabel("Connecta uns auriculars")
        .onAppear { model.updatePaired() }
    }

    // MARK: Pestanya So

    @ViewBuilder private var soundTab: some View {
        if let name = model.connectFailed { connectError(name) }
        if model.adjustable.count > 1 { deviceSwitcher }
        chooser
        if model.connection != .ready { notice }
        if model.headphone != nil {
            if [HeadphoneModel.other.id, HeadphoneModel.otherSony.id].contains(model.headphone?.id) && model.imported.isEmpty { guide }
            if model.headphone?.isSpeaker != true {
                Fold(title: "Soroll", icon: model.mode.icon, summary: title, expanded: fold("noise")) { noise }
            }
            Fold(title: "Equalitzador", icon: "slider.vertical.3", summary: model.enabled ? model.presets[model.preset].name : "Apagat",
                 expanded: fold("eq"), toggle: $model.enabled) { sound }
            Fold(title: "Volum extra", icon: "speaker.wave.3.fill",
                 summary: model.boosting ? String(format: "+%.0f dB", model.boost) : "Apagat",
                 expanded: fold("volume"), toggle: $model.boosting) { volume }
            Fold(title: "Millores", icon: "sparkles", summary: improvementsSummary, expanded: fold("better")) { improvements }
        }
    }

    // MARK: Capçalera

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: model.focused.map(model.isHeadphones) == true ? "headphones" : "hifispeaker.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(model.mode.color.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.focused?.name ?? "Sense sortida de so").font(.title3.weight(.semibold)).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(statusText).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    if let battery = model.battery(model.focused) {
                        Label(battery, systemImage: "battery.75percent")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            .accessibilityLabel("Bateria: \(battery)")
                    }
                }
            }
            Spacer()
            connectMenu
            Menu {
                Button("Configuració avançada i tocs") { model.tab = .advanced }
                Divider()
                Toggle("Obre en iniciar sessió", isOn: Binding(get: { model.opensAtLogin },
                                                               set: { model.opensAtLogin = $0 }))
                Divider()
                Button("Importa una correcció AutoEq…", action: importFile).disabled(model.headphone == nil)
                if !model.imported.isEmpty { Button("Treu la correcció importada") { model.removeImported() } }
                Divider()
                Button("Permís de Bluetooth…") { openPrivacy("Privacy_Bluetooth") }
                Button("Permís de captura d'àudio…") { openPrivacy("Privacy_ScreenCapture") }
                Divider()
                Button("Surt") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").font(.system(size: 15))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Opcions")
        }
    }

    private var chooser: some View {
        Picker("Quin model és?", selection: Binding(get: { model.headphone?.id },
                                                              set: { model.assign($0) })) {
            Text("Cap: no toquis el so").tag(String?.none)
            Section("Auriculars") {
                ForEach(HeadphoneModel.all.filter { !$0.isSpeaker }) { Text($0.name).tag(Optional($0.id)) }
                Text(HeadphoneModel.otherSony.name).tag(Optional(HeadphoneModel.otherSony.id))
                Text(HeadphoneModel.other.name).tag(Optional(HeadphoneModel.other.id))
            }
            Section("Altaveus") {
                ForEach(HeadphoneModel.all.filter(\.isSpeaker)) { Text($0.name).tag(Optional($0.id)) }
            }
        }
        .disabled(model.focused == nil)
    }

    /// Quan sonen diverses sortides, tria quina ajustes.
    private var deviceSwitcher: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Quin dispositiu vols ajustar?").font(.callout.weight(.semibold))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                ForEach(model.adjustable, id: \.uid) { output in
                    let on = output.uid == model.focused?.uid
                    Button { model.focus(output) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: model.icon(output)).frame(width: 18)
                                .foregroundStyle(on ? Color.white : .secondary)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(output.name).font(.callout.weight(on ? .semibold : .regular)).lineLimit(1)
                                if model.isMain(output) {
                                    Text("Principal").font(.caption2).foregroundStyle(on ? Color.white.opacity(0.8) : .secondary)
                                }
                            }
                            .foregroundStyle(on ? Color.white : .primary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(on ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.06)),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ajusta \(output.name)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private var statusColor: Color {
        switch model.connection {
        case .ready: return .green
        case .connecting, .unassigned, .noResponse: return .orange
        case .noBluetooth, .failed, .bluetoothOff: return .red
        }
    }

    private var statusText: String {
        switch model.connection {
        case .ready: return "A punt"
        case .connecting: return "Connectant…"
        case .noResponse: return "No responen"
        case .bluetoothOff: return "Bluetooth apagat"
        case .unassigned: return "Sense model triat"
        case .noBluetooth: return "Falta un permís"
        case .failed: return "Hi ha un problema amb el so"
        }
    }

    private var notice: some View {
        card(statusColor) {
            Text(noticeText).font(.callout).fixedSize(horizontal: false, vertical: true)
            switch model.connection {
            case .noBluetooth: Button("Obre els permisos") { openPrivacy("Privacy_Bluetooth") }
            case .bluetoothOff: Button("Obre els ajustos de Bluetooth") { open("com.apple.BluetoothSettings") }
            case .noResponse: Button("Torna-ho a provar") { model.retryLink() }
            case .failed: Button("Torna-ho a provar") { model.refresh() }
            case .unassigned: Button("Obre els ajustos de so") { open("com.apple.Sound-Settings.extension") }
            default: EmptyView()
            }
        }
    }

    private func connectError(_ name: String) -> some View {
        card(.red) {
            Text(model.bluetoothOff ? "El Bluetooth del Mac està apagat: activa'l per connectar \(name)."
                 : "No s'han pogut connectar «\(name)». Comprova que estiguin encesos, fora de l'estoig, a prop i que no els faci servir un altre aparell (el mòbil, per exemple).")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                if model.bluetoothOff { Button("Obre els ajustos de Bluetooth") { open("com.apple.BluetoothSettings") } }
                else if let device = model.paired.first(where: { $0.name == name }) { Button("Torna-ho a provar") { model.use(device) } }
                Button("Tanca") { model.dismissConnectError() }
            }
            .controlSize(.small)
        }
    }

    private var noticeText: String {
        switch model.connection {
        case .ready: return ""
        case .connecting: return "Connectant amb els auriculars per poder canviar el mode de soroll."
        case .noResponse: return "Els auriculars sonen però no responen al canal de control. Prova de desar-los a l'estoig uns segons i tornar-te'ls a posar, o desconnecta'ls del mòbil si hi estan connectats."
        case .bluetoothOff: return "El Bluetooth del Mac està apagat: sense Bluetooth no es pot canviar el mode de soroll ni connectar auriculars."
        case .unassigned: return "Si això són uns auriculars, tria'n el model aquí dalt. Si no, posa'ls com a sortida de so."
        case .noBluetooth: return "Activa «Routa» a Bluetooth per poder canviar el mode de soroll."
        case .failed: return model.failure ?? ""
        }
    }

    /// Mini guia per a models que no són a la llista.
    private var guide: some View {
        card(.accentColor) {
            Text("Adapta'l als teus auriculars").font(.callout.weight(.semibold))
            Text("1. Busca el teu model a AutoEq.\n2. Baixa'n el fitxer «ParametricEQ.txt».\n3. Importa'l aquí i retoca les barres al teu gust.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Obre AutoEq") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/jaakkopasanen/AutoEq/tree/master/results")!)
                }
                Button("Importa el fitxer…", action: importFile)
            }
        }
    }

    private func card<Content: View>(_ color: Color, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
    }

    private func importFile() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.message = "Tria un fitxer ParametricEQ.txt d'AutoEq"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if !model.importCorrection(text) {
            let alert = NSAlert()
            alert.messageText = "Aquest fitxer no s'ha pogut importar"
            alert.informativeText = "Ha de ser el «ParametricEQ.txt» d'AutoEq, amb 19 filtres com a màxim."
            alert.runModal()
        }
    }

    // MARK: Soroll

    private var noise: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(model.modes) { ModeButton(mode: $0, selected: model.mode == $0, action: model.select) }
            }
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.callout.weight(.semibold))
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if !controlsNoise {
                        Text("Si els teus auriculars tenen cancel·lació, activa-la des dels auriculars.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if model.mode == .silence { maskControls }
                if model.mode == .ambient { ambientControls }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(model.mode.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        }
        .disabled(controlsNoise && !model.linked)
        .opacity(controlsNoise && !model.linked ? 0.45 : 1)
    }

    /// Cancel·lació i ambient als mateixos auriculars (Sony).
    private var controlsNoise: Bool { model.canControlNoise }
    private var sonyLinked: Bool { model.headphone?.controlsNoise == true && model.linked }

    private var title: String {
        controlsNoise || model.mode != .off ? model.mode.title : "So normal"
    }

    private var detail: String {
        if controlsNoise { return model.mode.detail }
        switch model.mode {
        case .silence: return "Un so suau que tapa el soroll de fora. Si poses música, desapareix."
        case .music: return "Apuja les parts fluixes de la música perquè no se't coli el soroll."
        default: return "Sense so suau ni reforç."
        }
    }

    private var maskControls: some View {
        Group {
            Text("Què vols tapar?").font(.callout)
            Picker("Què vols tapar?", selection: $model.deepMask) {
                Text("Veus").tag(false)
                Text("Motors i ventilació").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            LabeledSlider(low: "Fluix", high: "Fort", label: "Intensitat del so suau",
                          value: $model.maskLevel, range: 0...1, color: model.mode.color)
        }
    }

    private var ambientControls: some View {
        LabeledSlider(low: "Poc", high: "Molt", label: "Quantitat de so ambient",
                      value: Binding(get: { Double(model.ambientLevel) },
                                     set: { model.setAmbientLevel(Int($0.rounded())) }),
                      range: 1...20, color: model.mode.color)
    }

    // MARK: Volum

    private var volume: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledSlider(low: "Normal", high: "Màxim", label: "Volum extra",
                          value: Binding(get: { model.boost }, set: { model.boost = $0.rounded() }),
                          range: 0...12, color: .orange)
            Text(volumeDetail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(!model.boosting)
        .opacity(model.boosting ? 1 : 0.5)
    }

    private var volumeDetail: String {
        if model.boost >= 8 { return "Molt fort: fes-lo servir poca estona per protegir l'oïda." }
        if model.preamp < -0.05 {
            return String(format: "També recupera els %.1f dB que abaixa l'equalitzador.", -model.preamp)
        }
        return "Més fort que el volum màxim del Mac."
    }

    // MARK: Equalitzador

    private var sound: some View {
        VStack(alignment: .leading, spacing: 10) {
            let presets = model.presets
            // Una fila de botons amb icona, com els modes de soroll: sempre a la vista i sense saltar de línia.
            if presets.count > 1 {
                HStack(alignment: .top, spacing: 2) {
                    ForEach(presets.indices, id: \.self) { i in
                        PresetButton(preset: presets[i], selected: model.preset == i) { model.preset = i }
                    }
                }
            }
            Text(presets[model.preset].detail).font(.callout).foregroundStyle(.secondary)

            if model.advancedEQ && model.eqLine {
                LineEQ(values: $model.fine, names: fineControls.map(\.name), color: Theme.equalizer)
                    .padding(.vertical, 12).padding(.horizontal, 8)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            } else {
            HStack(spacing: 0) {
                if model.advancedEQ {
                    ForEach(fineControls.indices, id: \.self) { i in
                        ToneSlider(name: fineControls[i].name, value: $model.fine[i], compact: true, unit: "Hz")
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ForEach(toneControls.indices, id: \.self) { i in
                        ToneSlider(name: toneControls[i].name, value: $model.tones[i])
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, model.advancedEQ ? 4 : 0)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack {
                Toggle("Avançat: 10 bandes", isOn: $model.advancedEQ)
                    .toggleStyle(.checkbox).font(.caption)
                    .help("Deu bandes, de 31 Hz a 16 kHz, en lloc de les cinc barres")
                if model.advancedEQ {
                    Picker("Vista", selection: $model.eqLine) {
                        Image(systemName: "slider.vertical.3").help("Barres").tag(false)
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").help("Línia").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
                    .accessibilityLabel("Vista de l'equalitzador: barres o línia")
                }
                Spacer()
                Button("Restableix") { if model.advancedEQ { model.fine = Model.flatFine } else { model.tones = Model.flat } }
                    .controlSize(.small)
                    .disabled((model.advancedEQ ? model.fine : model.tones).allSatisfy { $0 == 0 })
            }
        }
        .disabled(!model.enabled)
        .opacity(model.enabled ? 1 : 0.5)
    }

    // MARK: Millores

    private var improvementsSummary: String {
        let on = [model.leveling, model.nightMode, model.crossfeed, model.hearingOn && model.hearing != nil,
                  model.autoStyles, model.networkModes].filter { $0 }.count
        return on == 0 ? "Cap" : on == 1 ? "1 activa" : "\(on) actives"
    }

    private var improvements: some View {
        VStack(alignment: .leading, spacing: 10) {
            profilesRow
            Divider()
            setting("Volum igualat", "Que cap vídeo, anunci ni cançó soni molt més fort que la resta.",
                    model.leveling) { model.leveling = $0 }
            setting("Mode nit", "Menys greus i explosions, i diàlegs més clars. Iguala el volum.",
                    model.nightMode) { model.nightMode = $0 }
            if model.headphone?.isSpeaker != true { setting("So més natural", "Barreja una mica els dos canals, com si escoltessis uns altaveus. Cansa menys.",
                    model.crossfeed) { model.crossfeed = $0 } }
            Divider()
            if let step = model.testStep {
                hearingTest(step)
            } else {
                setting("Ajust a la teva oïda", model.hearing == nil ? "Fes la prova per crear-lo: dura uns dos minuts."
                        : "Apuja el que et costa més de sentir.", model.hearing == nil ? nil : model.hearingOn) {
                    model.hearingOn = $0
                }
                Button(model.hearing == nil ? "Fes la prova d'oïda" : "Torna a fer la prova") { model.startHearingTest() }
                    .controlSize(.small)
            }
            Divider()
            setting("Estil segons l'app", "Les trucades i els pòdcasts amb veu clara, i la música i el vídeo com vulguis.",
                    model.autoStyles) { model.autoStyles = $0 }
            setting("Mode de soroll segons on siguis", "Cada xarxa Wi-Fi que afegeixis, amb el seu mode.",
                    model.networkModes) { model.networkModes = $0 }
            Divider()
            // Un botó normal (text blanc o negre), que es llegeix millor que un enllaç blau sobre fons fosc.
            Button { model.tab = .advanced } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape").foregroundStyle(.secondary)
                    Text("Més opcions").font(.callout.weight(.medium))
                    Spacer()
                    Text("Configuració avançada").font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Més opcions a Configuració avançada")
        }
    }

    /// Perfils: tots els ajustos d'un clic. Una fila que es desplaça si n'hi ha molts.
    private var profilesRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Perfils").font(.callout)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.profiles) { profile in
                        let current = model.currentProfile == profile.id
                        Button { model.apply(profile) } label: {
                            Text(profile.name).font(.callout.weight(current ? .semibold : .regular))
                                .padding(.horizontal, 11).padding(.vertical, 5)
                                .foregroundStyle(current ? Color.white : .primary)
                                .background(current ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                            in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Mode, estil, volum extra i millores d'un clic")
                        .contextMenu {
                            Button("Desa-hi el que tens ara") { model.saveProfile(profile.name) }
                            Button("Esborra «\(profile.name)»", role: .destructive) { model.deleteProfile(profile) }
                        }
                    }
                    Button { askProfileName() } label: {
                        Label(model.profiles.isEmpty ? "Desa el que tens ara" : "Desa", systemImage: "plus")
                            .font(.callout).padding(.horizontal, 10).padding(.vertical, 5)
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3])))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if model.profiles.isEmpty {
                Text("Desa el mode, l'estil i les millores amb un nom (per exemple «Estudiar») per tornar-hi d'un clic.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func askProfileName() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Nom del perfil"
        alert.informativeText = "Es desaran el mode de soroll, l'estil, el volum extra i les millores que tens ara."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = "Estudiar"
        alert.accessoryView = field
        alert.addButton(withTitle: "Desa")
        alert.addButton(withTitle: "Cancel·la")
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { model.saveProfile(field.stringValue) }
    }

    private func hearingTest(_ step: Int) -> some View {
        card(.indigo) {
            Text("Prova d'oïda · \(step + 1) de \(hearingFrequencies.count)").font(.callout.weight(.semibold))
            Text("Posa't en un lloc tranquil. Sentiràs un to intermitent de \(frequencyName(hearingFrequencies[step])): mou la barra fins que gairebé no el sentis.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            LabeledSlider(low: "No el sento", high: "Fort", label: "Volum del to",
                          value: $model.testLevel, range: -90...(-20), color: .indigo)
            HStack {
                Button("Cancel·la") { model.cancelHearingTest() }
                Spacer()
                Button(step + 1 == hearingFrequencies.count ? "Acaba" : "Següent") { model.nextHearingStep() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func frequencyName(_ frequency: Double) -> String {
        frequency < 1000 ? "\(Int(frequency)) Hz" : "\(Int(frequency / 1000)) kHz"
    }

    // MARK: Pestanya Apps i sortides

    @ViewBuilder private var mixTab: some View {
        if model.connection == .failed { notice }
        Fold(title: "Apps", icon: "app.badge", summary: model.apps.isEmpty ? "Cap" : "\(model.apps.count)",
             expanded: fold("apps")) { apps }
        Fold(title: "Sortides", icon: "hifispeaker.2", summary: activeOutputs, expanded: fold("outputs")) { outputs }
            .onAppear { model.updateApps(); model.updatePaired() }
            .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
                model.updateApps(); model.updatePaired()
            }
    }

    private var activeOutputs: String {
        let count = model.outputs.filter(model.isActive).count
        return count == 1 ? "1 activa" : "\(count) actives"
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.apps.isEmpty {
                Text("Cap aplicació no està fent servir el so. Reprodueix alguna cosa i apareixerà aquí.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.apps) { AppRow(model: model, app: $0, expanded: fold("app." + $0.id)) }
            Text("Toca una app per canviar-ne l'estil i on sona. Un navegador compta com una sola app: per separar pestanyes hi ha l'extensió de Chrome.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var outputs: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ShareChoice(title: "El mateix a totes", detail: "Totes sonen igual", icon: "square.stack.3d.up.fill",
                            on: model.sameEverywhere) { model.sameEverywhere = true }
                ShareChoice(title: "Tria per a cadascuna", detail: "Apps separades", icon: "square.split.2x1.fill",
                            on: !model.sameEverywhere) { model.sameEverywhere = false }
            }
            ForEach(model.outputs.sorted { model.isMain($0) && !model.isMain($1) }, id: \.uid) {
                OutputRow(model: model, output: $0, expanded: fold("out." + $0.uid))
            }
            Text(model.sameEverywhere ? "Activa l'interruptor de cada sortida on vulguis sentir el so."
                 : "Marca, a cada sortida activa, quines apps hi sonen.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.adjustable.count > 1 { sync }
            Divider().padding(.vertical, 2)
            bluetooth
        }
    }

    /// Cada dispositiu té el seu retard: els ràpids s'esperen als lents. El Bluetooth no sempre
    /// declara tot el que té, i per això es pot afinar a mà amb l'ajuda d'un tic.
    private var sync: some View {
        card(.teal) {
            HStack {
                Label("Que sonin alhora", systemImage: "metronome").font(.callout.weight(.semibold))
                Spacer()
                Toggle("Prova amb tics", isOn: $model.syncTest).toggleStyle(.button).controlSize(.small)
            }
            Text(model.syncTest
                 ? "Sona un tic cada segon a tots. Si en un dispositiu arriba abans, mou-lo cap a «Més tard» fins que se sentin com un de sol."
                 : "Ja es compensa sol el retard que declara cada dispositiu. Si encara se senten desfasats, fes la prova amb tics.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(model.adjustable, id: \.uid) { output in
                let offset = model.syncOffset(output)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(output.name).font(.caption.weight(.medium)).lineLimit(1)
                        Spacer()
                        Text(offset == 0 ? "Automàtic" : String(format: "%+.0f ms", offset * 1000))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Text("Abans").font(.caption2).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { offset * 1000 },
                                              set: { model.setSyncOffset(($0 / 5).rounded() * 5 / 1000, output) }),
                               in: -300...300)
                            .accessibilityLabel("Retard de \(output.name)")
                            .accessibilityValue(String(format: "%.0f mil·lisegons", offset * 1000))
                        Text("Més tard").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if model.adjustable.contains(where: { model.syncOffset($0) != 0 }) {
                Button("Torna a l'automàtic") { model.adjustable.forEach { model.setSyncOffset(0, $0) } }
                    .buttonStyle(.link).font(.caption)
            }
        }
    }

    private var bluetooth: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Connecta més auriculars Bluetooth", systemImage: "dot.radiowaves.left.and.right")
                    .font(.callout.weight(.semibold))
                Spacer()
                if model.paired.count > 1 {
                    Button("Connecta'ls tots") { model.paired.forEach(model.share) }
                        .controlSize(.small)
                        .disabled(model.paired.allSatisfy(model.isConnecting))
                }
            }
            ForEach(model.paired) { device in
                HStack(spacing: 10) {
                    Image(systemName: "headphones").frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.08), in: Circle()).accessibilityHidden(true)
                    Text(device.name).font(.callout).lineLimit(1)
                    Spacer()
                    if model.isConnecting(device) {
                        ProgressView().controlSize(.small)
                        Text("Connectant…").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button("Connecta") { model.share(with: device) }.controlSize(.small)
                    }
                }
                .padding(8)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }
            if model.paired.isEmpty {
                Text("Ara no hi ha cap altre auricular enllaçat i desconnectat. Per afegir-ne de nous, enllaça'ls primer a Ajustos del Sistema › Bluetooth.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Obre els ajustos de Bluetooth") { open("com.apple.BluetoothSettings") }.controlSize(.small)
            }
            if let name = model.connectFailed {
                Text(model.bluetoothOff ? "El Bluetooth del Mac està apagat: activa'l per connectar \(name)."
                     : "No s'ha pogut connectar \(name). Comprova que estigui encès, fora de l'estoig, a prop i que no l'estigui fent servir un altre aparell (el mòbil, per exemple).")
                    .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Text("Sí, en pots connectar diversos alhora: cadascun apareix a dalt com una sortida, ja activada i amb la seva correcció. Amb tres o més, el Bluetooth del Mac pot fer petits talls.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Avançat

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Configuració avançada").font(.headline)
            if sonyLinked { batteryRow }
            if model.hasExtras && model.linked {
                if !model.tapsOn { touches }
            } else if !model.hasExtras {
                Text("Amb aquests auriculars no es pot canviar el sensor ni distingir l'esquerre del dret. Sí que pots triar què fan 1, 2 i 3 tocs (o pressions).")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            tapChoices
            sensor
            automatic
            shortcuts
            customization
        }
        .onAppear { model.readBattery() }
    }

    private var batteryRow: some View {
        HStack(spacing: 16) {
            if let single = model.options.singleBattery, model.options.battery == nil {
                battery("Bateria", single)
            } else {
                battery("Esquerre", model.options.battery?.left)
                battery("Dret", model.options.battery?.right)
                battery("Estoig", model.options.caseBattery)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func battery(_ name: String, _ level: Int?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.caption).foregroundStyle(.secondary)
            Text(level.map { $0 > 0 ? "\($0) %" : "–" } ?? "–").font(.callout.weight(.medium).monospacedDigit())
                .foregroundStyle((level ?? 100) <= 20 && (level ?? 0) > 0 ? Color.red : .primary)
        }
        .accessibilityElement(children: .combine)
    }

    private var touches: some View {
        let options = model.options
        return card(.blue) {
            Text("Què fa cada costat").font(.callout.weight(.semibold))
            if let left = options.left, let right = options.right {
                touchPicker("Auricular esquerre", left, volume: "Abaixa el volum") { model.setTouch(left: $0, right: right) }
                Divider()
                touchPicker("Auricular dret", right, volume: "Apuja el volum") { model.setTouch(left: left, right: $0) }
                if left == .noise || right == .noise, let cycle = options.cycle {
                    Divider()
                    Picker("Un toc alterna", selection: Binding(get: { cycle }, set: { model.setCycle($0) })) {
                        ForEach(Headphones.Cycle.allCases) { Text(cycleName($0)).tag($0) }
                    }
                }
            } else {
                Text("Llegint els ajustos…").font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    /// Què fa cada toc, de cada costat. Amb els Sony, un costat és de música (ordres de reproducció)
    /// i l'altre de soroll (l'app compta els canvis de mode); amb la resta, no se sap quin costat ha estat.
    private var tapChoices: some View {
        card(.purple) {
            setting("Tria què fan els tocs", "Mentre és actiu, el Centre de control mostra Routa i les tecles de música controlen Spotify o Música.",
                    model.tapsOn) { model.tapsOn = $0 }
            if model.tapsOn {
                if let music = model.musicSide, let noise = model.noiseSide {
                    ForEach(TapControl.Side.allCases, id: \.self) { side in
                        Divider()
                        tapSide(side, music: side == music)
                        if side == noise {
                            Text("Cada toc fa sonar l'avís de mode dels auriculars; l'app hi torna a posar el mode que tenies i fa l'acció que has triat.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button { model.swapSides() } label: { Label("Posa la música a l'altre costat", systemImage: "arrow.left.arrow.right") }
                        .controlSize(.small)
                } else if model.hasExtras {
                    // Encara no estan connectats: els costats de sempre (esquerre soroll, dret música).
                    ForEach(TapControl.Side.allCases, id: \.self) { side in
                        Divider()
                        tapSide(side, music: side == .right)
                    }
                    Text(model.linked ? "Preparant els costats…" : "Quan es connectin, l'app hi posarà aquests costats.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(TapControl.Side.allCases, id: \.self) { side in
                        Divider()
                        tapSide(side, music: true, shared: true)
                    }
                    Text("Aquests auriculars envien el mateix des dels dos costats: el que triïs per a un s'aplica també a l'altre.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if model.tapAction(.init(side: model.musicSide ?? .right, count: 1)) != .playPause,
                   model.options.pauseWhenRemoved == true {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1 toc arriba igual que la pausa del sensor: si no la desactives, treure't els auriculars també farà aquesta acció.")
                            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Button("Desactiva la pausa en treure-te'ls") { model.setPauseWhenRemoved(false) }.controlSize(.small)
                    }
                }
                Divider()
                Text("Les accions de cançó funcionen amb Spotify i Música; la primera vegada macOS et demanarà permís. Amb 4 tocs o més, els auriculars canvien el volum pel seu compte.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let tap = model.lastTap {
                    Label("Darrer toc: \(tap.gesture.name) → \(tap.action.name) (\(tap.at.formatted(date: .omitted, time: .standard)))",
                          systemImage: "hand.tap")
                        .font(.caption)
                } else {
                    Label("Fes un toc per comprovar que arriba.", systemImage: "hand.tap").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Estil segons el tipus d'app i mode de soroll segons la xarxa.
    private var automatic: some View {
        card(.green) {
            Text("Automàtic").font(.callout.weight(.semibold))
            Text("S'activen a So › Millores.").font(.caption).foregroundStyle(.secondary)
            Divider()
            Text("Estil segons l'app\(model.autoStyles ? "" : " (apagat)")").font(.callout)
            Text("Cada tipus d'app sona amb el seu estil. Si a «Apps» li tries un altre estil, mana el teu.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            do {
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                    ForEach(AppKind.allCases) { kind in
                        GridRow {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(kind.name)
                                Text(kind.examples).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Picker(kind.name, selection: Binding(get: { model.kindStyle(kind) }, set: { model.setKindStyle($0, kind) })) {
                                ForEach(appStyles.indices, id: \.self) { Text(appStyles[$0].name).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                    }
                }
                .font(.callout)
            }
            Divider()
            Text("Mode de soroll segons on siguis\(model.networkModes ? "" : " (apagat)")").font(.callout)
            Text("En arribar a una xarxa Wi-Fi que hagis afegit, posa el mode que hi has triat. Després el pots canviar igualment.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            do {
                ForEach(model.networkRules) { rule in
                    HStack(spacing: 8) {
                        TextField("Nom", text: Binding(get: { rule.name }, set: { name in
                            if let i = model.networkRules.firstIndex(where: { $0.id == rule.id }) { model.networkRules[i].name = name }
                        }))
                        .textFieldStyle(.roundedBorder).frame(maxWidth: 130)
                        if rule.id == model.network {
                            Text("ara").font(.caption2.weight(.medium)).padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(Color.green.opacity(0.25)))
                        }
                        Spacer(minLength: 0)
                        Picker("Mode a \(rule.name)", selection: Binding(get: { Mode(rawValue: rule.mode) ?? .off }, set: { mode in
                            if let i = model.networkRules.firstIndex(where: { $0.id == rule.id }) { model.networkRules[i].mode = mode.rawValue }
                        })) {
                            ForEach(Mode.allCases) { Text($0.name).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        Button { model.networkRules.removeAll { $0.id == rule.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).accessibilityLabel("Treu \(rule.name)")
                    }
                    .font(.callout)
                }
                if model.network == nil {
                    Text("Ara no estàs connectat a cap xarxa.").font(.caption).foregroundStyle(.secondary)
                } else if model.currentRule == nil {
                    Button { model.addCurrentNetwork() } label: { Label("Afegeix la xarxa on ets ara", systemImage: "plus") }
                        .controlSize(.small)
                }
            }
        }
    }

    /// Colors de cada mode i de l'equalitzador.
    private var customization: some View {
        card(.pink) {
            Text("Personalització").font(.callout.weight(.semibold))
            ForEach(Theme.Item.allCases) { item in
                HStack(spacing: 8) {
                    Text(item.name).font(.callout).frame(width: 96, alignment: .leading)
                    HStack(spacing: 4) {
                        ForEach(Theme.palette, id: \.name) { swatch in
                            let selected = Theme.name(item) == swatch.name
                            Button { model.setColor(swatch.name, for: item) } label: {
                                Circle().fill(swatch.color.gradient)
                                    .frame(width: 15, height: 15)
                                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: selected ? 2 : 0).padding(-3))
                                    .padding(3)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(swatch.name)
                            .accessibilityLabel("\(item.name): \(swatch.name)")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }
            if Theme.changed {
                Button("Torna als colors de sempre") { model.resetColors() }.controlSize(.small)
            }
        }
    }

    private var shortcuts: some View {
        card(.orange) {
            setting("Dreceres de teclat", "Funcionen des de qualsevol app, sense obrir el panell.",
                    model.hotKeysOn) { model.hotKeysOn = $0 }
            if model.hotKeysOn {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                    ForEach(HotKeys.Command.allCases) { command in
                        GridRow {
                            ShortcutButton(model: model, command: command)
                            Text(command.name).font(.callout)
                        }
                    }
                }
                Text("Clica una drecera i prem la combinació nova (amb ⌘, ⌃ o ⌥). Esc ho cancel·la.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.shortcutsChanged {
                    Button("Torna a les de sempre") { model.resetShortcuts() }.controlSize(.small)
                }
            }
        }
    }

    /// `shared`: els auriculars no diuen quin costat has tocat, així que tots dos fan el mateix.
    private func tapSide(_ side: TapControl.Side, music: Bool, shared: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Auricular \(side.name.lowercased())").font(.callout.weight(.semibold))
                if !shared {
                    Text(music ? "música" : "soroll").font(.caption2.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill((music ? Color.purple : Color.teal).opacity(0.18)))
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(1...3, id: \.self) { count in
                    let gesture = TapControl.Gesture(side: shared ? .right : side, count: count)
                    GridRow {
                        Text(count == 1 ? "1 toc" : "\(count) tocs").foregroundStyle(.secondary)
                        Picker("\(side.name), \(count) tocs", selection: Binding(get: { model.tapAction(gesture) }, set: { action in
                            if shared {
                                TapControl.Side.allCases.forEach { model.setTapAction(.init(side: $0, count: count), action) }
                            } else {
                                model.setTapAction(gesture, action)
                            }
                        })) {
                            ForEach(TapControl.Action.allCases) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                    }
                }
            }
            .font(.callout)
        }
    }

    private func touchPicker(_ title: String, _ value: Headphones.Touch, volume: String,
                             _ set: @escaping (Headphones.Touch) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker(title, selection: Binding(get: { value }, set: set)) {
                Text("Reproducció").tag(Headphones.Touch.playback)
                Text("Mode de soroll").tag(Headphones.Touch.noise)
                Text("Res").tag(Headphones.Touch.nothing)
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 2) {
                ForEach(gestures(value, volume), id: \.0) { gesture, action in
                    GridRow {
                        Text(gesture).foregroundStyle(.secondary)
                        Text(action)
                    }
                }
            }
            .font(.caption)
        }
    }

    private func gestures(_ touch: Headphones.Touch, _ volume: String) -> [(String, String)] {
        switch touch {
        case .playback: return [("1 toc", "Pausa o reprèn"), ("2 tocs", "Cançó següent"), ("3 tocs", "Cançó anterior"),
                                ("4 tocs o més", volume), ("Mantenir", "Assistent de veu")]
        case .noise: return [("1 toc", "Canvia el mode de soroll"), ("4 tocs o més", volume),
                             ("Mantenir", "Sents l'entorn mentre hi tens el dit")]
        case .nothing: return [("Tocs", "No fan res")]
        }
    }

    private func cycleName(_ cycle: Headphones.Cycle) -> String {
        switch cycle {
        case .cancellingAmbientOff: return "Els tres modes"
        case .cancellingAmbient: return "Cancel·lació i ambient"
        case .cancellingOff: return "Cancel·lació i apagat"
        case .ambientOff: return "Ambient i apagat"
        }
    }

    private var sensor: some View {
        card(.teal) {
            Text("Sensor i comportament").font(.callout.weight(.semibold))
            if model.hasExtras && model.linked {
                setting("Pausa quan te'ls treus", "I continua quan te'ls tornes a posar.",
                        model.options.pauseWhenRemoved, model.setPauseWhenRemoved)
                setting("Apaga'ls si no els portes", "Estalvia bateria si te'ls deixes fora de l'estoig.",
                        model.options.powerOffWhenRemoved, model.setPowerOffWhenRemoved)
                setting("Deixa passar les veus quan parles", "Pausa la música i activa el so ambient. «Silenci» i «Música» ho desactiven.",
                        model.options.speakToChat, model.setSpeakToChat)
            }
            if sonyLinked, model.options.voiceGuidance != nil {
                setting("Avisos de veu en canviar de mode", "Diuen «Noise canceling», «Ambient sound»… Si l'apagues, canvien de mode sense parlar.",
                        model.options.voiceGuidance, model.setVoiceGuidance)
            }
            setting("Avisa'm si la bateria és baixa", "Una notificació quan un auricular, l'estoig o un altaveu baixa del 20 %.",
                    model.batteryAlerts) { model.batteryAlerts = $0 }
            setting("Silencia el Mac si es desconnecten", "En desar-los a l'estoig, el so no salta als altaveus.",
                    model.muteOnDisconnect) { model.muteOnDisconnect = $0 }
        }
    }

    private func setting(_ title: String, _ detail: String, _ value: Bool?, _ set: @escaping (Bool) -> Void) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout)
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(title, isOn: Binding(get: { value ?? false }, set: set))
                .toggleStyle(.switch).controlSize(.small).labelsHidden().disabled(value == nil)
        }
    }

    // MARK: Ajustos del Sistema

    private func openPrivacy(_ anchor: String) { open("com.apple.preference.security?\(anchor)") }
    private func open(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }
}

/// `@State` és un macro que només ve amb Xcode; això compila també amb les Command Line Tools.
private final class Hover: ObservableObject { @Published var active = false }
private final class Measure: ObservableObject { @Published var height = 0.0 }

private struct ContentHeight: PreferenceKey {
    static var defaultValue = 0.0
    static func reduce(value: inout Double, nextValue: () -> Double) { value = max(value, nextValue()) }
}

/// Un estil de l'equalitzador: icona i nom, com els botons de mode.
private struct PresetButton: View {
    let preset: Preset
    let selected: Bool
    let action: () -> Void
    @StateObject private var hover = Hover()

    private var icon: String {
        switch preset.name {
        case "Equilibrat": return "dial.medium"
        case "Corregit": return "checkmark.seal"
        case "Brillant": return "sparkles"
        case "Detallat": return "waveform"
        case "Més greus": return "speaker.wave.3"
        case "Veu clara": return "person.wave.2"
        case "Original": return "circle.dashed"
        case "Importat": return "square.and.arrow.down"
        case "Més plens": return "circle.circle"
        case "Música": return "music.note"
        case "Exterior": return "sun.max"
        case "Festa": return "party.popper"
        default: return "slider.horizontal.3"
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? Color.white : .primary)
                    .frame(width: 38, height: 38)
                    .background(selected ? AnyShapeStyle(Theme.equalizer.gradient)
                                         : AnyShapeStyle(Color.primary.opacity(hover.active ? 0.16 : 0.08)),
                                in: Circle())
                Text(preset.name)
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.active = $0 }
        .help(preset.detail)
        .accessibilityLabel(preset.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ModeButton: View {
    let mode: Mode
    let selected: Bool
    let action: (Mode) -> Void
    @StateObject private var hover = Hover()

    var body: some View {
        Button { action(mode) } label: {
            VStack(spacing: 6) {
                Image(systemName: mode.icon)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(selected ? Color.white : .primary)
                    .frame(width: 44, height: 44)
                    .background(selected ? AnyShapeStyle(mode.color.gradient)
                                         : AnyShapeStyle(Color.primary.opacity(hover.active ? 0.16 : 0.08)),
                                in: Circle())
                Text(mode.name)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .fixedSize()
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.active = $0 }
        .help(mode.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Una secció que es plega i es desplega, amb un resum quan és plegada.
private struct Fold<Content: View>: View {
    let title: String
    let icon: String
    let summary: String
    @Binding var expanded: Bool
    var toggle: Binding<Bool>? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { expanded.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: icon).frame(width: 20).foregroundStyle(.secondary)
                        Text(title).font(.headline)
                        Spacer()
                        Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(expanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue(expanded ? "Desplegat, \(summary)" : "Plegat, \(summary)")
                if let toggle {
                    Toggle(title, isOn: toggle).toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
            }
            if expanded { content() }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Capçalera d'una fila desplegable: el que es veu quan és plegada.
private struct RowHeader<Leading: View, Trailing: View>: View {
    @Binding var expanded: Bool
    let name: String
    let caption: String?
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 10) {
                    leading()
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.callout.weight(.medium)).lineLimit(1)
                        if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityHint(expanded ? "Plega" : "Desplega")
            trailing()
        }
    }
}

private struct AppRow: View {
    @ObservedObject var model: Model
    let app: AudioApp
    @Binding var expanded: Bool

    private var sound: Binding<AppSound> {
        Binding(get: { model.sound(of: app) }, set: { model.setSound($0, of: app) })
    }

    private var caption: String {
        let sound = sound.wrappedValue
        let style = appStyles.indices.contains(sound.style) && sound.style != 0
            ? appStyles[sound.style].name + (model.isAutomatic(app) ? " (automàtic)" : "") : nil
        let level = sound.muted ? "Silenciada" : "\(Int((sound.volume * 100).rounded())) %"
        return [level, style, app.playing ? "Sonant" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        let muted = sound.wrappedValue.muted
        VStack(alignment: .leading, spacing: 10) {
            RowHeader(expanded: $expanded, name: app.name, caption: caption) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 28, height: 28)
                    .accessibilityHidden(true)
            } trailing: {
                Button { sound.wrappedValue.muted.toggle() } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundStyle(muted ? Color.red : .secondary).frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(muted ? "Torna a sentir \(app.name)" : "Silencia \(app.name)")
            }
            if expanded {
                HStack(spacing: 8) {
                    Text("Volum").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                    Slider(value: Binding(get: { sound.wrappedValue.volume },
                                          set: { sound.wrappedValue.volume = ($0 * 20).rounded() / 20 }), in: 0...2)
                        .accessibilityLabel("Volum de \(app.name)")
                    Text("\(Int((sound.wrappedValue.volume * 100).rounded())) %")
                        .font(.caption.monospacedDigit()).frame(width: 42, alignment: .trailing)
                }
                .opacity(muted ? 0.5 : 1)
                HStack(spacing: 8) {
                    Text("Estil").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                    Picker("Estil", selection: sound.style) {
                        ForEach(appStyles.indices, id: \.self) { Text(appStyles[$0].name).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                }
                let others = model.outputs.filter(model.isActive)
                if !model.sameEverywhere && others.count > 1 {
                    Text("On sona").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                        ForEach(others, id: \.uid) { output in
                            let route = model.route(output)
                            TrackChip(name: output.name, path: nil, symbol: model.icon(output), on: route.includes(app.id)) {
                                var changed = route
                                changed.set(app.id, included: !route.includes(app.id))
                                model.setRoute(changed, output)
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(expanded ? 0.06 : 0.035), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct OutputRow: View {
    @ObservedObject var model: Model
    let output: OutputDevice
    @Binding var expanded: Bool

    private var route: Binding<Route> {
        Binding(get: { model.route(output) }, set: { model.setRoute($0, output) })
    }

    private var caption: String {
        let headphone = model.assignedHeadphone(output)
        let correction = headphone.map { [HeadphoneModel.other.id, HeadphoneModel.otherSony.id].contains($0.id) ? "Ajustos propis" : $0.name }
        let volume = model.isActive(output) ? output.volume.map { "\(Int(($0 * 100).rounded())) %" } : nil
        let battery = model.battery(output).map { "🔋 \($0)" }
        return [model.isMain(output) ? "Principal" : nil, correction, volume, battery].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        let active = model.isActive(output)
        VStack(alignment: .leading, spacing: 10) {
            RowHeader(expanded: $expanded, name: output.name, caption: caption) {
                Image(systemName: model.icon(output))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(active ? Color.white : .primary)
                    .frame(width: 28, height: 28)
                    .background(active ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                in: Circle())
                    .accessibilityHidden(true)
            } trailing: {
                if !model.isMain(output) {
                    Toggle("Sona també a \(output.name)", isOn: route.active).toggleStyle(.switch)
                        .controlSize(.small).labelsHidden()
                }
            }
            if expanded {
                if active, let volume = output.volume {
                    HStack(spacing: 8) {
                        Text("Volum").font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                        Slider(value: Binding(get: { volume }, set: { model.setVolume($0, output) }), in: 0...1)
                            .accessibilityLabel("Volum de \(output.name)")
                        Text("\(Int((volume * 100).rounded())) %").font(.caption.monospacedDigit())
                            .frame(width: 42, alignment: .trailing)
                    }
                }
                if !active {
                    Text("Activa-la per sentir-hi el so.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if active && !model.sameEverywhere {
                HStack {
                    Text("Què hi sona").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if route.wrappedValue.all && route.wrappedValue.exceptions.isEmpty {
                        Text("Tot").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button("Posa-ho tot") { route.wrappedValue.setRest(true, keeping: []) }
                            .buttonStyle(.link).font(.caption)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                    ForEach(model.apps) { app in
                        TrackChip(name: app.name, path: app.path, on: route.wrappedValue.includes(app.id)) {
                            route.wrappedValue.set(app.id, included: !route.wrappedValue.includes(app.id))
                        }
                    }
                    TrackChip(name: "La resta", path: nil, on: route.wrappedValue.all) {
                        route.wrappedValue.setRest(!route.wrappedValue.all, keeping: model.apps.map(\.id))
                    }
                }
            }
            if expanded {
                HStack(spacing: 8) {
                    if active {
                        Button("Ajusta'n el so") { model.focus(output); model.tab = .sound }
                            .controlSize(.small)
                    }
                    if !model.isMain(output) {
                        Button("Fes-la principal") { output.makeDefault() }.controlSize(.small)
                    }
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(expanded ? 0.06 : 0.035), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color.accentColor.opacity(active && !model.sameEverywhere ? 0.45 : 0), lineWidth: 1))
    }
}

/// Una de les dues maneres de repartir el so entre sortides.
private struct ShareChoice: View {
    let title: String
    let detail: String
    let icon: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 15))
                    .foregroundStyle(on ? Color.white : .secondary)
                    .frame(width: 30, height: 30)
                    .background(on ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)),
                                in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.85)
                    Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(on ? 0.09 : 0.035), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(on ? 0.7 : 0), lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Nansa per fer el panell més alt o més baix arrossegant-la.
private struct ResizeHandle: View {
    @Binding var height: Double
    @StateObject private var drag = DragStart()

    private final class DragStart: ObservableObject { var value: Double? }

    var body: some View {
        Capsule()
            .fill(Color.secondary.opacity(0.45))
            .frame(width: 44, height: 5)
            .frame(maxWidth: .infinity, minHeight: 16)
            .contentShape(Rectangle())
            .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { gesture in
                    let base = drag.value ?? height
                    drag.value = base
                    let limit = Double(NSScreen.main?.visibleFrame.height ?? 900) - 180
                    height = min(max(base + gesture.translation.height, 300), limit)
                }
                .onEnded { _ in drag.value = nil })
            .help("Arrossega per fer el panell més alt o més baix")
            .accessibilityLabel("Alçada del panell")
            .accessibilityAdjustableAction { direction in
                height = direction == .increment ? height + 60 : max(height - 60, 300)
            }
    }
}

/// Una app dins d'una sortida: marcada si hi sona.
private struct TrackChip: View {
    let name: String
    let path: String?
    var symbol = "ellipsis.circle"
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let path {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 16, height: 16)
                } else {
                    Image(systemName: symbol).frame(width: 16, height: 16)
                }
                Text(name).font(.caption).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(on ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 7))
            .opacity(on ? 1 : 0.7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct LabeledSlider: View {
    let low: String, high: String, label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let color: Color

    var body: some View {
        Slider(value: $value, in: range) { Text(label) }
            minimumValueLabel: { Text(low).font(.caption).foregroundColor(.secondary) }
            maximumValueLabel: { Text(high).font(.caption).foregroundColor(.secondary) }
            .labelsHidden()
            .tint(color)
    }
}

/// Control vertical d'una banda: el centre és "sense canvis".
private struct ToneSlider: View {
    let name: String
    @Binding var value: Double
    /// Més estreta, per a les deu bandes.
    var compact = false
    var unit = ""
    private var limit: Double { compact ? 12 : 8 }
    private let height = 96.0, knob = 16.0

    private var travel: Double { (height - knob) / 2 }
    private var offset: Double { -value / limit * travel }

    private func set(_ new: Double) {
        let rounded = (min(max(new, -limit), limit) * 2).rounded() / 2
        if rounded != value { value = rounded }
    }

    var body: some View {
        VStack(spacing: 6) {
            Text(value == 0 ? "0" : String(format: compact ? "%+.0f" : "%+.1f", value))
                .font((compact ? Font.caption2 : .caption).monospacedDigit())
                .foregroundStyle(value == 0 ? .secondary : .primary)
            ZStack {
                Capsule().fill(Color.primary.opacity(0.14)).frame(width: 4)
                Capsule().fill(Theme.equalizer).frame(width: 4, height: abs(offset)).offset(y: offset / 2)
                Rectangle().fill(Color.primary.opacity(0.3)).frame(width: 14, height: 1)
                Circle().fill(.white).shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .frame(width: knob, height: knob).offset(y: offset)
            }
            .frame(width: compact ? 26 : 44, height: height)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { value = 0 }
            .gesture(DragGesture(minimumDistance: 2).onChanged {
                set((height / 2 - $0.location.y) / travel * limit)
            })
            Text(name).font(.system(size: compact ? 9.5 : 11)).lineLimit(1).fixedSize()
        }
        .help("Doble clic per tornar a 0")
        .accessibilityElement()
        .accessibilityLabel(unit.isEmpty ? name : "\(name) \(unit)")
        .accessibilityValue(String(format: "%+.1f decibels", value))
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 0.5 : -0.5)) }
    }
}


/// Mostra una drecera; en clicar-la, grava la combinació següent que premis.
private struct ShortcutButton: View {
    @ObservedObject var model: Model
    let command: HotKeys.Command
    @StateObject private var monitor = KeyMonitor()

    var body: some View {
        let recording = model.recording == command
        Button {
            if recording { stop() } else { start() }
        } label: {
            Text(recording ? "Prem-la…" : model.shortcut(command).text)
                .font(.callout.monospaced().weight(.medium))
                .frame(minWidth: 70)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(recording ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Drecera per a \(command.name): \(model.shortcut(command).text). Clica per canviar-la.")
        .onDisappear { if recording { stop() } }
    }

    private func start() {
        model.recording = command
        monitor.start { event in
            if event.keyCode == 53 { stop(); return }   // Esc
            guard let shortcut = Shortcut(event: event) else { return }
            model.setShortcut(shortcut, command)
            stop()
        }
    }

    private func stop() {
        monitor.stop()
        if model.recording == command { model.recording = nil }
    }
}

private final class KeyMonitor: ObservableObject {
    private var token: Any?

    func start(_ handle: @escaping (NSEvent) -> Void) {
        stop()
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil   // que la tecla no faci res més mentre gravem
        }
    }

    func stop() {
        if let token { NSEvent.removeMonitor(token) }
        token = nil
    }

    deinit { stop() }
}

/// L'equalitzador avançat com una corba: arrossega amunt o avall a prop de cada banda.
private struct LineEQ: View {
    @Binding var values: [Double]
    let names: [String]
    let color: Color
    @StateObject private var drag = DragIndex()
    private let limit = 12.0, height = 110.0

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width, step = w / Double(max(values.count - 1, 1))
                let point = { (i: Int) in CGPoint(x: Double(i) * step, y: height / 2 - values[i] / limit * (height / 2 - 8)) }
                ZStack(alignment: .topLeading) {
                    Path { p in p.move(to: CGPoint(x: 0, y: height / 2)); p.addLine(to: CGPoint(x: w, y: height / 2)) }
                        .stroke(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3]))
                    curve(point).stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    ForEach(values.indices, id: \.self) { i in
                        Circle().fill(.white).frame(width: 11, height: 11)
                            .overlay(Circle().strokeBorder(color, lineWidth: drag.index == i ? 3 : 2))
                            .position(point(i))
                    }
                    if let i = drag.index {
                        Text(String(format: "%+.1f dB", values[i])).font(.caption2.monospacedDigit())
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(.regularMaterial, in: Capsule())
                            .position(x: min(max(point(i).x, 28), w - 28), y: max(point(i).y - 16, 8))
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let i = drag.index ?? min(max(Int((g.startLocation.x / step).rounded()), 0), values.count - 1)
                        drag.index = i
                        let gain = (height / 2 - g.location.y) / (height / 2 - 8) * limit
                        let rounded = (min(max(gain, -limit), limit) * 2).rounded() / 2
                        if values[i] != rounded { values[i] = rounded }
                    }
                    .onEnded { _ in drag.index = nil })
                .onTapGesture(count: 2) { values = values.map { _ in 0 } }
            }
            .frame(height: height)
            HStack(spacing: 0) {
                ForEach(names.indices, id: \.self) { i in
                    Text(names[i]).font(.system(size: 9.5)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, -12)
        }
        .help("Arrossega cada punt amunt o avall. Doble clic: tot a 0.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Corba de l'equalitzador")
        .accessibilityValue(zip(names, values).map { "\($0) \(Int($1)) dB" }.joined(separator: ", "))
    }

    /// Una corba suau que passa per tots els punts.
    private func curve(_ point: (Int) -> CGPoint) -> Path {
        Path { p in
            guard !values.isEmpty else { return }
            p.move(to: point(0))
            for i in 1..<values.count {
                let a = point(i - 1), b = point(i), mid = (a.x + b.x) / 2
                p.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
            }
        }
    }
}

private final class DragIndex: ObservableObject {
    @Published var index: Int?
}
