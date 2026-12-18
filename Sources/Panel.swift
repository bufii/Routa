import SwiftUI
import UniformTypeIdentifiers

struct Panel: View {
    @ObservedObject var model: Model
    @StateObject private var measure = Measure()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.tab == .advanced {
                Button { model.tab = .sound } label: { Label(tr("Torna"), systemImage: "chevron.left") }
                    .buttonStyle(.link)
            } else {
                Picker(tr("Secció"), selection: $model.tab) {
                    ForEach(Tab.main) { Text(loc($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if model.soundSourceOpen {
                card(.orange) {
                    Text(tr("SoundSource està obert i reprodueix una còpia del so: ho sentiràs tot doblat. Fes servir només una de les dues apps."))
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                    Button(tr("Tanca SoundSource")) { model.quitSoundSource() }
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
        .id(model.language)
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
                Text(tr("El Bluetooth està apagat"))
                Button(tr("Obre els ajustos de Bluetooth")) { open("com.apple.BluetoothSettings") }
            } else if model.paired.isEmpty {
                Text(tr("Tots els dispositius enllaçats ja estan connectats"))
                Button(tr("Enllaça'n de nous…")) { open("com.apple.BluetoothSettings") }
            } else {
                Section(tr("Connecta i fes servir")) {
                    ForEach(model.paired) { device in
                        Button(model.isConnecting(device) ? tr("\(device.name) (connectant…)") : device.name) { model.use(device) }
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
        .help(tr("Connecta uns auriculars"))
        .accessibilityLabel(tr("Connecta uns auriculars"))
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
                Fold(title: tr("Soroll"), icon: model.mode.icon, summary: title, expanded: fold("noise")) { noise }
            }
            Fold(title: tr("Equalitzador"), icon: "slider.vertical.3", summary: model.enabled ? loc(model.presets[model.preset].name) : tr("Apagat"),
                 expanded: fold("eq"), toggle: $model.enabled) { sound }
            Fold(title: tr("Volum extra"), icon: "speaker.wave.3.fill",
                 summary: model.boosting ? String(format: "+%.0f dB", model.boost) : tr("Apagat"),
                 expanded: fold("volume"), toggle: $model.boosting) { volume }
            Fold(title: tr("Millores"), icon: "sparkles", summary: improvementsSummary, expanded: fold("better")) { improvements }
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
                Text(model.focused?.name ?? tr("Sense sortida de so")).font(.title3.weight(.semibold)).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(statusText).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    if let battery = model.battery(model.focused) {
                        Label(battery, systemImage: "battery.75percent")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            .accessibilityLabel(tr("Bateria: \(battery)"))
                    }
                }
            }
            Spacer()
            connectMenu
            Menu {
                Button(tr("Configuració avançada i tocs")) { model.tab = .advanced }
                Divider()
                Picker(tr("Idioma"), selection: $model.language) {
                    ForEach(Language.allCases) { Text($0.name).tag($0) }
                }
                Toggle(tr("Obre en iniciar sessió"), isOn: Binding(get: { model.opensAtLogin },
                                                               set: { model.opensAtLogin = $0 }))
                Divider()
                Button(tr("Importa una correcció AutoEq…"), action: importFile).disabled(model.headphone == nil)
                if !model.imported.isEmpty { Button(tr("Treu la correcció importada")) { model.removeImported() } }
                Divider()
                Button(tr("Permís de Bluetooth…")) { openPrivacy("Privacy_Bluetooth") }
                Button(tr("Permís de captura d'àudio…")) { openPrivacy("Privacy_ScreenCapture") }
                Divider()
                Button(tr("Surt")) { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").font(.system(size: 15))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(tr("Opcions"))
        }
    }

    private var chooser: some View {
        Picker(tr("Quin model és?"), selection: Binding(get: { model.headphone?.id },
                                                              set: { model.assign($0) })) {
            Text(tr("Cap: no toquis el so")).tag(String?.none)
            Section(tr("Auriculars")) {
                ForEach(HeadphoneModel.all.filter { !$0.isSpeaker }) { Text(loc($0.name)).tag(Optional($0.id)) }
                Text(loc(HeadphoneModel.otherSony.name)).tag(Optional(HeadphoneModel.otherSony.id))
                Text(loc(HeadphoneModel.other.name)).tag(Optional(HeadphoneModel.other.id))
            }
            Section(tr("Altaveus")) {
                ForEach(HeadphoneModel.all.filter(\.isSpeaker)) { Text(loc($0.name)).tag(Optional($0.id)) }
            }
        }
        .disabled(model.focused == nil)
    }

    /// Quan sonen diverses sortides, tria quina ajustes.
    private var deviceSwitcher: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Quin dispositiu vols ajustar?")).font(.callout.weight(.semibold))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                ForEach(model.adjustable, id: \.uid) { output in
                    let on = output.uid == model.focused?.uid
                    Button { model.focus(output) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: model.icon(output)).frame(width: 18)
                                .foregroundStyle(on ? Color.white : .secondary)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(output.name).font(.callout.weight(on ? .semibold : .regular)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                if model.isMain(output) {
                                    Text(tr("Principal")).font(.caption2).foregroundStyle(on ? Color.white.opacity(0.8) : .secondary)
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
                    .accessibilityLabel(tr("Ajusta \(output.name)"))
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
        case .ready: return tr("A punt")
        case .connecting: return tr("Connectant…")
        case .noResponse: return tr("No responen")
        case .bluetoothOff: return tr("Bluetooth apagat")
        case .unassigned: return tr("Sense model triat")
        case .noBluetooth: return tr("Falta un permís")
        case .failed: return tr("Hi ha un problema amb el so")
        }
    }

    private var notice: some View {
        card(statusColor) {
            Text(noticeText).font(.callout).fixedSize(horizontal: false, vertical: true)
            switch model.connection {
            case .noBluetooth: Button(tr("Obre els permisos")) { openPrivacy("Privacy_Bluetooth") }
            case .bluetoothOff: Button(tr("Obre els ajustos de Bluetooth")) { open("com.apple.BluetoothSettings") }
            case .noResponse: Button(tr("Torna-ho a provar")) { model.retryLink() }
            case .failed: Button(tr("Torna-ho a provar")) { model.refresh() }
            case .unassigned: Button(tr("Obre els ajustos de so")) { open("com.apple.Sound-Settings.extension") }
            default: EmptyView()
            }
        }
    }

    private func connectError(_ name: String) -> some View {
        card(.red) {
            Text(model.bluetoothOff ? tr("El Bluetooth del Mac està apagat: activa'l per connectar \(name).")
                 : tr("No s'han pogut connectar «\(name)». Comprova que estiguin encesos, fora de l'estoig, a prop i que no els faci servir un altre aparell (el mòbil, per exemple)."))
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                if model.bluetoothOff { Button(tr("Obre els ajustos de Bluetooth")) { open("com.apple.BluetoothSettings") } }
                else if let device = model.paired.first(where: { $0.name == name }) { Button(tr("Torna-ho a provar")) { model.use(device) } }
                Button(tr("Tanca")) { model.dismissConnectError() }
            }
            .controlSize(.small)
        }
    }

    private var noticeText: String {
        switch model.connection {
        case .ready: return ""
        case .connecting: return tr("Connectant amb els auriculars per poder canviar el mode de soroll.")
        case .noResponse: return tr("Els auriculars sonen però no responen al canal de control. Prova de desar-los a l'estoig uns segons i tornar-te'ls a posar, o desconnecta'ls del mòbil si hi estan connectats.")
        case .bluetoothOff: return tr("El Bluetooth del Mac està apagat: sense Bluetooth no es pot canviar el mode de soroll ni connectar auriculars.")
        case .unassigned: return tr("Si això són uns auriculars, tria'n el model aquí dalt. Si no, posa'ls com a sortida de so.")
        case .noBluetooth: return tr("Activa «Routa» a Bluetooth per poder canviar el mode de soroll.")
        case .failed: return model.failure ?? ""
        }
    }

    /// Mini guia per a models que no són a la llista.
    private var guide: some View {
        card(.accentColor) {
            Text(tr("Adapta'l als teus auriculars")).font(.callout.weight(.semibold))
            Text(tr("1. Busca el teu model a AutoEq.\n2. Baixa'n el fitxer «ParametricEQ.txt».\n3. Importa'l aquí i retoca les barres al teu gust."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(tr("Obre AutoEq")) {
                    NSWorkspace.shared.open(URL(string: "https://github.com/jaakkopasanen/AutoEq/tree/master/results")!)
                }
                Button(tr("Importa el fitxer…"), action: importFile)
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
        panel.message = tr("Tria un fitxer ParametricEQ.txt d'AutoEq")
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if !model.importCorrection(text) {
            let alert = NSAlert()
            alert.messageText = tr("Aquest fitxer no s'ha pogut importar")
            alert.informativeText = tr("Ha de ser el «ParametricEQ.txt» d'AutoEq, amb 19 filtres com a màxim.")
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
                        Text(tr("Si els teus auriculars tenen cancel·lació, activa-la des dels auriculars."))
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
        controlsNoise || model.mode != .off ? model.mode.title : tr("So normal")
    }

    private var detail: String {
        if controlsNoise { return model.mode.detail }
        switch model.mode {
        case .silence: return tr("Un so suau que tapa el soroll de fora. Si poses música, desapareix.")
        case .music: return tr("Apuja les parts fluixes de la música perquè no se't coli el soroll.")
        default: return tr("Sense so suau ni reforç.")
        }
    }

    private var maskControls: some View {
        Group {
            Text(tr("Què vols tapar?")).font(.callout)
            Picker(tr("Què vols tapar?"), selection: $model.deepMask) {
                Text(tr("Veus")).tag(false)
                Text(tr("Motors i ventilació")).tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            LabeledSlider(low: tr("Fluix"), high: tr("Fort"), label: tr("Intensitat del so suau"),
                          value: $model.maskLevel, range: 0...1, color: model.mode.color)
        }
    }

    private var ambientControls: some View {
        LabeledSlider(low: tr("Poc"), high: tr("Molt"), label: tr("Quantitat de so ambient"),
                      value: Binding(get: { Double(model.ambientLevel) },
                                     set: { model.setAmbientLevel(Int($0.rounded())) }),
                      range: 1...20, color: model.mode.color)
    }

    // MARK: Volum

    private var volume: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledSlider(low: tr("Normal"), high: tr("Màxim"), label: tr("Volum extra"),
                          value: Binding(get: { model.boost }, set: { model.boost = $0.rounded() }),
                          range: 0...12, color: .orange)
            Text(volumeDetail).font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(!model.boosting)
        .opacity(model.boosting ? 1 : 0.5)
    }

    private var volumeDetail: String {
        if model.boost >= 8 { return tr("Molt fort: fes-lo servir poca estona per protegir l'oïda.") }
        if model.preamp < -0.05 {
            return String(format: tr("També recupera els %.1f dB que abaixa l'equalitzador."), -model.preamp)
        }
        return tr("Més fort que el volum màxim del Mac.")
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
            Text(loc(presets[model.preset].detail)).font(.callout).foregroundStyle(.secondary)

            if model.advancedEQ && model.eqLine {
                LineEQ(values: $model.fine, names: fineControls.map { loc($0.name) }, color: Theme.equalizer)
                    .padding(.vertical, 12).padding(.horizontal, 8)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            } else {
            HStack(spacing: 0) {
                if model.advancedEQ {
                    ForEach(fineControls.indices, id: \.self) { i in
                        ToneSlider(name: loc(fineControls[i].name), value: $model.fine[i], compact: true, unit: "Hz")
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    ForEach(toneControls.indices, id: \.self) { i in
                        ToneSlider(name: loc(toneControls[i].name), value: $model.tones[i])
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, model.advancedEQ ? 4 : 0)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack {
                Toggle(tr("Avançat: 10 bandes"), isOn: $model.advancedEQ)
                    .toggleStyle(.checkbox).font(.caption)
                    .help(tr("Deu bandes, de 31 Hz a 16 kHz, en lloc de les cinc barres"))
                if model.advancedEQ {
                    Picker(tr("Vista"), selection: $model.eqLine) {
                        Image(systemName: "slider.vertical.3").help(tr("Barres")).tag(false)
                        Image(systemName: "point.topleft.down.to.point.bottomright.curvepath").help(tr("Línia")).tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize().controlSize(.small)
                    .accessibilityLabel(tr("Vista de l'equalitzador: barres o línia"))
                }
                Spacer()
                Button(tr("Restableix")) { if model.advancedEQ { model.fine = Model.flatFine } else { model.tones = Model.flat } }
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
        return on == 0 ? tr("Cap") : on == 1 ? tr("1 activa") : tr("\(on) actives")
    }

    private var improvements: some View {
        VStack(alignment: .leading, spacing: 10) {
            profilesRow
            Divider()
            setting(tr("Volum igualat"), tr("Que cap vídeo, anunci ni cançó soni molt més fort que la resta."),
                    model.leveling) { model.leveling = $0 }
            setting(tr("Mode nit"), tr("Menys greus i explosions, i diàlegs més clars. Iguala el volum."),
                    model.nightMode) { model.nightMode = $0 }
            if model.headphone?.isSpeaker != true { setting(tr("So més natural"), tr("Barreja una mica els dos canals, com si escoltessis uns altaveus. Cansa menys."),
                    model.crossfeed) { model.crossfeed = $0 } }
            Divider()
            if let step = model.testStep {
                hearingTest(step)
            } else {
                setting(tr("Ajust a la teva oïda"), model.hearing == nil ? tr("Fes la prova per crear-lo: dura uns dos minuts.")
                        : tr("Apuja el que et costa més de sentir."), model.hearing == nil ? nil : model.hearingOn) {
                    model.hearingOn = $0
                }
                Button(model.hearing == nil ? tr("Fes la prova d'oïda") : tr("Torna a fer la prova")) { model.startHearingTest() }
                    .controlSize(.small)
            }
            Divider()
            setting(tr("Estil segons l'app"), tr("Les trucades i els pòdcasts amb veu clara, i la música i el vídeo com vulguis."),
                    model.autoStyles) { model.autoStyles = $0 }
            setting(tr("Mode de soroll segons on siguis"), tr("Cada xarxa Wi-Fi que afegeixis, amb el seu mode."),
                    model.networkModes) { model.networkModes = $0 }
            Divider()
            // Un botó normal (text blanc o negre), que es llegeix millor que un enllaç blau sobre fons fosc.
            Button { model.tab = .advanced } label: {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape").foregroundStyle(.secondary)
                    Text(tr("Més opcions")).font(.callout.weight(.medium))
                    Spacer()
                    Text(tr("Configuració avançada")).font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(tr("Més opcions a Configuració avançada"))
        }
    }

    /// Perfils: tots els ajustos d'un clic. Una fila que es desplaça si n'hi ha molts.
    private var profilesRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tr("Perfils")).font(.callout)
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
                        .help(tr("Mode, estil, volum extra i millores d'un clic"))
                        .contextMenu {
                            Button(tr("Desa-hi el que tens ara")) { model.saveProfile(profile.name) }
                            Button(tr("Esborra «\(profile.name)»"), role: .destructive) { model.deleteProfile(profile) }
                        }
                    }
                    Button { askProfileName() } label: {
                        Label(model.profiles.isEmpty ? tr("Desa el que tens ara") : tr("Desa"), systemImage: "plus")
                            .font(.callout).padding(.horizontal, 10).padding(.vertical, 5)
                            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3])))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if model.profiles.isEmpty {
                Text(tr("Desa el mode, l'estil i les millores amb un nom (per exemple «Estudiar») per tornar-hi d'un clic."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func askProfileName() {
        NSApplication.shared.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = tr("Nom del perfil")
        alert.informativeText = tr("Es desaran el mode de soroll, l'estil, el volum extra i les millores que tens ara.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = tr("Estudiar")
        alert.accessoryView = field
        alert.addButton(withTitle: tr("Desa"))
        alert.addButton(withTitle: tr("Cancel·la"))
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { model.saveProfile(field.stringValue) }
    }

    private func hearingTest(_ step: Int) -> some View {
        card(.indigo) {
            Text(tr("Prova d'oïda · \(step + 1) de \(hearingFrequencies.count)")).font(.callout.weight(.semibold))
            Text(tr("Posa't en un lloc tranquil. Sentiràs un to intermitent de \(frequencyName(hearingFrequencies[step])): mou la barra fins que gairebé no el sentis."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            LabeledSlider(low: tr("No el sento"), high: tr("Fort"), label: tr("Volum del to"),
                          value: $model.testLevel, range: -90...(-20), color: .indigo)
            HStack {
                Button(tr("Cancel·la")) { model.cancelHearingTest() }
                Spacer()
                Button(step + 1 == hearingFrequencies.count ? tr("Acaba") : tr("Següent")) { model.nextHearingStep() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func frequencyName(_ frequency: Double) -> String {
        frequency < 1000 ? tr("\(Int(frequency)) Hz") : tr("\(Int(frequency / 1000)) kHz")
    }

    // MARK: Pestanya Apps i sortides

    @ViewBuilder private var mixTab: some View {
        if model.connection == .failed { notice }
        Fold(title: tr("Apps"), icon: "app.badge", summary: model.apps.isEmpty ? tr("Cap") : tr("\(model.apps.count)"),
             expanded: fold("apps")) { apps }
        Fold(title: tr("Sortides"), icon: "hifispeaker.2", summary: activeOutputs, expanded: fold("outputs")) { outputs }
            .onAppear { model.updateApps(); model.updatePaired() }
            .onReceive(Timer.publish(every: 3, on: .main, in: .common).autoconnect()) { _ in
                model.updateApps(); model.updatePaired()
            }
    }

    private var activeOutputs: String {
        let count = model.outputs.filter(model.isActive).count
        return count == 1 ? tr("1 activa") : tr("\(count) actives")
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.apps.isEmpty {
                Text(tr("Cap aplicació no està fent servir el so. Reprodueix alguna cosa i apareixerà aquí."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.apps) { AppRow(model: model, app: $0, expanded: fold("app." + $0.id)) }
            Text(tr("Toca una app per canviar-ne l'estil i on sona. Un navegador compta com una sola app: per separar pestanyes hi ha l'extensió de Chrome."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var outputs: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ShareChoice(title: tr("El mateix a totes"), detail: tr("Totes sonen igual"), icon: "square.stack.3d.up.fill",
                            on: model.sameEverywhere) { model.sameEverywhere = true }
                ShareChoice(title: tr("Tria per a cadascuna"), detail: tr("Apps separades"), icon: "square.split.2x1.fill",
                            on: !model.sameEverywhere) { model.sameEverywhere = false }
            }
            ForEach(model.outputs.sorted { model.isMain($0) && !model.isMain($1) }, id: \.uid) {
                OutputRow(model: model, output: $0, expanded: fold("out." + $0.uid))
            }
            Text(model.sameEverywhere ? tr("Activa l'interruptor de cada sortida on vulguis sentir el so.")
                 : tr("Marca, a cada sortida activa, quines apps hi sonen."))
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
                Label(tr("Que sonin alhora"), systemImage: "metronome").font(.callout.weight(.semibold))
                Spacer()
                Toggle(tr("Prova amb tics"), isOn: $model.syncTest).toggleStyle(.button).controlSize(.small)
            }
            Text(model.syncTest
                 ? tr("Sona un tic cada segon a tots. Si en un dispositiu arriba abans, mou-lo cap a «Més tard» fins que se sentin com un de sol.")
                 : tr("Ja es compensa sol el retard que declara cada dispositiu. Si encara se senten desfasats, fes la prova amb tics."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(model.adjustable, id: \.uid) { output in
                let offset = model.syncOffset(output)
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(output.name).font(.caption.weight(.medium)).lineLimit(1)
                        Spacer()
                        Text(offset == 0 ? tr("Automàtic") : String(format: "%+.0f ms", offset * 1000))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Text(tr("Abans")).font(.caption2).foregroundStyle(.secondary)
                        Slider(value: Binding(get: { offset * 1000 },
                                              set: { model.setSyncOffset(($0 / 5).rounded() * 5 / 1000, output) }),
                               in: -300...300)
                            .accessibilityLabel(tr("Retard de \(output.name)"))
                            .accessibilityValue(String(format: tr("%.0f mil·lisegons"), offset * 1000))
                        Text(tr("Més tard")).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if model.adjustable.contains(where: { model.syncOffset($0) != 0 }) {
                Button(tr("Torna a l'automàtic")) { model.adjustable.forEach { model.setSyncOffset(0, $0) } }
                    .buttonStyle(.link).font(.caption)
            }
        }
    }

    private var bluetooth: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(tr("Connecta més auriculars Bluetooth"), systemImage: "dot.radiowaves.left.and.right")
                    .font(.callout.weight(.semibold))
                Spacer()
                if model.paired.count > 1 {
                    Button(tr("Connecta'ls tots")) { model.paired.forEach(model.share) }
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
                        Text(tr("Connectant…")).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button(tr("Connecta")) { model.share(with: device) }.controlSize(.small)
                    }
                }
                .padding(8)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            }
            if model.paired.isEmpty {
                Text(tr("Ara no hi ha cap altre auricular enllaçat i desconnectat. Per afegir-ne de nous, enllaça'ls primer a Ajustos del Sistema › Bluetooth."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button(tr("Obre els ajustos de Bluetooth")) { open("com.apple.BluetoothSettings") }.controlSize(.small)
            }
            if let name = model.connectFailed {
                Text(model.bluetoothOff ? tr("El Bluetooth del Mac està apagat: activa'l per connectar \(name).")
                     : tr("No s'ha pogut connectar \(name). Comprova que estigui encès, fora de l'estoig, a prop i que no l'estigui fent servir un altre aparell (el mòbil, per exemple)."))
                    .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("Sí, en pots connectar diversos alhora: cadascun apareix a dalt com una sortida, ja activada i amb la seva correcció. Amb tres o més, el Bluetooth del Mac pot fer petits talls."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Avançat

    private var advanced: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Configuració avançada")).font(.headline)
            if sonyLinked { batteryRow }
            if model.hasExtras && model.linked {
                if !model.tapsOn { touches }
            } else if !model.hasExtras {
                Text(tr("Amb aquests auriculars no es pot canviar el sensor ni distingir l'esquerre del dret. Sí que pots triar què fan 1, 2 i 3 tocs (o pressions)."))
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
                battery(tr("Bateria"), single)
            } else {
                battery(tr("Esquerre"), model.options.battery?.left)
                battery(tr("Dret"), model.options.battery?.right)
                battery(tr("Estoig"), model.options.caseBattery)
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
            Text(tr("Què fa cada costat")).font(.callout.weight(.semibold))
            if let left = options.left, let right = options.right {
                touchPicker(tr("Auricular esquerre"), left, volume: tr("Abaixa el volum")) { model.setTouch(left: $0, right: right) }
                Divider()
                touchPicker(tr("Auricular dret"), right, volume: tr("Apuja el volum")) { model.setTouch(left: left, right: $0) }
                if left == .noise || right == .noise, let cycle = options.cycle {
                    Divider()
                    Picker(tr("Un toc alterna"), selection: Binding(get: { cycle }, set: { model.setCycle($0) })) {
                        ForEach(Headphones.Cycle.allCases) { Text(cycleName($0)).tag($0) }
                    }
                }
            } else {
                Text(tr("Llegint els ajustos…")).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    /// Què fa cada toc, de cada costat. Amb els Sony, un costat és de música (ordres de reproducció)
    /// i l'altre de soroll (l'app compta els canvis de mode); amb la resta, no se sap quin costat ha estat.
    private var tapChoices: some View {
        card(.purple) {
            setting(tr("Tria què fan els tocs"), tr("Mentre és actiu, el Centre de control mostra Routa i les tecles de música controlen Spotify o Música."),
                    model.tapsOn) { model.tapsOn = $0 }
            if model.tapsOn {
                if let music = model.musicSide, let noise = model.noiseSide {
                    ForEach(TapControl.Side.allCases, id: \.self) { side in
                        Divider()
                        tapSide(side, music: side == music)
                        if side == noise {
                            Text(tr("Cada toc fa sonar l'avís de mode dels auriculars; l'app hi torna a posar el mode que tenies i fa l'acció que has triat."))
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button { model.swapSides() } label: { Label(tr("Posa la música a l'altre costat"), systemImage: "arrow.left.arrow.right") }
                        .controlSize(.small)
                } else if model.hasExtras {
                    // Encara no estan connectats: els costats de sempre (esquerre soroll, dret música).
                    ForEach(TapControl.Side.allCases, id: \.self) { side in
                        Divider()
                        tapSide(side, music: side == .right)
                    }
                    Text(model.linked ? tr("Preparant els costats…") : tr("Quan es connectin, l'app hi posarà aquests costats."))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(TapControl.Side.allCases, id: \.self) { side in
                        Divider()
                        tapSide(side, music: true, shared: true)
                    }
                    Text(tr("Aquests auriculars envien el mateix des dels dos costats: el que triïs per a un s'aplica també a l'altre."))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if model.tapAction(.init(side: model.musicSide ?? .right, count: 1)) != .playPause,
                   model.options.pauseWhenRemoved == true {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("1 toc arriba igual que la pausa del sensor: si no la desactives, treure't els auriculars també farà aquesta acció."))
                            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Button(tr("Desactiva la pausa en treure-te'ls")) { model.setPauseWhenRemoved(false) }.controlSize(.small)
                    }
                }
                Divider()
                Text(tr("Les accions de cançó funcionen amb Spotify i Música; la primera vegada macOS et demanarà permís. Amb 4 tocs o més, els auriculars canvien el volum pel seu compte."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let tap = model.lastTap {
                    Label(tr("Darrer toc: \(tap.gesture.name) → \(tap.action.name) (\(tap.at.formatted(date: .omitted, time: .standard)))"),
                          systemImage: "hand.tap")
                        .font(.caption)
                } else {
                    Label(tr("Fes un toc per comprovar que arriba."), systemImage: "hand.tap").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Estil segons el tipus d'app i mode de soroll segons la xarxa.
    private var automatic: some View {
        card(.green) {
            Text(tr("Automàtic")).font(.callout.weight(.semibold))
            Text(tr("S'activen a So › Millores.")).font(.caption).foregroundStyle(.secondary)
            Divider()
            Text(model.autoStyles ? tr("Estil segons l'app") : tr("Estil segons l'app (apagat)")).font(.callout)
            Text(tr("Cada tipus d'app sona amb el seu estil. Si a «Apps» li tries un altre estil, mana el teu."))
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
                                ForEach(appStyles.indices, id: \.self) { Text(loc(appStyles[$0].name)).tag($0) }
                            }
                            .labelsHidden().fixedSize()
                        }
                    }
                }
                .font(.callout)
            }
            Divider()
            Text(model.networkModes ? tr("Mode de soroll segons on siguis") : tr("Mode de soroll segons on siguis (apagat)")).font(.callout)
            Text(tr("En arribar a una xarxa Wi-Fi que hagis afegit, posa el mode que hi has triat. Després el pots canviar igualment."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            do {
                ForEach(model.networkRules) { rule in
                    HStack(spacing: 8) {
                        TextField(tr("Nom"), text: Binding(get: { rule.name }, set: { name in
                            if let i = model.networkRules.firstIndex(where: { $0.id == rule.id }) { model.networkRules[i].name = name }
                        }))
                        .textFieldStyle(.roundedBorder).frame(maxWidth: 130)
                        if rule.id == model.network {
                            Text(tr("ara")).font(.caption2.weight(.medium)).padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill(Color.green.opacity(0.25)))
                        }
                        Spacer(minLength: 0)
                        Picker(tr("Mode a \(rule.name)"), selection: Binding(get: { Mode(rawValue: rule.mode) ?? .off }, set: { mode in
                            if let i = model.networkRules.firstIndex(where: { $0.id == rule.id }) { model.networkRules[i].mode = mode.rawValue }
                        })) {
                            ForEach(Mode.allCases) { Text($0.name).tag($0) }
                        }
                        .labelsHidden().fixedSize()
                        Button { model.networkRules.removeAll { $0.id == rule.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).accessibilityLabel(tr("Treu \(rule.name)"))
                    }
                    .font(.callout)
                }
                if model.network == nil {
                    Text(tr("Ara no estàs connectat a cap xarxa.")).font(.caption).foregroundStyle(.secondary)
                } else if model.currentRule == nil {
                    Button { model.addCurrentNetwork() } label: { Label(tr("Afegeix la xarxa on ets ara"), systemImage: "plus") }
                        .controlSize(.small)
                }
            }
        }
    }

    /// Colors de cada mode i de l'equalitzador.
    private var customization: some View {
        card(.pink) {
            Text(tr("Personalització")).font(.callout.weight(.semibold))
            HStack {
                Text(tr("Idioma")).font(.callout).frame(width: 96, alignment: .leading)
                Picker(tr("Idioma"), selection: $model.language) {
                    ForEach(Language.allCases) { Text($0.name).tag($0) }
                }
                .labelsHidden().fixedSize()
                Spacer()
            }
            ForEach(Theme.Item.allCases) { item in
                // El nom a sobre i els 12 colors a sota, repartits per tota l'amplada de la targeta.
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.callout)
                    HStack(spacing: 0) {
                        ForEach(Theme.palette, id: \.name) { swatch in
                            let selected = Theme.name(item) == swatch.name
                            Button { model.setColor(swatch.name, for: item) } label: {
                                Circle().fill(swatch.color.gradient)
                                    .frame(width: 15, height: 15)
                                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: selected ? 2 : 0).padding(-3))
                                    .padding(3)
                                    .frame(maxWidth: .infinity)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(loc(swatch.name))
                            .accessibilityLabel(tr("\(item.name): \(loc(swatch.name))"))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
            }
            if Theme.changed {
                Button(tr("Torna als colors de sempre")) { model.resetColors() }.controlSize(.small)
            }
        }
    }

    private var shortcuts: some View {
        card(.orange) {
            setting(tr("Dreceres de teclat"), tr("Funcionen des de qualsevol app, sense obrir el panell."),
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
                Text(tr("Clica una drecera i prem la combinació nova (amb ⌘, ⌃ o ⌥). Esc ho cancel·la."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if model.shortcutsChanged {
                    Button(tr("Torna a les de sempre")) { model.resetShortcuts() }.controlSize(.small)
                }
            }
        }
    }

    /// `shared`: els auriculars no diuen quin costat has tocat, així que tots dos fan el mateix.
    private func tapSide(_ side: TapControl.Side, music: Bool, shared: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text({ let t = tr("Auricular \(side.name.lowercased())"); return t.prefix(1).uppercased() + t.dropFirst() }()).font(.callout.weight(.semibold))
                if !shared {
                    Text(music ? tr("música") : tr("soroll")).font(.caption2.weight(.medium))
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Capsule().fill((music ? Color.purple : Color.teal).opacity(0.18)))
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(1...3, id: \.self) { count in
                    let gesture = TapControl.Gesture(side: shared ? .right : side, count: count)
                    GridRow {
                        Text(count == 1 ? tr("1 toc") : tr("\(count) tocs")).foregroundStyle(.secondary)
                        Picker(tr("\(side.name), \(count) tocs"), selection: Binding(get: { model.tapAction(gesture) }, set: { action in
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
                Text(tr("Reproducció")).tag(Headphones.Touch.playback)
                Text(tr("Mode de soroll")).tag(Headphones.Touch.noise)
                Text(tr("Res")).tag(Headphones.Touch.nothing)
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
        case .playback: return [(tr("1 toc"), tr("Pausa o reprèn")), (tr("2 tocs"), tr("Cançó següent")), (tr("3 tocs"), tr("Cançó anterior")),
                                (tr("4 tocs o més"), volume), (tr("Mantenir"), tr("Assistent de veu"))]
        case .noise: return [(tr("1 toc"), tr("Canvia el mode de soroll")), (tr("4 tocs o més"), volume),
                             (tr("Mantenir"), tr("Sents l'entorn mentre hi tens el dit"))]
        case .nothing: return [(tr("Tocs"), tr("No fan res"))]
        }
    }

    private func cycleName(_ cycle: Headphones.Cycle) -> String {
        switch cycle {
        case .cancellingAmbientOff: return tr("Els tres modes")
        case .cancellingAmbient: return tr("Cancel·lació i ambient")
        case .cancellingOff: return tr("Cancel·lació i apagat")
        case .ambientOff: return tr("Ambient i apagat")
        }
    }

    private var sensor: some View {
        card(.teal) {
            Text(tr("Sensor i comportament")).font(.callout.weight(.semibold))
            if model.hasExtras && model.linked {
                setting(tr("Pausa quan te'ls treus"), tr("I continua quan te'ls tornes a posar."),
                        model.options.pauseWhenRemoved, model.setPauseWhenRemoved)
                setting(tr("Apaga'ls si no els portes"), tr("Estalvia bateria si te'ls deixes fora de l'estoig."),
                        model.options.powerOffWhenRemoved, model.setPowerOffWhenRemoved)
                setting(tr("Deixa passar les veus quan parles"), tr("Pausa la música i activa el so ambient. «Silenci» i «Música» ho desactiven."),
                        model.options.speakToChat, model.setSpeakToChat)
            }
            if sonyLinked {   // encara que no s'hagi pogut llegir l'estat, perquè es pugui canviar
                setting(tr("Avisos de veu en canviar de mode"), tr("Diuen «Noise canceling», «Ambient sound»… Si l'apagues, canvien de mode sense parlar."),
                        model.options.voiceGuidance, model.setVoiceGuidance)
            }
            setting(tr("Avisa'm si la bateria és baixa"), tr("Una notificació quan un auricular, l'estoig o un altaveu baixa del 20 %."),
                    model.batteryAlerts) { model.batteryAlerts = $0 }
            setting(tr("Silencia el Mac si es desconnecten"), tr("En desar-los a l'estoig, el so no salta als altaveus."),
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
                // Si el nom no hi cap, passa a dues línies en lloc de fer-se petit.
                Text(loc(preset.name))
                    .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.active = $0 }
        .help(loc(preset.detail))
        .accessibilityLabel(loc(preset.name))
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
                .accessibilityValue(expanded ? tr("Desplegat, \(summary)") : tr("Plegat, \(summary)"))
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
                        if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityHint(expanded ? tr("Plega") : tr("Desplega"))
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
            ? loc(appStyles[sound.style].name) + (model.isAutomatic(app) ? tr(" (automàtic)") : "") : nil
        let level = sound.muted ? tr("Silenciada") : tr("\(Int((sound.volume * 100).rounded())) %")
        return [level, style, app.playing ? tr("Sonant") : nil].compactMap { $0 }.joined(separator: " · ")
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
                .accessibilityLabel(muted ? tr("Torna a sentir \(app.name)") : tr("Silencia \(app.name)"))
            }
            if expanded {
                HStack(spacing: 8) {
                    Text(tr("Volum")).font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                    Slider(value: Binding(get: { sound.wrappedValue.volume },
                                          set: { sound.wrappedValue.volume = ($0 * 20).rounded() / 20 }), in: 0...2)
                        .accessibilityLabel(tr("Volum de \(app.name)"))
                    Text(tr("\(Int((sound.wrappedValue.volume * 100).rounded())) %"))
                        .font(.caption.monospacedDigit()).frame(width: 42, alignment: .trailing)
                }
                .opacity(muted ? 0.5 : 1)
                HStack(spacing: 8) {
                    Text(tr("Estil")).font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                    Picker(tr("Estil"), selection: sound.style) {
                        ForEach(appStyles.indices, id: \.self) { Text(loc(appStyles[$0].name)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                    Spacer()
                }
                let others = model.outputs.filter(model.isActive)
                if !model.sameEverywhere && others.count > 1 {
                    Text(tr("On sona")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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
        let correction = headphone.map { [HeadphoneModel.other.id, HeadphoneModel.otherSony.id].contains($0.id) ? tr("Ajustos propis") : loc($0.name) }
        let volume = model.isActive(output) ? output.volume.map { tr("\(Int(($0 * 100).rounded())) %") } : nil
        let battery = model.battery(output).map { "🔋 \($0)" }
        return [model.isMain(output) ? tr("Principal") : nil, correction, volume, battery].compactMap { $0 }.joined(separator: " · ")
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
                    Toggle(tr("Sona també a \(output.name)"), isOn: route.active).toggleStyle(.switch)
                        .controlSize(.small).labelsHidden()
                }
            }
            if expanded {
                if active, let volume = output.volume {
                    HStack(spacing: 8) {
                        Text(tr("Volum")).font(.caption).foregroundStyle(.secondary).frame(width: 44, alignment: .leading)
                        Slider(value: Binding(get: { volume }, set: { model.setVolume($0, output) }), in: 0...1)
                            .accessibilityLabel(tr("Volum de \(output.name)"))
                        Text(tr("\(Int((volume * 100).rounded())) %")).font(.caption.monospacedDigit())
                            .frame(width: 42, alignment: .trailing)
                    }
                }
                if !active {
                    Text(tr("Activa-la per sentir-hi el so.")).font(.caption).foregroundStyle(.secondary)
                }
            }
            if active && !model.sameEverywhere {
                HStack {
                    Text(tr("Què hi sona")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    if route.wrappedValue.all && route.wrappedValue.exceptions.isEmpty {
                        Text(tr("Tot")).font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button(tr("Posa-ho tot")) { route.wrappedValue.setRest(true, keeping: []) }
                            .buttonStyle(.link).font(.caption)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                    ForEach(model.apps) { app in
                        TrackChip(name: app.name, path: app.path, on: route.wrappedValue.includes(app.id)) {
                            route.wrappedValue.set(app.id, included: !route.wrappedValue.includes(app.id))
                        }
                    }
                    TrackChip(name: tr("La resta"), path: nil, on: route.wrappedValue.all) {
                        route.wrappedValue.setRest(!route.wrappedValue.all, keeping: model.apps.map(\.id))
                    }
                }
            }
            if expanded {
                HStack(spacing: 8) {
                    if active {
                        Button(tr("Ajusta'n el so")) { model.focus(output); model.tab = .sound }
                            .controlSize(.small)
                    }
                    if !model.isMain(output) {
                        Button(tr("Fes-la principal")) { output.makeDefault() }.controlSize(.small)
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
            .help(tr("Arrossega per fer el panell més alt o més baix"))
            .accessibilityLabel(tr("Alçada del panell"))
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
        .help(tr("Doble clic per tornar a 0"))
        .accessibilityElement()
        .accessibilityLabel(unit.isEmpty ? name : tr("\(name) \(unit)"))
        .accessibilityValue(String(format: tr("%+.1f decibels"), value))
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
            Text(recording ? tr("Prem-la…") : model.shortcut(command).text)
                .font(.callout.monospaced().weight(.medium))
                .frame(minWidth: 70)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(recording ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.08),
                            in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tr("Drecera per a \(command.name): \(model.shortcut(command).text). Clica per canviar-la."))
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
        .help(tr("Arrossega cada punt amunt o avall. Doble clic: tot a 0."))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Corba de l'equalitzador"))
        .accessibilityValue(zip(names, values).map { tr("\($0) \(Int($1)) dB") }.joined(separator: ", "))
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
