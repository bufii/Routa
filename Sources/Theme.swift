import SwiftUI

/// Colors que pots canviar a Configuració avançada › Personalització.
/// Es desen pel nom del color de la paleta; sense res desat, els de sempre.
enum Theme {
    static let palette: [(name: String, color: Color)] = [
        ("Blau", .blue), ("Índigo", .indigo), ("Lila", .purple), ("Rosa", .pink), ("Vermell", .red), ("Taronja", .orange),
        ("Groc", .yellow), ("Verd", .green), ("Menta", .mint), ("Turquesa", .teal), ("Cian", .cyan), ("Gris", .gray),
    ]

    /// Què es pot pintar: els modes de soroll i l'equalitzador.
    enum Item: String, CaseIterable, Identifiable {
        case silence, music, cancelling, ambient, off, equalizer
        var id: String { rawValue }

        var name: String {
            switch self {
            case .equalizer: return tr("Equalitzador")
            default: return Mode(rawValue: rawValue)!.name
            }
        }

        var standard: String {
            switch self {
            case .silence: return "Índigo"
            case .music: return "Rosa"
            case .cancelling: return "Blau"
            case .ambient: return "Turquesa"
            case .off: return "Gris"
            case .equalizer: return "Blau"
            }
        }
    }

    static func name(_ item: Item) -> String { UserDefaults.standard.string(forKey: "color." + item.rawValue) ?? item.standard }

    static func color(_ item: Item) -> Color {
        let wanted = name(item)
        return palette.first { $0.name == wanted }?.color ?? .accentColor
    }

    static func set(_ name: String, for item: Item) {
        UserDefaults.standard.set(name == item.standard ? nil : name, forKey: "color." + item.rawValue)
    }

    static var changed: Bool { Item.allCases.contains { name($0) != $0.standard } }
    static func reset() { Item.allCases.forEach { UserDefaults.standard.removeObject(forKey: "color." + $0.rawValue) } }

    static var equalizer: Color { color(.equalizer) }
}
