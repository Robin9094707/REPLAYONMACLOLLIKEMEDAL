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
    private var palette: DeckPalette { DeckPalette(theme: deck.configuration.theme ?? .studio) }
    private var animateArtwork: Bool { deck.configuration.animateArtwork ?? true }

    private var densityBinding: Binding<DeckTileDensity> {
        Binding(get: { density }, set: { deck.configuration.tileDensity = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(palette.line).frame(height: 1)
            if editMode {
                Label("Tasten antippen zum Bearbeiten oder ziehen, um sie neu anzuordnen.", systemImage: "hand.draw")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, gridPadding).padding(.top, 12)
            }
            grid
        }
        .foregroundStyle(palette.ink)
        .tint(palette.accent)
        .background { DeckBackdrop(palette: palette).ignoresSafeArea() }
        .preferredColorScheme(palette.isLight ? .light : .dark)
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
                .font(.system(size: 21, weight: .semibold)).foregroundStyle(palette.accent)
                .frame(width: 42, height: 42)
                .background(palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: palette.radius / 1.4))
            VStack(alignment: .leading, spacing: 4) {
                Text("Simplex Deck").font(.system(.title2, design: palette.design, weight: .semibold)).lineLimit(1)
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
            Menu {
                Picker("Theme", selection: Binding(
                    get: { deck.configuration.theme ?? .studio },
                    set: { deck.configuration.theme = $0 }
                )) {
                    ForEach(DeckTheme.allCases) { theme in Text(theme.title).tag(theme) }
                }
            } label: {
                Label("Theme", systemImage: "paintpalette").labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden).fixedSize()
            .help("Theme auswählen")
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
        var button = DeckButton(title: widget.title, symbol: widget.symbol, color: widget == .recording ? .pink : .blue,
                                steps: [], size: widget == .system || widget == .script ? .large : .wide, widget: widget)
        if widget == .script { button.scriptWidget = DeckScriptDefinition() }
        editing = button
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
                .accessibilityLabel(button.title)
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
        let cover = (button.mark ?? .symbol) == .image && button.artworkPlacement == .cover ? button.artwork : nil
        let tint = button.accent.flatMap(DeckHexColor.packedRGB).map(Color.init(rgb:)) ?? palette.tint(button.color)
        let roomy = button.tileSize == .large || (button.tileSize == .wide && density != .compact)
        let scaledHeight = button.tileSize.height * density.scale
        let height = button.widget != nil ? max(scaledHeight, 125) : max(scaledHeight, 86)
        let corners = RoundedRectangle(cornerRadius: palette.radius)
        let showsTitle = button.showTitle ?? true
        let hasDetails = button.widget != nil || button.serverStatus || run != nil
        return VStack(alignment: .leading, spacing: 6) {
            tileTop(button, run: run, tint: tint, covered: cover != nil)
            Spacer(minLength: 1)
            if showsTitle {
                Text(button.title)
                    .font(.system(button.tileSize == .small ? .subheadline : .headline,
                                  design: palette.design, weight: .semibold))
                    .lineLimit(2).multilineTextAlignment(.leading)
            }
            tileDetails(button, run: run, tint: tint, roomy: roomy)
        }
        .padding(button.tileSize == .small ? 10 : 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: height, alignment: .leading)
        .foregroundStyle(cover == nil ? palette.ink : .white)
        .background {
            ZStack {
                palette.surface
                if let cover {
                    DeckArtworkView(artwork: cover, fill: true, animate: animateArtwork)
                    if showsTitle || hasDetails {
                        LinearGradient(colors: [.black.opacity(0.14), .black.opacity(0.82)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                } else if palette.theme == .blocks {
                    VStack(spacing: 0) {
                        Rectangle().fill(tint.opacity(0.38)).frame(height: 4)
                        Spacer()
                        Rectangle().fill(.black.opacity(0.25)).frame(height: 4)
                    }
                }
            }
        }
        .clipShape(corners)
        .overlay { corners.strokeBorder(dropTarget == button.id ? tint : palette.line) }
        .contentShape(corners)
        .environment(\.colorScheme, cover != nil || !palette.isLight ? .dark : .light)
    }

    @ViewBuilder
    private func tileTop(_ button: DeckButton, run: DeckController.Run?, tint: Color, covered: Bool) -> some View {
        let showsMark = (button.mark ?? .symbol) != .none && !covered
        let showsStatus = editMode || run?.running == true || button.serverStatus
        if showsMark || showsStatus {
            HStack {
                if showsMark {
                    let edge: CGFloat = button.largeIcon == true ? (button.tileSize == .small ? 38 : 50)
                        : (button.tileSize == .small ? 26 : 35)
                    DeckTileMark(button: button, tint: tint, edge: edge, animate: animateArtwork)
                }
                Spacer()
                if editMode {
                    Image(systemName: dropTarget == button.id ? "arrow.down.to.line" : "line.3.horizontal")
                        .foregroundStyle(dropTarget == button.id ? tint : .secondary)
                } else if run?.running == true {
                    ProgressView().controlSize(.small)
                } else if button.serverStatus {
                    let online = deck.reading(for: button)?.players != nil
                    Circle().fill(online ? tint : .gray).frame(width: 7, height: 7)
                        .accessibilityLabel(online ? "Online" : "Nicht erreichbar")
                }
            }
        }
    }

    @ViewBuilder
    private func tileDetails(_ button: DeckButton, run: DeckController.Run?, tint: Color, roomy: Bool) -> some View {
        if button.widget == .script, let definition = button.scriptWidget {
            DeckScriptWidgetView(id: button.id, definition: definition, request: deck.widgetRequests[button.id] ?? 0,
                                 tint: tint, roomy: roomy)
        } else if let widget = button.widget {
            DeckWidgetView(kind: widget, roomy: roomy, tint: tint)
        } else if button.serverStatus {
            let reading = deck.reading(for: button)
            if let count = reading?.players {
                Text("\(count.online)/\(count.max)")
                    .font(.system(roomy ? .largeTitle : .title2, design: palette.design, weight: .semibold))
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
            Section("Aussehen") {
                DeckThemePicker(selection: Binding(
                    get: { deck.configuration.theme ?? .studio },
                    set: { deck.configuration.theme = $0 }
                ))
                Toggle("GIFs abspielen", isOn: Binding(
                    get: { deck.configuration.animateArtwork ?? true },
                    set: { deck.configuration.animateArtwork = $0 }
                ))
                Picker("Rastergröße", selection: Binding(
                    get: { deck.configuration.tileDensity ?? .comfortable },
                    set: { deck.configuration.tileDensity = $0 }
                )) {
                    ForEach(DeckTileDensity.allCases) { density in Text(density.title).tag(density) }
                }
            }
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
    @State private var imported: DeckArtworkStore.Import?
    @State private var artworkError: String?
    @State private var importing = false
    private let deck = DeckController.shared

    init(button: DeckButton) { _button = State(initialValue: button) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                appearance
                artworkSettings
                if let widget = button.widget {
                    Section(widget.title) {
                        if widget == .script {
                            DeckScriptEditor(definition: Binding(
                                get: { button.scriptWidget ?? DeckScriptDefinition() },
                                set: { button.scriptWidget = $0 }
                            ))
                        } else {
                            Label(widget.title, systemImage: widget.symbol)
                        }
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
                Button("Sichern") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!button.valid || importing || (button.mark == .image && button.artwork == nil)
                              || ((button.mark ?? .symbol) == .symbol && !symbolAvailable))
            }
            .padding(16)
        }
        .frame(width: 620, height: 540)
        .confirmationDialog("Diese Taste entfernen?", isPresented: $confirmDelete) {
            Button("Entfernen", role: .destructive) { deck.remove(button.id); dismiss() }
        }
    }

    private var appearance: some View {
        Section("Aussehen") {
            TextField("Name", text: $button.title)
            Toggle("Titel auf der Taste anzeigen", isOn: Binding(
                get: { button.showTitle ?? true }, set: { button.showTitle = $0 }
            ))
            Picker("Tastengröße", selection: Binding(
                get: { button.tileSize }, set: { button.size = $0 }
            )) {
                ForEach(DeckTileSize.allCases) { size in Text(size.title).tag(size) }
            }
            Picker("Farbpalette", selection: $button.color) {
                ForEach(DeckColor.allCases) { color in Label(color.title, systemImage: "circle.fill").tag(color) }
            }
            HStack {
                ColorPicker("Eigene Akzentfarbe", selection: Binding(
                    get: { button.accent.flatMap(DeckHexColor.packedRGB).map(Color.init(rgb:)) ?? palette.tint(button.color) },
                    set: { button.accent = $0.deckHex }
                ), supportsOpacity: false)
                Button("Zurücksetzen") { button.accent = nil }.disabled(button.accent == nil)
            }
        }
    }

    private var palette: DeckPalette { DeckPalette(theme: deck.configuration.theme ?? .studio) }

    private var artworkSettings: some View {
        Section("Icon und Bild") {
            Picker("Darstellung", selection: Binding(
                get: { button.mark ?? .symbol }, set: { button.mark = $0 }
            )) {
                ForEach(DeckMark.allCases) { mark in Text(mark.title).tag(mark) }
            }
            switch button.mark ?? .symbol {
            case .symbol:
                Menu("Symbole durchsuchen") {
                    ForEach(DeckButton.symbols, id: \.self) { symbol in
                        Button(symbol, systemImage: symbol) { button.symbol = symbol }
                    }
                }
                TextField("SF-Symbolname", text: $button.symbol, prompt: Text("bolt.fill"))
                if !symbolAvailable {
                    Text("Dieses Systemsymbol ist auf dem Mac nicht verfügbar.").foregroundStyle(.orange)
                }
            case .image:
                Picker("Bildposition", selection: Binding(
                    get: { button.artworkPlacement ?? .icon }, set: { button.artworkPlacement = $0 }
                )) {
                    ForEach(DeckArtworkPlacement.allCases) { position in Text(position.title).tag(position) }
                }
                artworkDropZone
            case .placeholder:
                TextField("Text oder Emoji", text: Binding(
                    get: { button.placeholder ?? "" }, set: { button.placeholder = String($0.prefix(6)) }
                ), prompt: Text("Leer für Initialen"))
            case .none:
                EmptyView()
            }
            if (button.mark ?? .symbol) != .none && (button.mark != .image || button.artwork != nil) {
                if button.mark != .image || button.artworkPlacement != .cover {
                    Toggle("Großes Icon", isOn: Binding(
                        get: { button.largeIcon ?? false }, set: { button.largeIcon = $0 }
                    ))
                }
                preview
            }
            if let artworkError { Text(artworkError).foregroundStyle(.orange).textSelection(.enabled) }
        }
    }

    private var symbolAvailable: Bool {
        NSImage(systemSymbolName: button.symbol.trimmingCharacters(in: .whitespacesAndNewlines),
                accessibilityDescription: nil) != nil
    }

    @ViewBuilder
    private var preview: some View {
        let tint = button.accent.flatMap(DeckHexColor.packedRGB).map(Color.init(rgb:)) ?? palette.tint(button.color)
        let title = button.title.isEmpty ? "Vorschau" : button.title
        if button.mark == .image, button.artworkPlacement == .cover, let art = button.artwork {
            DeckArtworkView(artwork: art, draft: imported?.data, fill: true, animate: deck.configuration.animateArtwork ?? true)
                .overlay(alignment: .bottomLeading) {
                    if button.showTitle ?? true {
                        Text(title).font(.headline).foregroundStyle(.white).padding(9)
                            .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
                            .padding(8)
                    }
                }
                .frame(height: 105)
                .clipShape(RoundedRectangle(cornerRadius: palette.radius))
        } else {
            HStack(spacing: 10) {
                DeckTileMark(button: button, tint: tint, edge: button.largeIcon == true ? 50 : 35, draft: imported?.data,
                             animate: deck.configuration.animateArtwork ?? true)
                if button.showTitle ?? true {
                    Text(title).font(.system(.headline, design: palette.design)).foregroundStyle(palette.ink)
                }
                Spacer()
            }
            .padding(8)
            .background(palette.surface, in: RoundedRectangle(cornerRadius: palette.radius))
        }
    }

    private var artworkDropZone: some View {
        HStack {
            Button("Bild oder GIF wählen …", systemImage: "photo.badge.plus") { chooseArtwork() }.disabled(importing)
            if importing { ProgressView().controlSize(.small) }
            Spacer()
            if button.artwork != nil {
                Button("Bild entfernen", systemImage: "xmark") {
                    imported = nil
                    button.artwork = nil
                    button.mark = .symbol
                }
                .labelStyle(.iconOnly).help("Bild entfernen")
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let url = urls.first, url.isFileURL, !importing else { return false }
            importArtwork(url)
            return true
        }
    }

    private func chooseArtwork() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url { importArtwork(url) }
        }
    }

    private func importArtwork(_ url: URL) {
        importing = true
        artworkError = nil
        Task {
            defer { importing = false }
            do {
                let artwork = try await Task.detached(priority: .userInitiated) {
                    try DeckArtworkStore.prepare(url)
                }.value
                imported = artwork
                button.artwork = artwork.artwork
                button.mark = .image
            } catch {
                artworkError = error.localizedDescription
            }
        }
    }

    private func save() {
        guard (button.mark ?? .symbol) != .symbol || symbolAvailable else { return }
        do {
            if let imported, imported.artwork == button.artwork { try DeckArtworkStore.install(imported) }
            button.title = String(button.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
            button.symbol = symbolAvailable ? button.symbol.trimmingCharacters(in: .whitespacesAndNewlines) : "photo"
            deck.save(button)
            deck.discardArtworkIfUnused(imported?.artwork)
            dismiss()
        } catch {
            artworkError = error.localizedDescription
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
