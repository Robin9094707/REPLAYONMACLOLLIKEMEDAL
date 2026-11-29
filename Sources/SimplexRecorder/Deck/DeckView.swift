import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
struct DeckView: View {
    @ObservedObject private var deck = DeckController.shared
    @ObservedObject private var sidecar = DeckSidecar.shared
    @State private var editing: DeckButton?
    @State private var editMode = false
    @State private var showSettings = false
    @State private var dropTarget: UUID?
    private let gridPadding: CGFloat = 24
    private let spacing: CGFloat = 12
    private var density: DeckTileDensity { deck.configuration.tileDensity ?? .comfortable }

    private var densityBinding: Binding<DeckTileDensity> {
        Binding(get: { density }, set: { deck.configuration.tileDensity = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(.white.opacity(0.06))
            if editMode {
                Label("Tasten antippen zum Bearbeiten oder ziehen, um sie neu anzuordnen.", systemImage: "hand.draw")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, gridPadding).padding(.top, 12)
            }
            grid
        }
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [Color(red: 0.075, green: 0.10, blue: 0.15),
                                    Color(red: 0.025, green: 0.044, blue: 0.073)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .overlay(alignment: .topLeading) {
                    RadialGradient(colors: [.cyan.opacity(0.13), .clear], center: .topLeading, startRadius: 30, endRadius: 540)
                }
                .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .frame(minWidth: 430, minHeight: 280)
        .onAppear { deck.setVisible(true) }
        .onDisappear { deck.setVisible(false) }
        .sheet(item: $editing) { button in DeckButtonEditor(button: button) }
        .sheet(isPresented: $showSettings) {
            VStack(alignment: .trailing) {
                DeckSettingsView().frame(width: 530, height: 470)
                Button("Fertig") { showSettings = false }.keyboardShortcut(.defaultAction)
            }.padding(20)
        }
        .alert("Makro auf dem iPad anzeigen?", isPresented: Binding(
            get: { deck.shareRequest != nil },
            set: { if !$0 { deck.dismissShareRequest() } }
        ), presenting: deck.shareRequest) { button in
            Button("Am Mac starten") { deck.resolveSharing(button, share: false) }
            Button("Starten & teilen") { deck.resolveSharing(button, share: true) }
            Button("Abbrechen", role: .cancel) { deck.dismissShareRequest() }
        } message: { button in
            Text("„\(button.title)“ wird auf dem Mac ausgeführt. Das iPad zeigt den Fortschritt.")
        }
    }

    private var grid: some View {
        GeometryReader { geometry in
            ScrollView {
                if deck.configuration.buttons.isEmpty {
                    ContentUnavailableView("Keine Tasten", systemImage: "square.grid.3x3",
                                           description: Text("Über „Hinzufügen“ legst du Tasten und Widgets an."))
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    let buttons = deck.configuration.buttons
                    let width = max(geometry.size.width - gridPadding * 2, 1)
                    let columns = max(1, Int((width + spacing) / (CGFloat(density.columnWidth) + spacing)))
                    let cellWidth = (width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
                    let rows = DeckGridPlan.rows(spans: buttons.map { $0.tileSize.columns }, columns: columns)
                    LazyVStack(alignment: .leading, spacing: spacing) {
                        ForEach(rows, id: \.self) { row in
                            HStack(alignment: .top, spacing: spacing) {
                                ForEach(row.map { buttons[$0] }) { button in
                                    let span = min(columns, button.tileSize.columns)
                                    tile(button)
                                        .frame(width: cellWidth * CGFloat(span) + CGFloat(span - 1) * spacing)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(gridPadding)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.system(size: 21, weight: .semibold)).foregroundStyle(.cyan)
                .frame(width: 44, height: 44)
                .background(.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                Text("Simplex Deck").font(.system(.title2, design: .rounded, weight: .bold)).lineLimit(1)
                if !sidecar.deviceName.isEmpty {
                    Text(sidecar.status)
                        .font(.caption)
                        .foregroundStyle(sidecar.status.hasPrefix("Sidecar ·") ? Color.mint : .secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            Menu {
                Picker("Rastergröße", selection: densityBinding) {
                    ForEach(DeckTileDensity.allCases) { value in Text(value.title).tag(value) }
                }
            } label: {
                Label("Rastergröße", systemImage: "square.grid.2x2").labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden).fixedSize()
            .help("Alle Tasten größer oder kleiner machen")
            Button { showSettings = true } label: {
                Label("Deck-Einstellungen", systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
            }
            .help("Deck-Einstellungen")
            Toggle("Bearbeiten", isOn: $editMode).toggleStyle(.button)
            Menu {
                Button("Taste / Makro", systemImage: "bolt.fill") { editing = DeckButton() }
                Button("Minecraft-Spielerstatus", systemImage: "person.2.fill") {
                    editing = DeckButton(title: "Simplex SMP", symbol: "person.2.fill", color: .green,
                                         serverStatus: true, steps: [], size: .wide)
                }
                Divider()
                ForEach(DeckWidget.allCases) { widget in
                    Button(widget.title, systemImage: widget.symbol) { addWidget(widget) }
                }
            } label: {
                Label("Hinzufügen", systemImage: "plus")
            }
            .fixedSize()
            .disabled(deck.configuration.buttons.count >= DeckController.buttonLimit)
        }
        .padding(.horizontal, gridPadding)
        .padding(.vertical, 14)
    }

    private func addWidget(_ widget: DeckWidget) {
        editing = DeckButton(title: widget.title, symbol: widget.symbol, color: widget == .recording ? .pink : .blue,
                             steps: [], size: widget == .system ? .large : .wide, widget: widget)
    }

    @ViewBuilder
    private func tile(_ button: DeckButton) -> some View {
        if editMode {
            tileControl(button)
                .draggable(button.id.uuidString)
                .dropDestination(for: String.self) { items, _ in
                    guard let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
                    return deck.move(id, to: button.id)
                } isTargeted: { targeted in
                    if targeted { dropTarget = button.id }
                    else if dropTarget == button.id { dropTarget = nil }
                }
        } else {
            tileControl(button)
        }
    }

    private func tileControl(_ button: DeckButton) -> some View {
        let run = deck.runs[button.id]
        let editable = editMode || button.widget?.hasAction != false
        return Group {
            if editable {
                Button {
                    if editMode { editing = button } else { deck.activate(button) }
                } label: {
                    tileLabel(button, run: run)
                }
                .buttonStyle(DeckTilePressStyle())
                .disabled(!editMode && run?.running == true)
            } else {
                tileLabel(button, run: run)
            }
        }
        .contextMenu {
            Button("Bearbeiten", systemImage: "pencil") { editing = button }
            Menu("Größe") {
                ForEach(DeckTileSize.allCases) { size in
                    Button(size.title) {
                        var changed = button
                        changed.size = size
                        deck.save(changed)
                    }
                }
            }
            Button("Nach vorne", systemImage: "arrow.left") { deck.move(button.id, by: -1) }
            Button("Nach hinten", systemImage: "arrow.right") { deck.move(button.id, by: 1) }
            Button("Duplizieren", systemImage: "plus.square.on.square") {
                var copy = button
                copy.id = UUID()
                editing = copy
            }.disabled(deck.configuration.buttons.count >= DeckController.buttonLimit)
        }
    }

    private func tileLabel(_ button: DeckButton, run: DeckController.Run?) -> some View {
        let tint = button.color.tint
        let reading = deck.reading(for: button)
        let roomy = button.tileSize == .large || (button.tileSize == .wide && density != .compact)
        let scaledHeight = button.tileSize.height * density.scale
        let height = button.widget != nil ? max(scaledHeight, 123) : max(scaledHeight, 83)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: button.symbol)
                    .font(.system(size: button.tileSize == .small ? 15 : 19, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 26, alignment: .leading)
                Spacer()
                if editMode {
                    Image(systemName: dropTarget == button.id ? "arrow.down.to.line" : "line.3.horizontal")
                        .foregroundStyle(dropTarget == button.id ? tint : .secondary)
                } else if run?.running == true {
                    ProgressView().controlSize(.small)
                } else if button.serverStatus {
                    Circle().fill(reading?.players == nil ? Color.gray : .green).frame(width: 7, height: 7)
                }
            }
            Text(button.title)
                .font(.system(button.tileSize == .small ? .subheadline : .headline, design: .rounded, weight: .semibold))
                .lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let widget = button.widget {
                DeckWidgetView(kind: widget, roomy: roomy, tint: tint)
            } else if button.serverStatus {
                if let count = reading?.players {
                    Text("\(count.online)/\(count.max)")
                        .font(.system(roomy ? .largeTitle : .title2, design: .rounded, weight: .bold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    if roomy { Text("Spieler online").font(.caption).foregroundStyle(.secondary) }
                } else {
                    Text(reading?.text ?? "Status wird geladen …")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            } else if let run {
                Text(run.text).font(.caption).foregroundStyle(run.failed ? Color.orange : .secondary).lineLimit(2)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 15)
                .fill(LinearGradient(colors: [tint.opacity(0.21), .white.opacity(0.035)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(tint.opacity(dropTarget == button.id ? 0.9 : 0.28)) }
        .contentShape(RoundedRectangle(cornerRadius: 15))
    }
}

private struct DeckTilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

@MainActor
struct DeckSettingsView: View {
    @ObservedObject private var deck = DeckController.shared
    @ObservedObject private var sidecar = DeckSidecar.shared

    var body: some View {
        Form {
            Section("Apple Sidecar") {
                HStack {
                    TextField("Name des iPads", text: $sidecar.deviceName, prompt: Text("Wie im Kontrollzentrum"))
                    Menu("Verfügbare iPads") {
                        if sidecar.devices.isEmpty { Text("Keine iPads gefunden") }
                        ForEach(sidecar.devices, id: \.self) { name in
                            Button(name) { sidecar.deviceName = name }
                        }
                        Divider()
                        Button("Aktualisieren", systemImage: "arrow.clockwise") { sidecar.refreshDevices() }
                    }
                }
                if !sidecar.displays.isEmpty && !sidecar.deviceName.isEmpty {
                    Menu("Verbundenen Bildschirm zuordnen") {
                        ForEach(sidecar.displays, id: \.self) { name in
                            Button(name) { sidecar.useDisplay(named: name) }
                        }
                    }
                }
                Toggle("Hinterlegtes iPad automatisch verbinden", isOn: $sidecar.automaticallyConnect)
                Toggle("Deck im Vollbild öffnen", isOn: $sidecar.fullScreen)
                HStack {
                    Text(sidecar.status).foregroundStyle(.secondary)
                    Spacer()
                    Button("Verbinden & Deck öffnen", systemImage: "ipad.landscape") { sidecar.connectNow() }
                        .disabled(sidecar.deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            Section("Aussehen") {
                Picker("Rastergröße", selection: Binding(
                    get: { deck.configuration.tileDensity ?? .comfortable },
                    set: { deck.configuration.tileDensity = $0 }
                )) {
                    ForEach(DeckTileDensity.allCases) { density in Text(density.title).tag(density) }
                }
            }
            Section("Minecraft-Befehle") {
                if GameWindowAssistant.isTrusted {
                    Label("Bedienungshilfen erlaubt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Bedienungshilfen erlauben") { GameWindowAssistant.requestTrust() }
                }
            }
            Section("Simplex Remote") {
                Toggle("Deck in Simplex Remote freigeben", isOn: $deck.configuration.ipadEnabled)
                Picker("Beim Start eines Makros am Mac", selection: $deck.configuration.sharing) {
                    ForEach(DeckSharing.allCases) { mode in Text(mode.title).tag(mode) }
                }.disabled(!deck.configuration.ipadEnabled)
                Toggle("Beim Teilen den Mac-Bildschirm kurz spiegeln", isOn: $deck.configuration.shareScreen)
                    .disabled(!deck.configuration.ipadEnabled || deck.configuration.sharing == .never)
                Button("Remote-Einstellungen öffnen") { WindowManager.shared.showSettings(tab: .remote) }
            }
        }
        .formStyle(.grouped)
        .onAppear { sidecar.refreshDevices() }
    }
}

@MainActor
private struct DeckButtonEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var button: DeckButton
    @State private var confirmDelete = false
    private let deck = DeckController.shared

    init(button: DeckButton) { _button = State(initialValue: button) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Aussehen") {
                    TextField("Name", text: $button.title)
                    Picker("Tastengröße", selection: Binding(
                        get: { button.tileSize }, set: { button.size = $0 }
                    )) {
                        ForEach(DeckTileSize.allCases) { size in Text(size.title).tag(size) }
                    }
                    Picker("Symbol", selection: $button.symbol) {
                        ForEach(DeckButton.symbols, id: \.self) { symbol in
                            Label(symbol, systemImage: symbol).tag(symbol)
                        }
                    }
                    Picker("Farbe", selection: $button.color) {
                        ForEach(DeckColor.allCases) { color in Label(color.title, systemImage: "circle.fill").foregroundStyle(color.tint).tag(color) }
                    }
                }
                if let widget = button.widget {
                    Section("Widget") {
                        Label(widget.title, systemImage: widget.symbol)
                    }
                } else {
                    Section("Funktion") {
                        Picker("Typ", selection: $button.serverStatus) {
                            Text("Aktion / Makro").tag(false)
                            Text("Minecraft-Spielerstatus").tag(true)
                        }
                    }
                }
                if button.serverStatus {
                    Section("Minecraft Java") {
                        TextField("Serveradresse", text: $button.host, prompt: Text("simplexsmp.eu"))
                        TextField("Port", value: $button.port, format: .number.grouping(.never))
                    }
                } else if button.widget == nil {
                    Section("Makro-Schritte") {
                        ForEach($button.steps) { $step in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Picker("Aktion", selection: $step.action) {
                                        ForEach(DeckAction.allCases) { action in Text(action.title).tag(action) }
                                    }
                                    .labelsHidden()
                                    .onChange(of: step.action) { _, action in
                                        step.value = action == .wait ? "1" : ""
                                        step.scriptArguments = nil
                                        step.minecraftChatKey = nil
                                        step.minecraftInterval = nil
                                    }
                                    Spacer()
                                    Button("Nach oben", systemImage: "chevron.up") { move(step.id, by: -1) }.labelStyle(.iconOnly)
                                    Button("Nach unten", systemImage: "chevron.down") { move(step.id, by: 1) }.labelStyle(.iconOnly)
                                    Button("Schritt entfernen", systemImage: "minus.circle", role: .destructive) {
                                        button.steps.removeAll { $0.id == step.id }
                                    }.labelStyle(.iconOnly)
                                }
                                input(for: $step)
                            }
                        }
                        Button("Schritt hinzufügen", systemImage: "plus") {
                            button.steps.append(DeckStep(action: .wait, value: "1"))
                        }.disabled(button.steps.count >= DeckController.stepLimit)
                    }
                    if button.steps.contains(where: { $0.action.requiresRemoteApproval }) {
                        Section {
                            Toggle("Diese Taste auch vom iPad ausführen lassen", isOn: $button.allowRemoteScripts)
                        } footer: {
                            Text("Die Option gilt für die gekoppelte App Simplex Remote. Über Sidecar bedienst du das Mac-Fenster direkt.")
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if deck.configuration.buttons.contains(where: { $0.id == button.id }) {
                    Button("Taste entfernen", role: .destructive) { confirmDelete = true }
                        .disabled(deck.runs[button.id]?.running == true)
                }
                Spacer()
                Button("Abbrechen", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sichern") {
                    button.title = String(button.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
                    deck.save(button)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(!button.valid)
            }
            .padding(16)
        }
        .frame(width: 620, height: 540)
        .confirmationDialog("Diese Taste entfernen?", isPresented: $confirmDelete) {
            Button("Entfernen", role: .destructive) { deck.remove(button.id); dismiss() }
        }
    }

    @ViewBuilder
    private func input(for step: Binding<DeckStep>) -> some View {
        switch step.wrappedValue.action {
        case .app, .script:
            HStack {
                TextField(step.wrappedValue.action == .app ? "App-Pfad" : "Skriptpfad", text: step.value)
                Button("Auswählen …") { chooseFile(for: step.wrappedValue) }
            }
            if step.wrappedValue.action == .script {
                TextEditor(text: Binding(
                    get: { step.wrappedValue.scriptArguments ?? "" },
                    set: { step.wrappedValue.scriptArguments = $0 }
                ))
                .font(.system(.callout, design: .monospaced)).frame(minHeight: 45, maxHeight: 70)
                .accessibilityLabel("Skriptargumente")
                Text("Optional: ein Argument pro Zeile.").font(.caption).foregroundStyle(.secondary)
            }
        case .shell:
            TextEditor(text: step.value).font(.system(.callout, design: .monospaced)).frame(minHeight: 94)
                .accessibilityLabel("Zsh-Skript")
            Text("Wird mit zsh im Benutzerordner des Macs ausgeführt.").font(.caption).foregroundStyle(.secondary)
        case .minecraft:
            TextEditor(text: step.value).font(.system(.callout, design: .monospaced)).frame(minHeight: 88)
                .accessibilityLabel("Minecraft-Befehle")
            Text("Ein Befehl pro Zeile, zum Beispiel /list. Öffne vor dem Start eine Welt oder einen Server.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                TextField("Chat-Taste", text: Binding(
                    get: { step.wrappedValue.minecraftChatKey ?? "t" },
                    set: { step.wrappedValue.minecraftChatKey = $0 }
                ))
                Picker("Pause zwischen Befehlen", selection: Binding(
                    get: { step.wrappedValue.minecraftInterval ?? 0.5 },
                    set: { step.wrappedValue.minecraftInterval = $0 }
                )) {
                    Text("0,25 s").tag(0.25)
                    Text("0,5 s").tag(0.5)
                    Text("1 s").tag(1.0)
                    Text("2 s").tag(2.0)
                    Text("4 s").tag(4.0)
                }
            }
        case .link: TextField("https://", text: step.value)
        case .prism:
            TextField("Ordnername der Instanz", text: step.value)
                .help("In Prism Launcher: Rechtsklick auf die Instanz → Instanzordner. Verwende den Namen des Ordners.")
        case .shortcut: TextField("Name des Kurzbefehls", text: step.value)
        case .wait: TextField("Sekunden (0,1–60, Dezimalpunkt)", text: step.value)
        case .clip, .screenshot, .pause: EmptyView()
        }
    }

    private func chooseFile(for step: DeckStep) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        if step.action == .app { panel.allowedContentTypes = [.applicationBundle] }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window) { result in
                guard result == .OK, let url = panel.url,
                      let index = button.steps.firstIndex(where: { $0.id == step.id }) else { return }
                button.steps[index].value = url.path
            }
        }
    }

    private func move(_ id: UUID, by amount: Int) {
        guard let index = button.steps.firstIndex(where: { $0.id == id }),
              button.steps.indices.contains(index + amount) else { return }
        button.steps.swapAt(index, index + amount)
    }
}

private extension DeckColor {
    var tint: Color {
        switch self {
        case .blue: return .cyan
        case .purple: return .purple
        case .green: return .mint
        case .orange: return .orange
        case .pink: return .pink
        case .gray: return .gray
        }
    }
}
