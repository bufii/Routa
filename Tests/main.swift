// Proves del processament de so i de les dades. S'executen amb ./test.sh
import Foundation

Language.current = .ca   // els textos de les proves són en català

var failures = 0
func expect(_ ok: Bool, _ what: String) {
    print(ok ? "  ok    \(what)" : "  FALLA \(what)")
    if !ok { failures += 1 }
}
func db(_ x: Double) -> Double { 20 * log10(max(x, 1e-9)) }
let rate = 44100.0
func sine(_ freq: Double, _ amp: Double, _ i: Int) -> Float { Float(amp * sin(2 * .pi * freq * Double(i) / rate)) }

print("Models")
let models = HeadphoneModel.all
expect(!models.isEmpty, "headphones.json es llegeix (\(models.count) models)")
expect(Set(models.map(\.id)).count == models.count, "els id no es repeteixen")
expect(models.allSatisfy { m in m.presets.allSatisfy { !$0.bands.isEmpty && $0.bands.count + toneControls.count <= Equalizer.maxBands } },
       "cada estil té filtres i hi caben")
expect(HeadphoneModel.detect(modelUID: "e63 54c", name: "nom canviat")?.id == "wf-1000xm5", "detecta pel codi de model")
expect(HeadphoneModel.detect(modelUID: "", name: "WH-1000XM5")?.id == "wh-1000xm5", "detecta pel nom")
expect(HeadphoneModel.detect(modelUID: "Speaker", name: "MacBook Pro Speakers")?.id == "macbook-speakers"
       && HeadphoneModel.detect(modelUID: "", name: "Altaveus del MacBook Air")?.id == "macbook-speakers", "detecta els altaveus del MacBook")
expect(HeadphoneModel.detect(modelUID: "", name: "WONDERBOOM")?.id == "wonderboom", "detecta el WONDERBOOM")
expect(HeadphoneModel.detect(modelUID: "123 94", name: "Altaveu de la cuina")?.id == "wonderboom", "detecta el WONDERBOOM amb un altre nom")
expect(HeadphoneModel.detect(modelUID: "201b 4c", name: "AirPods de Martí")?.id == "airpods-4-anc"
       && HeadphoneModel.detect(modelUID: "200f 4c", name: "Els meus")?.id == "airpods-2"
       && HeadphoneModel.detect(modelUID: "2013 4c", name: "x")?.id == "airpods-3", "detecta els AirPods pel model")
expect(HeadphoneModel.detect(modelUID: "", name: "AirPods de l'Anna")?.id == "airpods-4"
       && HeadphoneModel.detect(modelUID: "", name: "AirPods Pro de l'Anna")?.id == "airpods-pro-2"
       && HeadphoneModel.detect(modelUID: "", name: "AirPods Max de l'Anna")?.id == "airpods-max", "pel nom, la coincidència més llarga")
expect(HeadphoneModel.detect(modelUID: "ffff 1234", name: "Desconeguts")?.id == nil
       && HeadphoneModel.unknown(speaker: true).id == "generic-speaker" && HeadphoneModel.unknown(speaker: false).id == "other",
       "desconeguts: altaveu o auriculars segons el tipus")

print("Importació")
let text = "Preamp: -2.6 dB\r\nFilter 1: ON LSC Fc 105 Hz Gain -0.1 dB Q 0.70\r\nFilter 2: ON PK Fc 157 Hz Gain -2.4 dB Q 0.72\r\nFilter 3: OFF PK Fc 1 Hz Gain 1 dB Q 1\r\nFilter 4: ON PK Fc 100 Hz Gain 99 dB Q 1"
let parsed = Band.parse(autoEq: text)
expect(parsed.count == 2 && parsed.last?.gain == -2.4, "llegeix ParametricEQ.txt i descarta filtres no vàlids")
expect(Band.parse(autoEq: "hola").isEmpty, "rebutja un fitxer que no toca")

