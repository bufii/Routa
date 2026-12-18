import Foundation

/// Idiomes de l'app. Els textos del codi són en català i fan de clau:
/// Resources/translations.json té la traducció de cada clau per a cada idioma.
enum Language: String, CaseIterable, Identifiable {
    case system, en, ca, es, eu, gl, fr, de, it, pt

    var id: String { rawValue }

    /// El nom de cada idioma en el seu propi idioma.
    var name: String {
        switch self {
        case .system: return tr("Automàtic (el del Mac)")
        case .en: return "English"
        case .ca: return "Català"
        case .es: return "Español"
        case .eu: return "Euskara"
        case .gl: return "Galego"
        case .fr: return "Français"
        case .de: return "Deutsch"
        case .it: return "Italiano"
        case .pt: return "Português"
        }
    }

    /// L'idioma que es fa servir de debò: amb «Automàtic», el primer del Mac
    /// que l'app sap parlar; si no en sap cap, l'anglès.
    var resolved: Language {
        guard self == .system else { return self }
        for code in Locale.preferredLanguages {
            let base = String(code.prefix(while: { $0 != "-" && $0 != "_" }))
            if let lang = Language(rawValue: base), lang != .system { return lang }
        }
        return .en
    }

    /// L'idioma triat. Canviar-lo canvia tots els textos que es dibuixin després.
    nonisolated(unsafe) static var current: Language = {
        Language(rawValue: UserDefaults.standard.string(forKey: "language") ?? "") ?? .system
    }() {
        didSet { table = Language.load(current.resolved) }
    }

    nonisolated(unsafe) static var table: [String: String] = load(current.resolved)

    private static func load(_ lang: Language) -> [String: String] {
        guard lang != .ca,
              let url = Bundle.main.url(forResource: "translations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let all = try? JSONDecoder().decode([String: [String: String]].self, from: data)
        else { return [:] }
        return all[lang.rawValue] ?? [:]
    }
}

/// Un text de l'app, amb els valors que hi van a dins a part:
/// `tr("Volum de \(nom)")` busca la clau «Volum de %@» i hi posa el nom.
struct Tr: ExpressibleByStringInterpolation {
    var key: String
    var args: [String] = []

    init(stringLiteral value: String) { key = value }
    init(stringInterpolation parts: Parts) { key = parts.key; args = parts.args }

    struct Parts: StringInterpolationProtocol {
        var key = ""
        var args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ literal: String) { key += literal }
        mutating func appendInterpolation<T>(_ value: T) { key += "%@"; args.append("\(value)") }
    }
}

/// Tradueix un text escrit al codi. Els valors de dins van als %@ en ordre,
/// o a %1$@, %2$@… si la traducció els vol en un altre ordre.
func tr(_ text: Tr) -> String {
    var out = Language.table[text.key] ?? text.key
    if text.args.isEmpty { return out }
    if out.contains("%1$@") {
        for (i, arg) in text.args.enumerated() { out = out.replacingOccurrences(of: "%\(i + 1)$@", with: arg) }
        return out
    }
    for arg in text.args {
        guard let r = out.range(of: "%@") else { break }
        out.replaceSubrange(r, with: arg)
    }
    return out
}

/// Tradueix un text que ve d'una variable (noms d'estils, de models, de colors…).
/// Si no hi ha traducció, el deixa igual: els noms dels aparells no es toquen.
func loc(_ text: String) -> String { Language.table[text] ?? text }
