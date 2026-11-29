import Foundation

enum DeckSharing: String, Codable, CaseIterable, Identifiable {
    case never, ask, automatic

    var id: Self { self }
    var title: String {
        switch self {
        case .never: return "Nur am Mac"
        case .ask: return "Jedes Mal fragen"
        case .automatic: return "Automatisch bei erreichbarem iPad"
        }
    }
}

enum DeckColor: String, Codable, CaseIterable, Identifiable {
    case blue, purple, green, orange, pink, gray
    var id: Self { self }
    var title: String {
        switch self {
        case .blue: return "Blau"
        case .purple: return "Violett"
        case .green: return "Grün"
        case .orange: return "Orange"
        case .pink: return "Pink"
        case .gray: return "Grau"
        }
    }
}

enum DeckAction: String, Codable, CaseIterable, Identifiable {
    case app, link, prism, script, shortcut, wait, clip, screenshot, pause

    var id: Self { self }
    var title: String {
        switch self {
        case .app: return "App öffnen"
        case .link: return "Webseite öffnen"
        case .prism: return "Prism-Instanz starten"
        case .script: return "Lokales Skript starten"
        case .shortcut: return "Apple-Kurzbefehl ausführen"
        case .wait: return "Warten"
        case .clip: return "Replay-Clip speichern"
        case .screenshot: return "Screenshot aufnehmen"
        case .pause: return "Clipping umschalten"
        }
    }

    var needsValue: Bool {
        switch self {
        case .app, .link, .prism, .script, .shortcut, .wait: return true
        case .clip, .screenshot, .pause: return false
        }
    }

    func isValid(_ value: String) -> Bool {
        switch self {
        case .app: return value.hasPrefix("/") && value.lowercased().hasSuffix(".app")
        case .link:
            guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return false }
            return ["http", "https"].contains(scheme) && url.host != nil
        case .prism, .shortcut: return !value.isEmpty && !value.hasPrefix("-")
        case .script: return value.hasPrefix("/")
        case .wait:
            guard let duration = Double(value) else { return false }
            return (0.1...60).contains(duration)
        case .clip, .screenshot, .pause: return true
        }
    }
}

struct DeckStep: Codable, Identifiable {
    var id = UUID()
    var action: DeckAction = .app
    var value = ""

    var input: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
}

struct DeckButton: Codable, Identifiable {
    static let symbols = [
        "bolt.fill", "play.fill", "gamecontroller.fill", "person.2.fill", "terminal.fill",
        "app.fill", "link", "film.fill", "camera.fill", "music.note", "folder.fill",
        "headphones", "mic.fill", "timer", "sparkles", "house.fill", "globe", "square.stack.fill"
    ]

    var id = UUID()
    var title = ""
    var symbol = "bolt.fill"
    var color: DeckColor = .blue
    var serverStatus = false
    var host = "simplexsmp.eu"
    var port = 25565
    var allowRemoteScripts = false
    var steps: [DeckStep] = [DeckStep()]

    var serverHost: String { host.trimmingCharacters(in: .whitespacesAndNewlines) }
    var remoteAllowed: Bool { allowRemoteScripts || !steps.contains { $0.action == .script || $0.action == .shortcut } }
    var valid: Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if serverStatus {
            return (1...65535).contains(port) && !serverHost.isEmpty && serverHost.utf8.count <= 255
                && serverHost.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
                && !serverHost.contains("/") && !serverHost.contains("@")
        }
        return !steps.isEmpty && steps.allSatisfy { $0.action.isValid($0.input) }
    }

    static var defaults: [DeckButton] {
        [
            DeckButton(title: "Simplex SMP", symbol: "person.2.fill", color: .green, serverStatus: true, steps: []),
            DeckButton(title: "Replay speichern", symbol: "film.fill", color: .purple, steps: [DeckStep(action: .clip)]),
            DeckButton(title: "Screenshot", symbol: "camera.fill", color: .blue, steps: [DeckStep(action: .screenshot)])
        ]
    }
}

struct DeckConfiguration: Codable {
    var buttons = DeckButton.defaults
    var ipadEnabled = false
    var sharing = DeckSharing.ask
    var shareScreen = false
}

/// Short-lived capabilities let a paired foreground iPad submit a saved action once.
struct DeckPeer {
    let token = UUID()
    var lastSeen: TimeInterval
    var visible: Bool
    private var requests: Set<UUID> = []

    init(lastSeen: TimeInterval, visible: Bool) {
        self.lastSeen = lastSeen
        self.visible = visible
    }

    func isReachable(at uptime: TimeInterval) -> Bool { uptime - lastSeen < 13 }

    var canAcceptRequests: Bool { requests.count < 4096 }

    mutating func consume(token: UUID, request: UUID) -> Bool {
        guard token == self.token, canAcceptRequests else { return false }
        return requests.insert(request).inserted
    }
}