print("Equalitzador")
for model in models {
    for preset in model.presets {
        let eq = Equalizer()
        let preamp = eq.update(bands: preset.bands, sampleRate: rate)
        eq.beginBlock()
        var worst = 0.0
        for freq in [50.0, 157, 1000, 3500, 10000] {
            var peak = 0.0
            for i in 0..<44100 {
                let y = Double(eq.process(sine(freq, 0.5, i), channel: 0))
                if i > 22050 { peak = max(peak, abs(y)) }
            }
            let expected = preamp + preset.bands.reduce(0) { $0 + Biquad($1, sampleRate: rate).response(at: freq, sampleRate: rate) }
            worst = max(worst, abs(db(peak / 0.5) - expected))
        }
        expect(worst < 0.1 && preamp > -20, "\(model.name) · \(preset.name)")
    }
}

print("Canals per aplicació")
let strip = Strip()
strip.volume = 0.5
let ones = [Float](repeating: 0.5, count: 2 * 44100)
var mixed = [Float](repeating: 0.1, count: 2 * 44100)
strip.add(ones, channels: 2, to: &mixed, frames: 44100)
expect(abs(mixed[2 * 44099] - 0.35) < 0.001 && abs(mixed[2 * 44099 + 1] - 0.35) < 0.001, "aplica el volum i suma a la barreja")

print("Sortides")
var route = Route()
expect(route.includes("a") && route.includes("nova"), "d'entrada hi sona tot")
route.set("a", included: false)
expect(!route.includes("a") && route.includes("b"), "es pot treure una app")
route.setRest(false, keeping: ["a", "b"])
expect(!route.includes("a") && route.includes("b") && !route.includes("nova"), "treure la resta no toca les triades")
route.setRest(true, keeping: ["a", "b"])
expect(!route.includes("a") && route.includes("b") && route.includes("nova"), "i tornar-la a posar, tampoc")

print("Volum extra")
func boosted(_ decibels: Double, _ amp: Double) -> (peak: Double, gain: Double) {
    let b = Booster()
    b.update(decibels: decibels, sampleRate: rate); b.beginBlock()
    for _ in 0..<88200 { _ = b.process(0, 0) }
    var peak = 0.0, energy = 0.0
    for i in 0..<88200 {
        let y = Double(b.process(sine(997, amp, i), 0).0)
        peak = max(peak, abs(y))
        if i >= 44100 { energy += y * y }
    }
    return (peak, 10 * log10(energy / 44100 / (amp * amp / 2)))
}
expect(abs(boosted(0, 0.9).gain) < 0.05, "a 0 dB no canvia res")
expect(abs(boosted(12, 0.2).gain - 12) < 0.05, "+12 dB exactes amb so fluix")
expect(boosted(12, 1).peak <= Booster.ceiling + 1e-6, "no satura amb so fort")
let burst = Booster()
burst.update(decibels: 20, sampleRate: rate); burst.beginBlock()
var burstPeak: Float = 0
for i in 0..<441000 {
    let y = burst.process(((i / 3000) % 2 == 0 ? 0.01 : 1) * Float.random(in: -1...1), 0)
    burstPeak = max(burstPeak, abs(y.0))
}
expect(Double(burstPeak) <= Booster.ceiling + 1e-6, "no satura amb salts bruscos")

print("Aïllament")
func level(_ iso: Isolation, _ seconds: Double, _ amp: Double) -> Double {
    var energy = 0.0
    let n = Int(seconds * rate), tail = Int(rate / 2)
    for i in 0..<n {
        let x = sine(440, amp, i), y = iso.process(x, x)
        if i >= n - tail { energy += Double(y.0 * y.0) }
    }
    return db((energy / Double(tail)).squareRoot())
}
for deep in [false, true] {
    let iso = Isolation()
    iso.update(.init(masking: true, deep: deep, maskLevel: 1), sampleRate: rate); iso.beginBlock()
    expect(abs(level(iso, 15, 0) + 24) < 1.5, "so \(deep ? "greu" : "suau") al nivell previst")
    expect(abs(level(iso, 6, 0.002) - db(0.002 / 2.0.squareRoot())) < 1, "s'esvaeix quan sona música")
}
let lift = Isolation()
lift.update(.init(liftQuiet: true), sampleRate: rate); lift.beginBlock()
expect(level(lift, 10, 0.005) > db(0.005 / 2.0.squareRoot()) + 7, "puja els passatges fluixos")
expect(abs(level(lift, 10, 0.5) - db(0.5 / 2.0.squareRoot())) < 0.2, "no toca els forts")

