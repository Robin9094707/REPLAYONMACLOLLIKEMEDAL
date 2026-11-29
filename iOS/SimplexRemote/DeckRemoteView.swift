import SwiftUI
import UIKit

struct RemoteDeckTile: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let color: String
    let enabled: Bool
    let server: Bool
    let run: String?
    let text: String?
    let running: Bool
    let failed: Bool
    let widget: String?
    let columns: Int
    let live: [String]
    let mediaEnabled: Bool

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, let title = json["title"] as? String else { return nil }
        self.id = id
        self.title = title
        symbol = json["symbol"] as? String ?? "bolt.fill"
        color = json["color"] as? String ?? "blue"
        enabled = json["enabled"] as? Bool == true
        server = json["server"] as? Bool == true
        run = json["run"] as? String
        text = json["text"] as? String
        running = json["running"] as? Bool == true
        failed = json["failed"] as? Bool == true
        widget = json["widget"] as? String
        columns = min(32, max(1, json["columns"] as? Int ?? 1))
        live = json["live"] as? [String] ?? []
        mediaEnabled = json["media"] as? Bool == true
    }

    var tint: Color {
        switch color {
        case "purple": return .purple
        case "green": return .mint
        case "orange": return .orange
        case "pink": return .pink
        case "gray": return .gray
        default: return .cyan
        }
    }
}

struct RemoteDeckState {
    let enabled: Bool
    let locked: Bool
    let token: String?
    var tiles: [RemoteDeckTile]

    init(json: [String: Any], previous: RemoteDeckState?) {
        enabled = json["enabled"] as? Bool == true
        locked = json["locked"] as? Bool == true
        token = json["token"] as? String
        tiles = enabled ? ((json["buttons"] as? [[String: Any]])?.compactMap(RemoteDeckTile.init(json:)) ?? previous?.tiles ?? []) : []
    }
}

@MainActor
struct DeckRemoteView: View {
    @EnvironmentObject private var store: MacStore
    @Environment(\.scenePhase) private var scenePhase
    let mac: PairedMac

    @State private var preview: RemoteSession?
    @State private var pending: [String: UUID] = [:]
    @State private var didWait = false
    @State private var editing: RemoteDeckDraft?
    @State private var removing: RemoteDeckTile?
    @AppStorage("deck.remote.batteryPlacement") private var batteryPlacement: BatteryPlacement = .footer

    private enum BatteryPlacement: String, CaseIterable, Identifiable {
        case footer, tile, hidden
        var id: Self { self }
        var title: String {
            switch self {
            case .footer: return "Unten anzeigen"
            case .tile: return "Als Kachel anzeigen"
            case .hidden: return "Ausblenden"
            }
        }
    }

