import Foundation

enum DeckTheme: String, Codable, CaseIterable, Identifiable {
    case studio, graphite, paper, blocks
    var id: Self { self }

    var title: String {
        switch self {
        case .studio: return "Studio"
        case .graphite: return "Graphit"
        case .paper: return "Papier"
        case .blocks: return "Blockwelt"
        }
    }
}

enum DeckToolbarMode: String, Codable, CaseIterable, Identifiable {
    case shown, hideInFullScreen, hidden
    var id: Self { self }

    var title: String {
        switch self {
        case .shown: return "Immer anzeigen"
        case .hideInFullScreen: return "Im Vollbild ausblenden"
        case .hidden: return "Ausgeblendet"
        }
    }

    func hides(fullScreen: Bool) -> Bool {
        self == .hidden || (self == .hideInFullScreen && fullScreen)
    }
}

enum DeckGridSpacing: String, Codable, CaseIterable, Identifiable {
    case tight, normal, airy
    var id: Self { self }

    var title: String {
        switch self {
        case .tight: return "Eng"
        case .normal: return "Normal"
        case .airy: return "Weit"
        }
    }

    var gap: CGFloat {
        switch self {
        case .tight: return 6
        case .normal: return 12
        case .airy: return 18
        }
    }

    var inset: CGFloat {
        switch self {
        case .tight: return 12
        case .normal: return 24
        case .airy: return 30
        }
    }
}

struct DeckThemeOverrides: Codable, Equatable {
    var background: String?
    var surface: String?
    var ink: String?
    var accent: String?
    var cornerRadius: Double?
    var landscape: Bool?
}

enum DeckMark: String, Codable, CaseIterable, Identifiable {
    case symbol, image, placeholder, none
    var id: Self { self }

    var title: String {
        switch self {
        case .symbol: return "Systemsymbol"
        case .image: return "Bild oder GIF"
        case .placeholder: return "Textplatzhalter"
        case .none: return "Ohne Icon"
        }
    }
}

enum DeckArtworkPlacement: String, Codable, CaseIterable, Identifiable {
    case icon, cover
    var id: Self { self }
    var title: String { self == .icon ? "Als Icon" : "Als Tastenhintergrund" }
}

struct DeckArtwork: Codable, Equatable, Sendable {
    enum Format: String, Codable, Sendable {
        case png, gif
    }

    let id: UUID
    let format: Format
    let aspect: Double

    var fileName: String { id.uuidString + "." + format.rawValue }
}

struct DeckScriptDefinition: Codable, Equatable {
    enum Refresh: Int, Codable, CaseIterable, Identifiable {
        case manual = 0, frequent = 15, minute = 60, infrequent = 300
        var id: Self { self }

        var title: String {
            switch self {
            case .manual: return "Beim Öffnen und Antippen"
            case .frequent: return "Alle 15 Sekunden"
            case .minute: return "Jede Minute"
            case .infrequent: return "Alle fünf Minuten"
            }
        }
    }

    static let example = """
    return {
      value: mac.cpuPercent + " %",
      detail: "RAM " + mac.memoryPercent + " %",
      progress: mac.cpuPercent / 100,
      icon: "cpu"
    };
    """

    var source = example
    var refresh = Refresh.minute

    var valid: Bool {
        !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && source.utf8.count <= 32_768 && !source.contains("\0")
    }
}

enum DeckHexColor {
    static func packedRGB(_ input: String) -> UInt32? {
        let digits = input.hasPrefix("#") ? input.dropFirst() : Substring(input)
        guard digits.count == 6, digits.utf8.allSatisfy({
            (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0)
        }) else { return nil }
        return UInt32(digits, radix: 16)
    }
}

enum DeckLink {
    static func normalized(_ input: String) -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains("://"), !text.hasPrefix("/") else { return text }
        return "https://" + text
    }
}