print("Millores")
func run(_ b: Booster, seconds: Double, _ make: (Int) -> (Float, Float)) -> (rmsL: Double, rmsR: Double) {
    b.beginBlock()
    var sum = SIMD2<Double>.zero
    let total = Int(seconds * rate), tail = Int(rate)
    for i in 0..<total {
        let (l, r) = make(i); let (x, y) = b.process(l, r)
        if i >= total - tail { sum += SIMD2(Double(x * x), Double(y * y)) }
    }
    return ((sum[0] / Double(tail)).squareRoot(), (sum[1] / Double(tail)).squareRoot())
}
func sine(_ f: Double, _ a: Float, _ i: Int) -> Float { a * Float(sin(2 * Double.pi * f * Double(i) / rate)) }
for (amplitude, expected) in [(Float(0.05), 0.1), (Float(0.5), 0.141)] {
    let b = Booster(); b.update(decibels: 0, sampleRate: rate); b.setEnhancements(leveling: true, crossfeed: false)
    let out = run(b, seconds: 12) { let s = sine(440, amplitude, $0); return (s, s) }
    expect(abs(db(out.rmsL) - db(expected)) < 1, "iguala el volum (\(amplitude) → \(String(format: "%.3f", out.rmsL)))")
}
for (f, low) in [(100.0, true), (10000.0, false)] {
    let b = Booster(); b.update(decibels: 0, sampleRate: rate); b.setEnhancements(leveling: false, crossfeed: true)
    let out = run(b, seconds: 2) { (sine(f, 0.5, $0), 0) }
    expect(low ? out.rmsR > out.rmsL * 0.4 : out.rmsR < out.rmsL * 0.1,
           "barreja \(low ? "els greus" : "poc els aguts") a l'altre costat")
}
let fast = Booster(); fast.update(decibels: 0, sampleRate: 192000); fast.setEnhancements(leveling: false, crossfeed: true)
fast.beginBlock(); for i in 0..<2000 { _ = fast.process(sine(100, 0.5, i), 0) }
expect(true, "funciona a 192 kHz")
let tone = ToneGenerator(); tone.frequency = 1000; tone.level = 0.1
let buffer = UnsafeMutablePointer<Float>.allocate(capacity: 2 * 48000); buffer.initialize(repeating: 0, count: 2 * 48000)
tone.add(to: buffer, frames: 48000, rate: rate)
let samples = (0..<48000).map { abs(buffer[2 * $0]) }
let first = samples[5000..<20000].max()!, second = samples[29000..<44000].max()!
expect(abs(Double(max(first, second)) - 0.1) < 0.01 && Double(min(first, second)) < 0.001, "to de la prova: intermitent i al nivell triat")

let line = DelayLine()
var heard = [Float]()
for i in 0..<10 { heard.append(line.process(i == 0 ? 1 : 0, 0, delay: 4).0) }
expect(heard.firstIndex(of: 1) == 4, "retarda una sortida les mostres demanades")
let ticker = ToneGenerator(); ticker.ticks = true
let tickBuffer = UnsafeMutablePointer<Float>.allocate(capacity: 2 * 4800); tickBuffer.initialize(repeating: 0, count: 2 * 4800)
ticker.add(to: tickBuffer, frames: 4800, rate: 48000, hostSeconds: 99.95)
let loudFrames = (0..<4800).filter { abs(tickBuffer[2 * $0]) > 0.01 }
expect(loudFrames.first.map { abs($0 - 2400) < 10 } == true && loudFrames.last! < 2400 + 1500,
       "el tic sona just al segon exacte")