    private var status: RemoteDeckState? { store.deckStates[mac.id] }
    private var online: Bool { store.isOnline(mac) && store.serverState(for: mac) == .connected }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                header
                Divider().overlay(.white.opacity(0.08))
                if online, let status, status.enabled {
                    if geometry.size.width >= 820, let preview {
                        HStack(spacing: 0) {
                            grid(status, width: geometry.size.width * 0.60)
                            Divider()
                            DeckPreview(session: preview, ready: reportReady).frame(width: geometry.size.width * 0.40)
                        }
                    } else {
                        if let preview { DeckPreview(session: preview, ready: reportReady).frame(height: min(260, geometry.size.height * 0.33)) }
                        grid(status, width: geometry.size.width)
                    }
                } else {
                    unavailable
                }
                if batteryPlacement == .footer || (batteryPlacement == .tile && (!online || status?.enabled != true)) {
                    DeckDeviceBattery(compact: true)
                        .padding(.horizontal, 22).padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [Color(red: 0.10, green: 0.14, blue: 0.21),
                                    Color(red: 0.045, green: 0.06, blue: 0.09)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        .sheet(item: $editing) { draft in
            RemoteDeckEditor(draft: draft, tiles: status?.tiles ?? []) { fields in
                store.sendDeckCommand("deckSave", fields: fields, to: mac)
            }
        }
        .confirmationDialog("Taste entfernen?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { tile in
            Button("„\(tile.title)“ entfernen", role: .destructive) {
                store.sendDeckCommand("deckRemove", fields: ["id": tile.id], to: mac)
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            closePreview()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: online) { _, connected in if !connected { closePreview() } }
        .onChange(of: scenePhase) { _, phase in if phase != .active { closePreview() } }
        .task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { didWait = true }
        }
        .task(id: store.deckPreviewRun) {
            guard let run = store.deckPreviewRun, online, scenePhase == .active else { return }
            if preview == nil { openPreview() }
            guard preview != nil else { return }
            // Stop the automatic preview shortly after completion, with a ceiling if the Mac disconnects.
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                if status?.tiles.contains(where: { $0.run == run && !$0.running }) == true {
                    try? await Task.sleep(for: .seconds(3))
                    break
                }
            }
            if !Task.isCancelled, store.deckPreviewRun == run {
                closePreview()
                store.deckPreviewRun = nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: 15) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.system(size: 26, weight: .semibold)).foregroundStyle(.cyan)
                .frame(width: 52, height: 52)
                .background(.cyan.opacity(0.14), in: RoundedRectangle(cornerRadius: 15))
            VStack(alignment: .leading, spacing: 3) {
                Text("Simplex Deck").font(.system(.title2, design: .rounded, weight: .bold))
                HStack(spacing: 6) {
                    Circle().fill(online ? .green : .gray).frame(width: 6, height: 6)
                    Text(mac.name).foregroundStyle(.secondary).font(.subheadline).lineLimit(1)
                }
            }
            Spacer()
            Menu {
                Picker("Akkuanzeige", selection: $batteryPlacement) {
                    ForEach(BatteryPlacement.allCases) { placement in Text(placement.title).tag(placement) }
                }
            } label: {
                Image(systemName: "battery.75percent").frame(width: 44, height: 48)
            }
            .accessibilityLabel("Akkuanzeige konfigurieren")
            Button { editing = RemoteDeckDraft() } label: {
                Image(systemName: "plus").font(.title3.weight(.semibold)).frame(width: 48, height: 48)
            }
            .glass(in: Circle(), tint: .cyan, interactive: true)
            .accessibilityLabel("Taste hinzufügen")
            .disabled(!online || status?.enabled != true || status?.locked == true || (status?.tiles.count ?? 0) >= 96)
            Button {
                store.deckPreviewRun = nil
                if preview == nil { openPreview() } else { closePreview() }
            } label: {
                Image(systemName: preview == nil ? "macwindow" : "macwindow.badge.plus")
                    .frame(width: 48, height: 48)
            }
            .glass(in: Circle(), interactive: true)
            .accessibilityLabel(preview == nil ? "Mac-Bildschirm zeigen" : "Mac-Bildschirm ausblenden")
            .disabled(!online || status?.enabled != true || status?.locked == true)
            Button {
                closePreview()
                store.closeDeck()
            } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 48, height: 48)
            }
            .glass(in: Circle(), interactive: true)
            .accessibilityLabel("Deck schließen")
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func grid(_ status: RemoteDeckState, width: CGFloat) -> some View {
        let gap: CGFloat = 13
        let columns = max(1, Int((max(width - 44, 1) + gap) / (136 + gap)))
        let cell = max(1, (width - 44 - CGFloat(columns - 1) * gap) / CGFloat(columns))
        let rows = tileRows(status.tiles, columns: columns, showBattery: batteryPlacement == .tile)
        return ScrollView {
            if status.locked {
                Label("Der Mac ist gesperrt. Serverstatus bleibt verfügbar.", systemImage: "lock")
                    .font(.footnote).foregroundStyle(.orange).padding(.top)
            }
            if status.tiles.isEmpty && batteryPlacement != .tile {
                ContentUnavailableView("Keine Tasten", systemImage: "square.grid.3x3",
                                       description: Text("Tippe oben auf +, um eine Taste anzulegen."))
            } else {
                LazyVStack(alignment: .leading, spacing: gap) {
                    ForEach(rows.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: gap) {
                            if index == 0 && batteryPlacement == .tile {
                                DeckDeviceBattery(compact: false).frame(width: cell)
                            }
                            ForEach(rows[index]) { tile in
                                let span = CGFloat(min(columns, tile.columns))
                                tileControl(tile, status: status)
                                    .frame(width: span * cell + (span - 1) * gap)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(22)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func tileRows(_ tiles: [RemoteDeckTile], columns: Int, showBattery: Bool) -> [[RemoteDeckTile]] {
        var rows: [[RemoteDeckTile]] = showBattery ? [[]] : []
        var remaining = showBattery ? columns - 1 : 0
        for tile in tiles {
            let span = min(tile.columns, columns)
            if remaining < span {
                rows.append([])
                remaining = columns
            }
            rows[rows.count - 1].append(tile)
            remaining -= span
        }
        return rows
    }

    private func tileControl(_ tile: RemoteDeckTile, status: RemoteDeckState) -> some View {
        Group {
            if tile.widget == "music" || tile.widget == "live" || tile.widget == "sidecar" {
                tileLabel(tile)
            } else if tile.enabled && (!status.locked || tile.server) {
                Button { run(tile) } label: { tileLabel(tile) }
                    .buttonStyle(DeckPressStyle())
                    .disabled(tile.running || pending[tile.id] != nil)
            } else {
                tileLabel(tile).opacity(0.55)
                    .accessibilityHint("Diese Taste ist am Mac verfügbar")
            }
        }
        .contextMenu {
            if !status.locked {
                let index = status.tiles.firstIndex { $0.id == tile.id }
                Button("Bearbeiten", systemImage: "pencil") { editing = RemoteDeckDraft(tile: tile) }
                Button("Nach vorne", systemImage: "arrow.left") { move(tile, by: -1) }.disabled(index == 0)
                Button("Nach hinten", systemImage: "arrow.right") { move(tile, by: 1) }
                    .disabled(index == status.tiles.count - 1)
                Button("Entfernen", systemImage: "trash", role: .destructive) { removing = tile }
                    .disabled(tile.running)
            }
        }
    }

    private func tileLabel(_ tile: RemoteDeckTile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: tile.symbol)
                    .font(.title2.weight(.semibold)).foregroundStyle(tile.tint)
                Spacer()
                if tile.running || pending[tile.id] != nil {
                    ProgressView().controlSize(.small)
                } else if tile.server {
                    Circle().fill(tile.text?.hasSuffix(" online") == true ? Color.green : .gray)
                        .frame(width: 7, height: 7)
                } else if !tile.enabled && tile.widget == nil {
                    Image(systemName: "lock").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(tile.title).font(.headline).multilineTextAlignment(.leading).lineLimit(2)
            if let text = tile.text {
                Text(text)
                    .font(.system(tile.server ? .subheadline : .caption, design: .monospaced, weight: .medium))
                    .foregroundStyle(tile.failed ? Color.orange : .secondary).lineLimit(2)
            }
            ForEach(Array(tile.live.enumerated()), id: \.offset) { _, text in
                Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if tile.mediaEnabled {
                HStack(spacing: 5) {
                    mediaButton("Zurück", symbol: "backward.end.fill", command: "previous", tile: tile)
                    mediaButton("Wiedergabe / Pause", symbol: "playpause.fill", command: "playPause", tile: tile)
                    mediaButton("Weiter", symbol: "forward.end.fill", command: "next", tile: tile)
                }
                .disabled(status?.locked != false)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 17)
                .fill(LinearGradient(colors: [tile.tint.opacity(0.21), .white.opacity(0.035)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(tile.tint.opacity(0.34)) }
        .contentShape(RoundedRectangle(cornerRadius: 17))
        .accessibilityElement(children: tile.mediaEnabled ? .contain : .combine)
    }

    private var unavailable: some View {
        Group {
            if !online {
                ContentUnavailableView("Mac nicht erreichbar", systemImage: "wifi.slash",
                                       description: Text("Das Deck verbindet sich automatisch, sobald dein Mac wieder online ist."))
            } else if status?.enabled == false {
                ContentUnavailableView("Deck ist am Mac deaktiviert", systemImage: "lock",
                                       description: Text("Aktiviere das iPad-Deck und die Fernsteuerung in Simplex Suite auf dem Mac."))
            } else if didWait {
                ContentUnavailableView("Warte auf das Deck", systemImage: "square.grid.3x3",
                                       description: Text("Prüfe, ob die aktuelle Simplex Suite auf deinem Mac läuft."))
            } else {
                ProgressView("Deck wird geladen …").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func mediaButton(_ title: String, symbol: String, command: String, tile: RemoteDeckTile) -> some View {
        Button {
            store.sendDeckCommand("deckRun", fields: ["id": tile.id, "media": command], to: mac)
        } label: {
            Image(systemName: symbol).font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(tile.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private func run(_ tile: RemoteDeckTile) {
        guard store.sendDeckCommand("deckRun", fields: ["id": tile.id], to: mac) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let event = UUID()
        pending[tile.id] = event
        Task {
            try? await Task.sleep(for: .milliseconds(750))
            if pending[tile.id] == event { pending[tile.id] = nil }
        }
    }

    private func move(_ tile: RemoteDeckTile, by offset: Int) {
        store.sendDeckCommand("deckMove", fields: ["id": tile.id, "offset": offset], to: mac)
    }

    private func reportReady() {
        if let run = store.deckPreviewRun { store.previewReady(for: run, on: mac) }
    }

    private func openPreview() {
        guard store.videoHandler == nil, status?.locked != true else { return }
        let session = RemoteSession(mac: mac, store: store, mode: .mirror, quality: .balanced)
        session.autoClipboard = false
        preview = session
        session.start()
    }

    private func closePreview() {
        guard let session = preview else { return }
        session.stop(sendStop: online)
        preview = nil
        if store.deckMac?.id == mac.id { UIApplication.shared.isIdleTimerDisabled = true }
    }
}

private struct DeckPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

@MainActor
private struct DeckPreview: View {
    @ObservedObject var session: RemoteSession
    let ready: () -> Void

    var body: some View {
        ZStack {
            Color.black
            RemoteSurface(session: session).allowsHitTesting(false)
            if session.connecting {
                ProgressView("Mac-Bildschirm wird geladen …").padding().glassCard()
            }
        }
        .clipped()
        .accessibilityLabel("Live-Vorschau des Mac-Bildschirms")
        .onChange(of: session.connecting, initial: true) { _, connecting in
            if !connecting { ready() }
        }
    }
}

private struct RemoteDeckDraft: Identifiable {
    enum Preset: String, CaseIterable, Identifiable {
        case server, prism, link, clip, screenshot, pause, copy

        var id: Self { self }
        var title: String {
            switch self {
            case .server: return "Simplex SMP · Spielerstatus"
            case .prism: return "Prism-Instanz starten"
            case .link: return "Webseite öffnen"
            case .clip: return "Replay speichern"
            case .screenshot: return "Screenshot"
            case .pause: return "Clipping umschalten"
            case .copy: return "Vorhandene Taste kopieren"
            }
        }
    }

    let id = UUID()
    var tileID: String?
    var title = "Simplex SMP"
    var symbol = "person.2.fill"
    var color = "green"
    var preset: Preset = .server
    var value = ""

    init() {}

    init(tile: RemoteDeckTile) {
        tileID = tile.id
        title = tile.title
        symbol = tile.symbol
        color = tile.color
    }

    var valid: Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if tileID != nil { return true }
        let input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.utf8.count <= 2048 else { return false }
        switch preset {
        case .prism:
            return !input.isEmpty && !input.hasPrefix("-") && !input.contains("/") && !input.contains("\\")
                && input.rangeOfCharacter(from: .controlCharacters) == nil
        case .link:
            guard let url = URL(string: input), let scheme = url.scheme?.lowercased() else { return false }
            return ["http", "https"].contains(scheme) && url.host != nil
        case .copy: return UUID(uuidString: input) != nil
        case .server, .clip, .screenshot, .pause: return true
        }
    }

    var fields: [String: Any] {
        var data: [String: Any] = ["title": title, "symbol": symbol, "color": color,
                                    "preset": preset.rawValue, "value": value.trimmingCharacters(in: .whitespacesAndNewlines)]
        data["id"] = tileID
        return data
    }

    mutating func pick(_ preset: Preset) {
        value = ""
        switch preset {
        case .server: title = "Simplex SMP"; symbol = "person.2.fill"; color = "green"
        case .prism: title = "Minecraft starten"; symbol = "gamecontroller.fill"; color = "green"
        case .link: title = "Webseite öffnen"; symbol = "link"; color = "blue"
        case .clip: title = "Replay speichern"; symbol = "film.fill"; color = "purple"
        case .screenshot: title = "Screenshot"; symbol = "camera.fill"; color = "blue"
        case .pause: title = "Clipping umschalten"; symbol = "timer"; color = "orange"
        case .copy: title = ""; symbol = "square.stack.fill"; color = "purple"
        }
    }
}

private struct RemoteDeckEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RemoteDeckDraft
    @State private var sendFailed = false
    let tiles: [RemoteDeckTile]
    let save: ([String: Any]) -> Bool

    private let symbols = [
        "bolt.fill", "play.fill", "gamecontroller.fill", "person.2.fill", "terminal.fill",
        "app.fill", "link", "film.fill", "camera.fill", "music.note", "folder.fill",
        "headphones", "mic.fill", "timer", "sparkles", "house.fill", "globe", "square.stack.fill"
    ]
    private let colors = ["blue", "purple", "green", "orange", "pink", "gray"]
    private let colorNames = ["blue": "Blau", "purple": "Violett", "green": "Grün",
                              "orange": "Orange", "pink": "Pink", "gray": "Grau"]

    init(draft: RemoteDeckDraft, tiles: [RemoteDeckTile], save: @escaping ([String: Any]) -> Bool) {
        _draft = State(initialValue: draft)
        self.tiles = tiles
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                if draft.tileID == nil {
                    Section {
                        Picker("Funktion", selection: $draft.preset) {
                            ForEach(RemoteDeckDraft.Preset.allCases) { preset in
                                Text(preset.title).tag(preset)
                            }
                        }
                        .onChange(of: draft.preset) { _, preset in draft.pick(preset) }
                        presetInput
                    } footer: {
                        Text("Eigene Skripte und mehrstufige Makros richtest du am Mac ein. Hier kannst du sie als vorhandene Taste übernehmen.")
                    }
                }
                Section("Aussehen") {
                    TextField("Tastenname", text: $draft.title)
                    Picker("Symbol", selection: $draft.symbol) {
                        ForEach(symbols, id: \.self) { symbol in Label(symbol, systemImage: symbol).tag(symbol) }
                    }
                    Picker("Farbe", selection: $draft.color) {
                        ForEach(colors, id: \.self) { color in Text(colorNames[color] ?? color).tag(color) }
                    }
                }
            }
            .navigationTitle(draft.tileID == nil ? "Taste hinzufügen" : "Taste bearbeiten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        if save(draft.fields) { dismiss() } else { sendFailed = true }
                    }.disabled(!draft.valid)
                }
            }
            .alert("Mac nicht erreichbar", isPresented: $sendFailed) { Button("OK", role: .cancel) {} }
        }
    }

    @ViewBuilder
    private var presetInput: some View {
        switch draft.preset {
        case .prism:
            TextField("Ordnername der Prism-Instanz", text: $draft.value)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        case .link:
            TextField("https://", text: $draft.value)
                .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        case .copy:
            Picker("Vorlage", selection: $draft.value) {
                Text("Auswählen").tag("")
                ForEach(tiles) { tile in Label(tile.title, systemImage: tile.symbol).tag(tile.id) }
            }
            .onChange(of: draft.value) { _, id in
                guard let tile = tiles.first(where: { $0.id == id }) else { return }
                draft.title = tile.title + " (Kopie)"
                draft.symbol = tile.symbol
                draft.color = tile.color
            }
        case .server, .clip, .screenshot, .pause: EmptyView()
        }
    }
}

@MainActor
private struct DeckDeviceBattery: View {
    let compact: Bool
    @State private var display = "Akku nicht verfügbar"
    @State private var symbol = "battery.0percent"
    @State private var tint = Color.secondary

    var body: some View {
        Label(display, systemImage: symbol)
            .font(compact ? .caption.weight(.semibold) : .headline)
            .foregroundStyle(tint)
            .padding(compact ? 8 : 15)
            .frame(maxWidth: compact ? nil : .infinity, minHeight: compact ? nil : 112, alignment: .leading)
            .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: compact ? 8 : 17))
            .onAppear { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in refresh() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        guard device.batteryLevel >= 0 else {
            display = "Akku nicht verfügbar"
            symbol = "battery.0percent"
            tint = .secondary
            return
        }
        let percent = Int((device.batteryLevel * 100).rounded())
        let charging = device.batteryState == .charging
        let full = device.batteryState == .full
        let detail = charging ? " · Lädt" : (full ? " · Voll" : "")
        display = "\(percent) %\(detail)"
        let levelSymbol = switch percent {
        case 0...5: "battery.0percent"
        case 6...25: "battery.25percent"
        case 26...50: "battery.50percent"
        case 51...75: "battery.75percent"
        default: "battery.100percent"
        }
        symbol = charging ? "battery.100percent.bolt" : levelSymbol
        tint = charging || full ? .mint : (percent <= 20 ? .orange : .cyan)
    }
}
