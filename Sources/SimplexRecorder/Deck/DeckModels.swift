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
    case app, link, prism, script, shell, shortcut, minecraft, wait, clip, screenshot, pause, shutdown, restart, logout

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
        case .shutdown: return "Mac ausschalten"
        case .restart: return "Mac neu starten"
        case .logout: return "Am Mac abmelden"
        }
    }

    static let powerActions: [Self] = [.shutdown, .restart, .logout]

    var isPowerAction: Bool { Self.powerActions.contains(self) }

    var powerSymbol: String {
        switch self {
        case .restart: return "arrow.clockwise"
        case .logout: return "rectangle.portrait.and.arrow.right"
        default: return "power"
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
        case .clip, .screenshot, .pause, .shutdown, .restart, .logout: return true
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
    var minecraftOpeningKey: MinecraftDeckKey?
    var minecraftSubmitKey: MinecraftDeckKey?
    var minecraftChatDelay: Double?

    var input: String {
        action == .link ? DeckLink.normalized(value) : value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var customMinecraftChatKey: MinecraftDeckKey? {
        get { minecraftOpeningKey ?? minecraftChatKey.map { MinecraftDeckKey(name: $0) } }
        set {
            minecraftOpeningKey = newValue
            minecraftChatKey = nil
        }
    }

    func minecraftControls(defaults: MinecraftDeckControls) -> MinecraftDeckControls {
        MinecraftDeckControls(
            chatKey: customMinecraftChatKey ?? defaults.chatKey,
            submitKey: minecraftSubmitKey ?? defaults.submitKey,
            chatDelay: minecraftChatDelay ?? defaults.chatDelay,
            interval: minecraftInterval ?? defaults.interval
        )
    }

    mutating func resetMinecraftControls() {
        customMinecraftChatKey = nil
        minecraftSubmitKey = nil
        minecraftChatDelay = nil
        minecraftInterval = nil
    }

    var hasCustomMinecraftControls: Bool {
        customMinecraftChatKey != nil || minecraftSubmitKey != nil || minecraftChatDelay != nil || minecraftInterval != nil
    }

    mutating func updateMinecraftControls(_ new: MinecraftDeckControls, defaults: MinecraftDeckControls) {
        let previous = minecraftControls(defaults: defaults)
        if new.chatKey != previous.chatKey { customMinecraftChatKey = new.chatKey }
        if new.submitKey != previous.submitKey { minecraftSubmitKey = new.submitKey }
        if new.chatDelay != previous.chatDelay { minecraftChatDelay = new.chatDelay }
        if new.interval != previous.interval { minecraftInterval = new.interval }
    }
}

struct DeckButton: Codable, Identifiable {
    static let symbols = [
        "bolt.fill", "play.fill", "gamecontroller.fill", "person.2.fill", "terminal.fill",
        "app.fill", "link", "film.fill", "camera.fill", "music.note", "folder.fill",
        "headphones", "mic.fill", "timer", "sparkles", "house.fill", "globe", "square.stack.fill",
        "clock", "cpu", "film", "record.circle", "music.note.list", "memorychip",
        "display", "thermometer.medium", "photo", "rectangle.grid.2x2.fill", "ipad.landscape",
        "power", "arrow.clockwise", "rectangle.portrait.and.arrow.right"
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
    var pressSound: DeckMediaFile?
    var liveSections: [DeckLiveSection]?

    var tileSize: DeckTileSize { size ?? .standard }
    var serverHost: String { host.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isArtworkOnly: Bool { decorative == true && widget == nil && !serverStatus }
    var isSingleLink: Bool { widget == nil && !serverStatus && steps.count == 1 && steps.first?.action == .link }
    var containsPowerAction: Bool { steps.contains { $0.action.isPowerAction } }
    var remoteAllowed: Bool {
        !isArtworkOnly && !containsPowerAction && (allowRemoteScripts || !steps.contains { $0.action.requiresRemoteApproval })
    }
    var displayedLiveSections: [DeckLiveSection] { liveSections ?? DeckLiveSection.allCases }
    var valid: Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if serverStatus {
            return (1...65535).contains(port) && !serverHost.isEmpty && serverHost.utf8.count <= 255
                && serverHost.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
                && !serverHost.contains("/") && !serverHost.contains("@")
        }
        if widget == .script { return scriptWidget?.valid == true }
        if widget == .live { return !displayedLiveSections.isEmpty }
        if widget != nil { return true }
        if isArtworkOnly { return mark == .image && artwork != nil && steps.isEmpty }
        if containsPowerAction && steps.count != 1 { return false }
        return !steps.isEmpty && steps.allSatisfy { step in
            guard step.action.isValid(step.input) else { return false }
            if step.action == .minecraft {
                return step.minecraftControls(defaults: .init()).valid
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
    var minecraftControls: MinecraftDeckControls?
    var toolbarMode: DeckToolbarMode?
    var gridSpacing: DeckGridSpacing?
    var musicMetadata: Bool?
    var animatedBackgrounds: [String: Bool]?
    var backgroundVideo: DeckMediaFile?

    var minecraftDefaults: MinecraftDeckControls {
        if let minecraftControls, minecraftControls.valid { return minecraftControls }
        return MinecraftDeckControls()
    }
}

enum DeckTileSize: String, Codable, CaseIterable, Identifiable {
    case small, standard, wide, large, triple, quadruple, fullRow
    var id: Self { self }

    var title: String {
        switch self {
        case .small: return "Klein"
        case .standard: return "Normal"
        case .wide: return "Breit"
        case .large: return "Groß"
        case .triple: return "3 Spalten"
        case .quadruple: return "4 Spalten"
        case .fullRow: return "Ganze Zeile"
        }
    }

    var columns: Int {
        switch self {
        case .small, .standard: return 1
        case .wide, .large: return 2
        case .triple: return 3
        case .quadruple: return 4
        case .fullRow: return .max
        }
    }
    var height: Double {
        switch self {
        case .small: return 98
        case .standard, .wide: return 134
        case .large, .triple, .quadruple, .fullRow: return 194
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
    case clock, system, cpu, gpu, memory, temperature, music, replay, recording, script, live, sidecar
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
        case .live: return "Live-Übersicht"
        case .sidecar: return "Sidecar-Status"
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
        case .live: return "rectangle.grid.2x2.fill"
        case .sidecar: return "ipad.landscape"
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
        case .live: return .quadruple
        case .cpu, .gpu, .memory, .temperature: return .standard
        default: return .wide
        }
    }
}

struct DeckMediaFile: Codable, Equatable {
    let id: UUID
    let name: String
}

enum DeckLiveSection: String, Codable, CaseIterable, Identifiable {
    case music, network, notifications, sidecar, clock

    var id: Self { self }

    var title: String {
        switch self {
        case .music: return "Musik am Mac"
        case .network: return "Mac-Netzwerk"
        case .notifications: return "Simplex-Mitteilungen"
        case .sidecar: return "Sidecar-Status"
        case .clock: return "Uhrzeit"
        }
    }
}

struct DeckPosition: Codable, Hashable {
    var row: Int
    var column: Int
}

enum DeckGridPlan {
    static let lastPlacementRow = 192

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
            let position = DeckPosition(row: min(max(saved.row, 0), lastPlacementRow),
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
        let destination = DeckPosition(row: min(max(target.row, 0), lastPlacementRow),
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

/// One geometry model for rendering, hit testing and drop placement.
struct DeckGridGeometry: Equatable {
    struct Tile: Equatable {
        let index: Int
        let id: UUID
        let position: DeckPosition
        let span: Int
        let frame: CGRect
    }

    let columns: Int
    let width: CGFloat
    let spacing: CGFloat
    let cellWidth: CGFloat
    let rowHeights: [CGFloat]
    let rowOffsets: [CGFloat]
    let rows: [[Tile]]

    var stride: CGFloat { cellWidth + spacing }
    var height: CGFloat { max(0, rowOffsets.last.map { $0 - spacing } ?? 0) }

    init(buttons: [DeckButton], columns: Int, width: CGFloat, spacing: CGFloat,
         tileHeights: [CGFloat], emptyRowHeight: CGFloat, editing: Bool) {
        self.columns = columns
        self.width = width
        self.spacing = spacing
        let cellWidth = (width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        self.cellWidth = cellWidth
        let stride = cellWidth + spacing
        let positions = DeckGridPlan.positions(for: buttons, columns: columns)
        let lastRow = positions.map(\.row).max() ?? 0
        let extraRows = editing ? min(2, max(0, DeckGridPlan.lastPlacementRow - lastRow)) : 0
        let indices = Dictionary(grouping: buttons.indices) { positions[$0].row }
        let heights = (0...(lastRow + extraRows)).map { row in
            indices[row]?.map { tileHeights[$0] }.max() ?? emptyRowHeight
        }
        let offsets = heights.reduce(into: [CGFloat(0)]) { offsets, height in
            offsets.append(offsets[offsets.count - 1] + height + spacing)
        }
        rowHeights = heights
        rowOffsets = offsets
        rows = heights.indices.map { row in
            (indices[row] ?? []).map { index in
                let position = positions[index]
                let span = min(columns, buttons[index].tileSize.columns)
                return Tile(index: index, id: buttons[index].id, position: position, span: span,
                            frame: CGRect(x: CGFloat(position.column) * stride, y: offsets[row],
                                          width: CGFloat(span) * stride - spacing, height: tileHeights[index]))
            }
        }
    }

    func tile(at point: CGPoint) -> Tile? {
        row(at: point.y).flatMap { row in rows[row].first { $0.frame.contains(point) } }
    }

    func destination(at point: CGPoint, for tile: Tile, grabbedColumn: Int) -> DeckPosition? {
        guard point.x >= 0, point.x < width, let row = row(at: point.y), row <= DeckGridPlan.lastPlacementRow else { return nil }
        let column = min(max(Int(point.x / stride) - grabbedColumn, 0), columns - tile.span)
        return DeckPosition(row: row, column: column)
    }

    func targetFrame(for position: DeckPosition, tile: Tile) -> CGRect {
        CGRect(x: CGFloat(position.column) * stride, y: rowOffsets[position.row],
               width: tile.frame.width, height: min(tile.frame.height, rowHeights[position.row]))
    }

    private func row(at y: CGFloat) -> Int? {
        guard y >= 0, y < height else { return nil }
        var low = 0
        var high = rowHeights.count
        while low + 1 < high {
            let middle = (low + high) / 2
            if rowOffsets[middle] - spacing / 2 <= y { low = middle } else { high = middle }
        }
        return low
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

}

struct MinecraftDeckKey: Codable, Equatable {
    var name: String
    var code: UInt16?

    static let namedKeys = Array("abcdefghijklmnopqrstuvwxyz0123456789").map(String.init)
        + ["return", "enter", "tab", "space", "backspace", "delete", "left", "right", "up", "down",
           "home", "end", "pageup", "pagedown", "minus", "equal", "comma", "period", "slash"]
        + (1...12).map { "f\($0)" }

    var valid: Bool {
        if let code {
            return code <= 127 && !name.isEmpty && name.count <= 24
                && name.rangeOfCharacter(from: .controlCharacters) == nil
        }
        return Self.namedKeys.contains(name.lowercased())
    }

    var title: String {
        switch name.lowercased() {
        case "space": return "Leertaste"
        case "return": return "Return"
        case "enter": return "Enter (Ziffernblock)"
        case "tab": return "Tab"
        case "backspace": return "⌫"
        case "delete": return "⌦"
        case "left": return "←"
        case "right": return "→"
        case "up": return "↑"
        case "down": return "↓"
        case "home": return "Pos1"
        case "end": return "Ende"
        case "pageup": return "Bild ↑"
        case "pagedown": return "Bild ↓"
        case "minus": return "−"
        case "equal": return "="
        case "comma": return ","
        case "period": return "."
        case "slash": return "/"
        default: return name.uppercased()
        }
    }
}

struct MinecraftDeckControls: Codable, Equatable {
    var chatKey = MinecraftDeckKey(name: "t")
    var submitKey = MinecraftDeckKey(name: "return")
    var chatDelay = 0.15
    var interval = 0.5

    static let chatDelays: [Double] = [0.15, 0.25, 0.4, 0.65, 1, 1.5]
    static let intervals: [Double] = [0.25, 0.5, 1, 2, 4]

    var valid: Bool {
        chatKey.valid && submitKey.valid && (0.10...2).contains(chatDelay) && (0.25...4).contains(interval)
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