print("Protocol Sony")
let payload: [UInt8] = [0x68, 0x17, 0x3C, 0x3D, 0x3E, 0x00, 0x14]
let frame = Headphones.frame(type: 0x0C, sequence: 1, payload)
let back = Headphones.parse(Array(frame.dropFirst().dropLast()))
expect(back?.payload == payload && back?.sequence == 1, "codifica i descodifica una trama")
var broken = Array(frame.dropFirst().dropLast()); broken[2] ^= 1
expect(Headphones.parse(broken) == nil, "rebutja una trama corrupta")

var options = Headphones.Options()
expect(options.read([0xF7, 0x03, 0x02, 0x35, 0x20]) && options.left == .noise && options.right == .playback, "llegeix els tocs")
expect(options.read([0xFB, 0x03, 0x01, 0x35, 0x01, 0x00, 0x02]) && options.cycle == .cancellingAmbient, "llegeix els modes que alterna")
expect(options.read([0xF7, 0x01, 0x00]) && options.pauseWhenRemoved == true, "llegeix la pausa automàtica")
expect(options.read([0x27, 0x05, 0x11, 0x00]) && options.powerOffWhenRemoved == false, "llegeix l'apagada automàtica")
expect(options.read([0x23, 0x09, 0x64, 0x00, 0x63, 0x00, 0x64, 0x64]) && options.battery?.right == 99, "llegeix la bateria")
expect(!options.read([0x67, 0x17, 1, 1, 0, 0, 20]) && !options.read([0xF7]), "ignora la resta de missatges")

// Bateria i automàtic
let profiler = #"{"SPBluetoothDataType":[{"device_connected":[{"AirPods":{"device_address":"AA:BB:CC:DD:EE:FF","device_batteryLevelLeft":"80%","device_batteryLevelRight":"75%","device_batteryLevelCase":"60%"}},{"WONDERBOOM":{"device_address":"11:22:33:44:55:66","device_batteryLevelMain":"40%"}},{"Ratolí":{"device_address":"00:00:00:00:00:01"}}]}]}"#
let levels = Batteries.parse(Data(profiler.utf8))
expect(levels["aa-bb-cc-dd-ee-ff"]?.text == "E 80 % · D 75 % · estoig 60 %" && levels["11-22-33-44-55-66"]?.text == "40 %" && levels.count == 2,
       "llegeix la bateria dels dispositius")
expect(AppKind.of("us.zoom.xos") == .calls && AppKind.of("com.spotify.client") == .music && AppKind.of("com.google.Chrome") == nil
       && AppKind.calls.defaultStyle == 1, "reconeix el tipus d'app")

// Protocol de Sony: totes les variants
typealias V = Headphones.Variant
let xm5 = V.parse([0x67, 0x17, 0x01, 0x01, 0x00, 0x00, 0x14])
expect(xm5?.0 == .cancelling && xm5?.1 == .v2(sub: 0x17, wind: false)
       && V.v2(sub: 0x17, wind: false).set(.ambient(level: 10)) == [0x68, 0x17, 0x01, 0x01, 0x01, 0x00, 0x0A]
       && V.v2(sub: 0x17, wind: false).set(.off) == [0x68, 0x17, 0x01, 0x00, 0x00, 0x00, 0x14], "WF-1000XM5: igual que abans")
expect(V.parse([0x69, 0x15, 0x01, 0x01, 0x01, 0x00, 0x0F])?.0 == .ambient(level: 15)
       && V.v2(sub: 0x15, wind: false).set(.cancelling) == [0x68, 0x15, 0x01, 0x01, 0x00, 0x00, 0x14], "v2 amb subtipus 0x15")
