import Foundation

/// Un estil de so: una llista de filtres amb nom.
struct Preset {
    let name: String
    let detail: String
    let bands: [Band]

    static let original = Preset(name: "Original", detail: "El so original, sense correcció.", bands: [])
}

/// Un model d'auriculars. Els models són a Resources/headphones.json.
struct HeadphoneModel: Decodable, Identifiable {
    let id: String
    let name: String
    let modelUIDs: [String]       // "producte fabricant" en hexadecimal, tal com ho dona CoreAudio
    let nameContains: [String]
    let noiseControl: String?     // "sony" (qualsevol Sony) o "sony-v2" (WF-1000XM5: també tocs i sensor)
    let kind: String?             // "speaker" per als altaveus; si no, auriculars
    let presets: [Preset]

    /// Es pot parlar amb ells pel canal de Sony (soroll i bateria, si el model en té).
    var controlsNoise: Bool { noiseControl?.hasPrefix("sony") == true }
    /// Tocs i sensor, que només hem pogut provar amb els WF-1000XM5.
    var hasExtras: Bool { noiseControl == "sony-v2" }
    var isSpeaker: Bool { kind == "speaker" }

    /// Per a qualsevol auricular que no sigui a la llista.
    static let other = HeadphoneModel(id: "other", name: "Altres auriculars", modelUIDs: [], nameContains: [],
                                      noiseControl: nil, kind: nil, presets: generic)

    /// Uns Sony que no són a la llista: provem el canal de Sony igualment.
    static let otherSony = HeadphoneModel(id: "other-sony", name: "Altres auriculars Sony", modelUIDs: [], nameContains: [],
                                          noiseControl: "sony", kind: nil, presets: generic)

    /// Estils per a qualsevol auricular, sense mesures.
    static let generic = [
        Preset(name: "Més greus", detail: "Més cop als greus.", bands: [Band(kind: .lowShelf, freq: 105, gain: 4, q: 0.7)]),
        Preset(name: "Brillant", detail: "Més aguts i detall.", bands: [Band(kind: .highShelf, freq: 8000, gain: 3, q: 0.7)]),
        Preset(name: "Veu clara", detail: "Les veus més endavant.",
               bands: [Band(kind: .lowShelf, freq: 150, gain: -2, q: 0.7), Band(kind: .peak, freq: 2500, gain: 3.5, q: 0.9)]),
    ]

    static let all: [HeadphoneModel] = {
        guard let url = Bundle.main.url(forResource: "headphones", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        do { return try JSONDecoder().decode([HeadphoneModel].self, from: data) }
        catch { NSLog("headphones.json no és vàlid: \(error)"); return [] }
    }()

    static func find(id: String) -> HeadphoneModel? {
        id == other.id ? other : id == otherSony.id ? otherSony : all.first { $0.id == id }
    }

    /// Primer pel model que anuncia el dispositiu (no canvia encara que li posis un altre nom);
    /// si no el coneixem, pel nom, triant la coincidència més llarga («AirPods Pro» abans que «AirPods»).
    static func detect(modelUID: String, name: String) -> HeadphoneModel? {
        if let found = all.first(where: { $0.modelUIDs.contains(modelUID.lowercased()) }) { return found }
        return all.compactMap { model -> (HeadphoneModel, Int)? in
            let lengths = model.nameContains.filter { name.localizedCaseInsensitiveContains($0) }.map(\.count)
            return lengths.max().map { (model, $0) }
        }.max { $0.1 < $1.1 }?.0
    }

    /// Un dispositiu Bluetooth que no és a la llista: si diu que és un altaveu, el tractem com a altaveu.
    static func unknown(speaker: Bool, modelUID: String = "") -> HeadphoneModel {
        if speaker { return find(id: "generic-speaker") ?? other }
        return modelUID.lowercased().hasSuffix(" 54c") ? otherSony : other   // 054c = Sony
    }
}

extension Preset: Decodable {}

extension Band: Decodable {
    private enum Key: String, CodingKey { case type, freq, gain, q }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        let type = try c.decode(String.self, forKey: .type)
        guard let band = Band(type: type, freq: try c.decode(Double.self, forKey: .freq),
                              gain: try c.decode(Double.self, forKey: .gain), q: try c.decode(Double.self, forKey: .q))
        else { throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "filtre no vàlid") }
        self = band
    }

    /// Noms de filtre d'AutoEq i Equalizer APO.
    init?(type: String, freq: Double, gain: Double, q: Double) {
        let kinds: [String: Kind] = ["PK": .peak, "PEQ": .peak, "LSC": .lowShelf, "LS": .lowShelf,
                                     "HSC": .highShelf, "HS": .highShelf]
        guard let kind = kinds[type.uppercased()], (10...24000).contains(freq),
              (-30...30).contains(gain), (0.1...20).contains(q) else { return nil }
        self.init(kind: kind, freq: freq, gain: gain, q: q)
    }

    /// Llegeix un fitxer "ParametricEQ.txt". Retorna [] si no n'hi ha cap filtre vàlid.
    static func parse(autoEq text: String) -> [Band] {
        let pattern = #/Filter\s*\d*:\s*ON\s+(\w+)\s+Fc\s+([\d.]+)\s*Hz\s+Gain\s+([-+]?[\d.]+)\s*dB\s+Q\s+([\d.]+)/#
        return text.matches(of: pattern).compactMap { m in
            guard let f = Double(m.2), let g = Double(m.3), let q = Double(m.4) else { return nil }
            return Band(type: String(m.1), freq: f, gain: g, q: q)
        }
    }
}

/// Els controls manuals que se sumen a la correcció.
let toneControls: [(name: String, band: (Double) -> Band)] = [
    ("Subgreus", { Band(kind: .lowShelf, freq: 60, gain: $0, q: 0.7) }),
    ("Greus", { Band(kind: .peak, freq: 150, gain: $0, q: 0.9) }),
    ("Mitjos", { Band(kind: .peak, freq: 800, gain: $0, q: 0.8) }),
    ("Veu", { Band(kind: .peak, freq: 2500, gain: $0, q: 1.0) }),
    ("Aguts", { Band(kind: .highShelf, freq: 8000, gain: $0, q: 0.7) }),
]

/// L'equalitzador avançat: deu bandes, d'octava en octava.
let fineControls: [(name: String, band: (Double) -> Band)] = [31.0, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000].map { f in
    let name = f < 1000 ? "\(Int(f))" : "\(Int(f / 1000))k"
    switch f {
    case 31: return (name, { Band(kind: .lowShelf, freq: f, gain: $0, q: 0.7) })
    case 16000: return (name, { Band(kind: .highShelf, freq: f, gain: $0, q: 0.7) })
    default: return (name, { Band(kind: .peak, freq: f, gain: $0, q: 1.4) })
    }
}
