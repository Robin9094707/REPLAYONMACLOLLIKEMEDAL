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
    case app, link, prism, script, shell, shortcut, minecraft, wait, clip, screenshot, pause

    var id: Self { self }
    var title: String {
        switch self {
        case .app: return "App öffnen"
        case .link: return "Webseite öffnen"
        case .prism: return "Prism-Instanz starten"
        case .script: return "Skriptdatei ausführen"
        case .shell: return "Shell-Skript schreiben"
        case .shortcut: return "Apple-Kurzbefehl ausführen"
        case .minecraft: return "Minecraft-Befehle ausführen"
        case .wait: return "Warten"
        case .clip: return "Replay-Clip speichern"
        case .screenshot: return "Screenshot aufnehmen"
        case .pause: return "Clipping umschalten"
        }
    }

    var requiresRemoteApproval: Bool {
        self == .script || self == .shell || self == .shortcut || self == .minecraft
    }

    func isValid(_ value: String) -> Bool {
        switch self {
        case .app: return value.hasPrefix("/") && value.lowercased().hasSuffix(".app")
        case .link:
            guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return false }
            return ["http", "https"].contains(scheme) && url.host != nil
        case .prism, .shortcut: return !value.isEmpty && !value.hasPrefix("-")
        case .script: return value.hasPrefix("/")
        case .shell: return !value.isEmpty && value.utf8.count <= 64_000 && !value.contains("\0")
        case .minecraft: return MinecraftCommandBatch.commands(value) != nil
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
    var scriptArguments: String?
    var minecraftChatKey: String?
    var minecraftInterval: Double?

    var input: String {
        action == .link ? DeckLink.normalized(value) : value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct DeckButton: Codable, Identifiable {
    static let symbols = [
        "bolt.fill", "play.fill", "gamecontroller.fill", "person.2.fill", "terminal.fill",
        "app.fill", "link", "film.fill", "camera.fill", "music.note", "folder.fill",
        "headphones", "mic.fill", "timer", "sparkles", "house.fill", "globe", "square.stack.fill",
        "clock", "cpu", "film", "record.circle", "music.note.list", "memorychip",
        "display", "thermometer.medium", "photo"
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
    var size: DeckTileSize?
    var widget: DeckWidget?
    var artwork: DeckArtwork?
    var artworkPlacement: DeckArtworkPlacement?
    var mark: DeckMark?
    var showTitle: Bool?
    var largeIcon: Bool?
    var placeholder: String?
    var accent: String?
    var scriptWidget: DeckScriptDefinition?
    var position: DeckPosition?
    var decorative: Bool?

    var tileSize: DeckTileSize { size ?? .standard }
    var serverHost: String { host.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isArtworkOnly: Bool { decorative == true && widget == nil && !serverStatus }
    var isSingleLink: Bool { widget == nil && !serverStatus && steps.count == 1 && steps.first?.action == .link }
    var remoteAllowed: Bool { !isArtworkOnly && (allowRemoteScripts || !steps.contains { $0.action.requiresRemoteApproval }) }
    var valid: Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if serverStatus {
            return (1...65535).contains(port) && !serverHost.isEmpty && serverHost.utf8.count <= 255
                && serverHost.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
                && !serverHost.contains("/") && !serverHost.contains("@")
        }
        if widget == .script { return scriptWidget?.valid == true }
        if widget != nil { return true }
        if isArtworkOnly { return mark == .image && artwork != nil && steps.isEmpty }
        return !steps.isEmpty && steps.allSatisfy { step in
            guard step.action.isValid(step.input) else { return false }
            if step.action == .minecraft {
                return MinecraftCommandBatch.isChatKey(step.minecraftChatKey ?? "t")
                    && (0.25...4).contains(step.minecraftInterval ?? 0.5)
            }
            return true
        }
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
    var tileDensity: DeckTileDensity?
    var theme: DeckTheme?
    var animateArtwork: Bool?
    var themeOverrides: [String: DeckThemeOverrides]?
}

enum DeckTileSize: String, Codable, CaseIterable, Identifiable {
    case small, standard, wide, large
    var id: Self { self }

    var title: String {
        switch self {
        case .small: return "Klein"
        case .standard: return "Normal"
        case .wide: return "Breit"
        case .large: return "Groß"
        }
    }

    var columns: Int { self == .wide || self == .large ? 2 : 1 }
    var height: Double {
        switch self {
        case .small: return 98
        case .standard, .wide: return 134
        case .large: return 194
        }
    }
}

enum DeckTileDensity: String, Codable, CaseIterable, Identifiable {
    case compact, comfortable, touch
    var id: Self { self }

    var title: String {
        switch self {
        case .compact: return "Kompakt"
        case .comfortable: return "Normal"
        case .touch: return "Groß"
        }
    }

    var columnWidth: Double {
        switch self {
        case .compact: return 110
        case .comfortable: return 147
        case .touch: return 194
        }
    }

    var scale: Double { columnWidth / 147 }
}

enum DeckWidget: String, Codable, CaseIterable, Identifiable {
    case clock, system, cpu, gpu, memory, temperature, music, replay, recording, script
    var id: Self { self }

    var title: String {
        switch self {
        case .clock: return "Uhr & Datum"
        case .system: return "CPU, RAM & Speicher"
        case .cpu: return "CPU-Auslastung"
        case .gpu: return "GPU-Auslastung"
        case .memory: return "Arbeitsspeicher"
        case .temperature: return "CPU-Temperatur"
        case .music: return "Musik-Player"
        case .replay: return "Replay-Puffer"
        case .recording: return "Bildschirmaufnahme"
        case .script: return "JavaScript-Widget"
        }
    }

    var symbol: String {
        switch self {
        case .clock: return "clock"
        case .system, .cpu: return "cpu"
        case .gpu: return "display"
        case .memory: return "memorychip"
        case .temperature: return "thermometer.medium"
        case .music: return "music.note.list"
        case .replay: return "film"
        case .recording: return "record.circle"
        case .script: return "terminal.fill"
        }
    }

    var hasAction: Bool { self == .replay || self == .script }

    var usesSystemMonitor: Bool {
        [.system, .cpu, .gpu, .memory, .temperature, .script].contains(self)
    }

    var defaultSize: DeckTileSize {
        switch self {
        case .system, .script: return .large
        case .cpu, .gpu, .memory, .temperature: return .standard
        default: return .wide
        }
    }
}

struct DeckPosition: Codable, Hashable {
    var row: Int
    var column: Int
}

enum DeckGridPlan {
    static func positions(for buttons: [DeckButton], columns: Int) -> [DeckPosition] {
        let columns = max(1, columns)
        var occupied: Set<DeckPosition> = []
        var positions = [DeckPosition?](repeating: nil, count: buttons.count)
        func span(_ index: Int) -> Int { min(columns, buttons[index].tileSize.columns) }
        func fits(_ position: DeckPosition, _ width: Int) -> Bool {
            (position.column..<(position.column + width)).allSatisfy {
                !occupied.contains(DeckPosition(row: position.row, column: $0))
            }
        }
        func place(_ index: Int, at position: DeckPosition) {
            positions[index] = position
            for column in position.column..<(position.column + span(index)) {
                occupied.insert(DeckPosition(row: position.row, column: column))
            }
        }
        for (index, button) in buttons.enumerated() {
            guard let saved = button.position else { continue }
            let position = DeckPosition(row: min(max(saved.row, 0), 192),
                                        column: min(max(saved.column, 0), columns - span(index)))
            if fits(position, span(index)) { place(index, at: position) }
        }
        var cursor = DeckPosition(row: 0, column: 0)
        for index in buttons.indices where positions[index] == nil {
            while cursor.column + span(index) > columns || !fits(cursor, span(index)) {
                if cursor.column + span(index) >= columns {
                    cursor = DeckPosition(row: cursor.row + 1, column: 0)
                } else {
                    cursor.column += 1
                }
            }
            place(index, at: cursor)
            cursor.column += span(index)
        }
        return positions.compactMap { $0 }
    }

    static func moving(_ buttons: [DeckButton], index: Int, to target: DeckPosition, columns: Int) -> [DeckButton] {
        guard buttons.indices.contains(index), columns > 0 else { return buttons }
        let current = positions(for: buttons, columns: columns)
        let width = min(columns, buttons[index].tileSize.columns)
        let destination = DeckPosition(row: min(max(target.row, 0), 192),
                                       column: min(max(target.column, 0), columns - width))
        guard current[index] != destination else { return buttons }
        let destinationColumns = destination.column..<(destination.column + width)
        let source = current[index]
        var result = buttons
        var usedSource = false
        for i in result.indices where i != index {
            let position = current[i]
            let span = min(columns, result[i].tileSize.columns)
            let overlaps = position.row == destination.row
                && destinationColumns.overlaps(position.column..<(position.column + span))
            if overlaps {
                // Swap when the origin has room. Further displaced tiles fill available cells.
                let origin = min(source.column, columns - span)
                let originColumns = origin..<(origin + span)
                let originBlocked = current.indices.contains { j in
                    guard j != index, j != i, current[j].row == source.row else { return false }
                    let start = current[j].column
                    return originColumns.overlaps(start..<(start + min(columns, buttons[j].tileSize.columns)))
                }
                let canSwap = !usedSource && !originBlocked
                    && (source.row != destination.row || !originColumns.overlaps(destinationColumns))
                result[i].position = canSwap ? DeckPosition(row: source.row, column: origin) : nil
                usedSource = usedSource || canSwap
            } else {
                result[i].position = position
            }
        }
        result[index].position = destination
        let settled = positions(for: result, columns: columns)
        for i in result.indices { result[i].position = settled[i] }
        return result
    }
}

enum MinecraftCommandBatch {
    static func commands(_ text: String) -> [String]? {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard (1...32).contains(lines.count) else { return nil }
        let commands = lines.map { $0.hasPrefix("/") ? $0 : "/" + $0 }
        guard commands.allSatisfy({ command in
            command.utf16.count <= 256 && command.count > 1
                && command.rangeOfCharacter(from: .controlCharacters) == nil
        }) else { return nil }
        return commands
    }

    static func isChatKey(_ value: String) -> Bool {
        value.utf8.count == 1 && "abcdefghijklmnopqrstuvwxyz0123456789".contains(value.lowercased())
    }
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