expect(V.parse([0x67, 0x17, 0x01, 0x01, 0x00, 0x02, 0x00, 0x05])?.1 == .v2(sub: 0x17, wind: true)
       && V.parse([0x67, 0x17, 0x01, 0x01, 0x01, 0x02, 0x00, 0x05])?.0 == .ambient(level: 5)
       && V.v2(sub: 0x17, wind: true).set(.cancelling) == [0x68, 0x17, 0x01, 0x01, 0x00, 0x02, 0x00, 0x14], "v2 amb reducció del vent")
expect(V.parse([0x67, 0x02, 0x11, 0x02, 0x02, 0x01, 0x00, 0x00])?.0 == .cancelling
       && V.parse([0x67, 0x02, 0x11, 0x00, 0x00, 0x01, 0x00, 0x0A])?.0 == .ambient(level: 10)
       && V.parse([0x67, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x0A])?.0 == .off
       && V.v1(wind: false).set(.ambient(level: 10)) == [0x68, 0x02, 0x11, 0x00, 0x00, 0x01, 0x00, 0x0A]
       && V.v1(wind: true).set(.cancelling) == [0x68, 0x02, 0x11, 0x02, 0x02, 0x01, 0x00, 0x00], "v1 (models antics)")
expect(V.parse([0x67, 0x03, 0x01]) == nil && V.parse([0xF7, 0x17, 0x01, 0x01, 0x00, 0x00, 0x14]) == nil, "no confon altres missatges")
var single = Headphones.Options()
expect(single.read([0x11, 0x00, 0x50, 0x00]) && single.singleBattery == 80
       && single.read([0x23, 0x01, 0x40, 0x00, 0x3C, 0x00]) && single.battery?.left == 64, "bateria v1 i dual2")
expect(HeadphoneModel.unknown(speaker: false, modelUID: "1234 54c").id == "other-sony"
       && HeadphoneModel.find(id: "other-sony")?.controlsNoise == true && HeadphoneModel.other.presets.count == 3
       && HeadphoneModel.find(id: "wh-1000xm5")?.controlsNoise == true && HeadphoneModel.find(id: "wh-1000xm5")?.hasExtras == false
       && HeadphoneModel.find(id: "wf-1000xm5")?.hasExtras == true, "Sony desconeguts i capacitats")

var voice = Headphones.Options()
expect(voice.read([0x47, 0x01, 0x00, 0x00], command2: true) && voice.voiceGuidance == true
       && voice.read([0x49, 0x01, 0x01, 0x00], command2: true) && voice.voiceGuidance == false, "avís de veu v2 (0 = activat)")
expect(voice.read([0x47, 0x01, 0x00], command2: true) && voice.voiceGuidance == true, "avís de veu v2 amb resposta curta")
voice.v1 = true
expect(voice.read([0x47, 0x01, 0x01, 0x01], command2: true) && voice.voiceGuidance == true
       && !voice.read([0x47, 0x01, 0x01], command2: true), "avís de veu v1")
expect([BatteryPart(label: "E", level: 15), BatteryPart(label: "estoig", level: 60)].text == "E 15 % · estoig 60 %"
       && BatteryPart(label: "E", level: 15).name == "L'auricular esquerre", "text de la bateria")
expect(fineControls.count == 10 && fineControls[5].name == "1k" && fineControls[0].band(3).kind == .lowShelf, "equalitzador de deu bandes")

print("Idiomes")
Language.current = .en
expect(BatteryPart(label: "E", level: 15).name == "The left earbud", "traducció a l'anglès")
expect(tr("Volum de \("Spotify")") == "Spotify volume", "traducció amb un valor a dins")
Language.current = .de
expect(tr("Drecera per a \("A"): \("B"). Clica per canviar-la.") == "Kurzbefehl für A: B. Zum Ändern klicken.", "dos valors en alemany")
expect(loc("WONDERBOOM") == "WONDERBOOM", "els noms sense traducció es queden igual")
Language.current = .ca
expect(tr("Volum de \("x")") == "Volum de x", "el català fa servir el text del codi")

print(failures == 0 ? "\nTot correcte." : "\n\(failures) proves han fallat.")
exit(failures == 0 ? 0 : 1)

