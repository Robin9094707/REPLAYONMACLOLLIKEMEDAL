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
    @State private var placement: UUID?
    @State private var toolbarRevealed = false
    private var spacingStyle: DeckGridSpacing { deck.configuration.gridSpacing ?? .normal }
    private var gridPadding: CGFloat { spacingStyle.inset }
    private var spacing: CGFloat { spacingStyle.gap }
    private var density: DeckTileDensity { deck.configuration.tileDensity ?? .comfortable }
    private var palette: DeckPalette { deck.configuration.palette }
    private var animateArtwork: Bool { deck.configuration.animateArtwork ?? true }
    private var toolbarMode: DeckToolbarMode { deck.configuration.toolbarMode ?? .shown }
    private var showToolbar: Bool { editMode || toolbarRevealed || !toolbarMode.hides(fullScreen: deck.deckFullScreen) }

    private var densityBinding: Binding<DeckTileDensity> {
        Binding(get: { density }, set: { deck.configuration.tileDensity = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            if showToolbar {
                header
                Rectangle().fill(palette.line).frame(height: 1)
            }
            if editMode {
                HStack {
                    Label(placement == nil
                          ? "Kachel ziehen oder anklicken. Der Griff startet auch die Platzierung per Klick."
                          : "Wähle ein freies Feld oder eine andere Kachel.",
                          systemImage: "hand.draw")
                        .font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    if placement != nil {
                        Button("Abbrechen") { placement = nil }.keyboardShortcut(.cancelAction)
                    } else {
                        Button("Raster aufräumen", systemImage: "square.grid.3x3") { deck.resetLayout() }
                            .disabled(!deck.configuration.buttons.contains { $0.position != nil })
                    }
                }
                .padding(.horizontal, gridPadding).padding(.top, 12)
            }
            grid.safeAreaInset(edge: .bottom, spacing: 0) {
                if !showToolbar { revealToolbar }
            }
        }
        .foregroundStyle(palette.ink)
        .tint(palette.accent)
        .background {
            DeckBackdrop(palette: palette, animated: deck.configuration.animatedBackgrounds?[palette.theme.rawValue] == true,
                         video: deck.configuration.backgroundVideo).ignoresSafeArea()
        }
        .preferredColorScheme(palette.isLight ? .light : .dark)
        .frame(minWidth: 430, minHeight: 280)
        .onAppear { deck.setVisible(true) }
        .onDisappear {
            toolbarRevealed = false
            placement = nil
            deck.setVisible(false)
        }
        .onChange(of: editMode) { _, _ in placement = nil }
        .onChange(of: toolbarMode) { _, _ in toolbarRevealed = false }
        .onChange(of: deck.deckFullScreen) { _, _ in toolbarRevealed = false }
        .sheet(item: $editing) { button in DeckButtonEditor(button: button) }
        .sheet(isPresented: $showSettings) {
            VStack(alignment: .trailing) {
                DeckSettingsView().frame(width: 560, height: 590)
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

    private var revealToolbar: some View {
        Button {
            toolbarRevealed = true
        } label: {
            Label("Deck-Leiste einblenden", systemImage: "rectangle.topthird.inset.filled")
                .labelStyle(.iconOnly).frame(width: 38, height: 30)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(palette.ink)
        .background(palette.surface, in: RoundedRectangle(cornerRadius: min(palette.radius, 8)))
        .keyboardShortcut("d", modifiers: [.command, .shift])
        .help("Deck-Leiste einblenden (⇧⌘D)")
        .padding(.trailing, max(12, gridPadding))
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .trailing)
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
                    positionedTiles(buttons, columns: columns, width: width)
                        .padding(gridPadding)
                }
            }
        }
    }

    private func positionedTiles(_ buttons: [DeckButton], columns: Int, width: CGFloat) -> some View {
        let emptyHeight = CGFloat(DeckTileSize.standard.height * density.scale)
        let cell = (width - CGFloat(columns - 1) * spacing) / CGFloat(columns)
        let geometry = DeckGridGeometry(buttons: buttons, columns: columns, width: width, spacing: spacing,
                                        tileHeights: buttons.map { button in
            let span = CGFloat(min(columns, button.tileSize.columns))
            return tileHeight(button, width: span * cell + (span - 1) * spacing)
        }, emptyRowHeight: emptyHeight, editing: editMode)
        let selected = placement.flatMap { id in geometry.rows.lazy.compactMap { $0.first { $0.id == id } }.first }
        return LazyVStack(alignment: .leading, spacing: spacing) {
            ForEach(geometry.rows.indices, id: \.self) { row in
                ZStack(alignment: .topLeading) {
                    if editMode {
                        emptySlots(geometry, height: min(geometry.rowHeights[row], emptyHeight))
                    }
                    ForEach(geometry.rows[row], id: \.id) { tile in
                        tileControl(buttons[tile.index], height: tile.frame.height)
                            .overlay(alignment: .topTrailing) {
                                if editMode { dragHandle(selected: selected?.id == tile.id) }
                            }
                            .frame(width: tile.frame.width)
                            .offset(x: tile.frame.minX)
                    }
                }
                .frame(width: geometry.width, height: geometry.rowHeights[row], alignment: .topLeading)
            }
        }
        .frame(width: width, height: geometry.height, alignment: .topLeading)
        .overlay {
            if editMode {
                DeckGridInput(geometry: geometry, selected: selected, accent: NSColor(palette.accent), radius: palette.radius,
                              edit: { id in editing = deck.configuration.buttons.first { $0.id == id } },
                              select: { placement = $0 },
                              place: { id, position in deck.place(id, at: position, columns: columns) })
            }
        }
    }

    private func emptySlots(_ geometry: DeckGridGeometry, height: CGFloat) -> some View {
        Canvas { context, _ in
            var path = Path()
            for column in 0..<geometry.columns {
                let rect = CGRect(x: CGFloat(column) * geometry.stride + 0.5, y: 0.5,
                                  width: geometry.cellWidth - 1, height: height - 1)
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: palette.radius, height: palette.radius))
            }
            context.stroke(path, with: .color(palette.ink.opacity(0.24)),
                           style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func dragHandle(selected: Bool) -> some View {
        Image(systemName: selected ? "arrow.down.to.line" : "line.3.horizontal")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(selected ? palette.accent : palette.ink)
            .frame(width: 42, height: 38)
            .background(palette.background, in: RoundedRectangle(cornerRadius: min(palette.radius, 7)))
            .padding(6)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
            Button {
                WindowManager.shared.toggleDeckFullScreen()
            } label: {
                Label(deck.deckFullScreen ? "Vollbild verlassen" : "Vollbild",
                      systemImage: deck.deckFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    .labelStyle(.iconOnly)
            }
            .help(deck.deckFullScreen ? "Vollbild verlassen" : "Vollbild")
            Button {
                editMode = false
                if !toolbarMode.hides(fullScreen: deck.deckFullScreen) { deck.configuration.toolbarMode = .hidden }
                toolbarRevealed = false
            } label: {
                Label("Deck-Leiste ausblenden", systemImage: "rectangle.topthird.inset.filled").labelStyle(.iconOnly)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .help("Deck-Leiste ausblenden (⇧⌘D)")
            Button { showSettings = true } label: {
                Label("Deck-Einstellungen", systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
            }
            .help("Deck-Einstellungen")
            Toggle("Bearbeiten", isOn: $editMode).toggleStyle(.button)
            Menu {
                Button("Bild / GIF", systemImage: "photo") {
                    editing = DeckButton(title: "Bild", symbol: "photo", steps: [], artworkPlacement: .cover, mark: .image,
                                         showTitle: false, decorative: true)
                }
                Button("Weblink", systemImage: "link") {
                    editing = DeckButton(symbol: "link", steps: [DeckStep(action: .link)])
                }
                Button("Taste / Makro", systemImage: "bolt.fill") { editing = DeckButton() }
                Button("Minecraft-Spielerstatus", systemImage: "person.2.fill") {
                    editing = DeckButton(title: "Simplex SMP", symbol: "person.2.fill", color: .green,
                                         serverStatus: true, steps: [], size: .wide)
                }
                Divider()
                Button(DeckWidget.music.title, systemImage: DeckWidget.music.symbol) { addWidget(.music) }
                Menu("System-Widgets", systemImage: "gauge.with.dots.needle.50percent") {
                    ForEach([DeckWidget.cpu, .gpu, .memory, .temperature, .system]) { widget in
                        Button(widget.title, systemImage: widget.symbol) { addWidget(widget) }
                    }
                }
                ForEach([DeckWidget.live, .sidecar, .clock, .replay, .recording, .script]) { widget in
                    Button(widget.title, systemImage: widget.symbol) { addWidget(widget) }
                }
                Menu("Mac-Sitzung", systemImage: "power") {
                    ForEach(DeckAction.powerActions) { action in
                        editingButton(for: action)
                    }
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

    private func editingButton(for action: DeckAction) -> some View {
        Button(action.title, systemImage: action.powerSymbol) {
            editing = DeckButton(title: action.title, symbol: action.powerSymbol, color: .orange,
                                 steps: [DeckStep(action: action)])
        }
    }

    private func addWidget(_ widget: DeckWidget) {
        var button = DeckButton(title: widget.title, symbol: widget.symbol, color: widget == .recording ? .pink : .blue,
                                steps: [], size: widget.defaultSize, widget: widget)
        if widget == .script { button.scriptWidget = DeckScriptDefinition() }
        editing = button
    }

    private func tileControl(_ button: DeckButton, height: CGFloat) -> some View {
        let run = deck.runs[button.id]
        let editable = editMode || (!button.isArtworkOnly && button.widget?.hasAction != false)
        return Group {
            if editable {
                Button {
                    if editMode { editing = button } else { deck.activate(button) }
                } label: {
                    tileLabel(button, run: run, height: height)
                }
                .buttonStyle(DeckTilePressStyle())
                .accessibilityLabel(button.title)
                .disabled(!editMode && run?.running == true)
            } else {
                tileLabel(button, run: run, height: height)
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
                copy.position = nil
                editing = copy
            }.disabled(deck.configuration.buttons.count >= DeckController.buttonLimit)
        }
    }

    private func tileLabel(_ button: DeckButton, run: DeckController.Run?, height: CGFloat) -> some View {
        let cover = (button.mark ?? .symbol) == .image && button.artworkPlacement == .cover ? button.artwork : nil
        let tint = button.accent.flatMap(DeckHexColor.packedRGB).map(Color.init(rgb:)) ?? palette.tint(button.color)
        let roomy = button.tileSize.height >= DeckTileSize.large.height || (button.tileSize == .wide && density != .compact)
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
                DeckTileSurface(palette: palette, tint: tint)
                if let cover {
                    DeckArtworkView(artwork: cover, fill: true, animate: animateArtwork)
                    if showsTitle || hasDetails {
                        LinearGradient(colors: [.black.opacity(0.14), .black.opacity(0.82)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                }
            }
        }
        .clipShape(corners)
        .overlay { corners.strokeBorder(palette.line).allowsHitTesting(false) }
        .contentShape(corners)
        .environment(\.colorScheme, cover != nil || !palette.isLight ? .dark : .light)
    }

    private func tileHeight(_ button: DeckButton, width: CGFloat) -> CGFloat {
        let base = button.tileSize.height
        let minimum: Double
        switch button.widget {
        case .music: minimum = button.tileSize == .large ? 160 : 112
        case .live:
            let inset: CGFloat = button.tileSize == .small ? 20 : 24
            let total = button.displayedLiveSections.count
            let columns = max(1, min(total, Int((max(0, width - inset) + 6) / 107)))
            let rows = (total + columns - 1) / columns
            minimum = Double(rows * 40 + 68)
        case .cpu, .gpu, .memory, .temperature: minimum = 84
        case nil: minimum = 76
        default: minimum = 121
        }
        return CGFloat(max(base * density.scale, minimum))
    }

    @ViewBuilder
    private func tileTop(_ button: DeckButton, run: DeckController.Run?, tint: Color, covered: Bool) -> some View {
        let showsMark = (button.mark ?? .symbol) != .none && !covered
            && !(button.tileSize == .small && button.widget != nil)
            && button.widget != .music && button.widget != .live
        let showsStatus = run?.running == true || button.serverStatus
        if showsMark || showsStatus {
            HStack {
                if showsMark {
                    let edge: CGFloat = button.largeIcon == true ? (button.tileSize == .small ? 38 : 50)
                        : (button.tileSize == .small ? 26 : 35)
                    DeckTileMark(button: button, tint: tint, edge: edge, animate: animateArtwork)
                }
                Spacer()
                if run?.running == true {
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
            DeckWidgetView(kind: widget, size: button.tileSize, roomy: roomy, tint: tint, palette: palette,
                           controlsEnabled: !editMode, sections: button.displayedLiveSections, pressSound: button.pressSound)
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
    @State private var showThemeEditor = false
    @State private var importingVideo = false
    @State private var videoError: String?

    var body: some View {
        Form {
            Section("Aussehen") {
                DeckThemePicker(selection: Binding(
                    get: { deck.configuration.theme ?? .studio },
                    set: { deck.configuration.theme = $0 }
                ), overrides: deck.configuration.themeOverrides)
                DisclosureGroup("Theme bearbeiten", isExpanded: $showThemeEditor) {
                    themeEditor
                }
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
                Picker("Kachelabstände", selection: Binding(
                    get: { deck.configuration.gridSpacing ?? .normal },
                    set: { deck.configuration.gridSpacing = $0 }
                )) {
                    ForEach(DeckGridSpacing.allCases) { spacing in Text(spacing.title).tag(spacing) }
                }
                Picker("Deck-Leiste", selection: Binding(
                    get: { deck.configuration.toolbarMode ?? .shown },
                    set: { deck.configuration.toolbarMode = $0 }
                )) {
                    ForEach(DeckToolbarMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
            }
            Section("Hintergrund") {
                let theme = deck.configuration.theme ?? .studio
                Toggle("Theme „\(theme.title)“ dezent animieren", isOn: Binding(
                    get: { deck.configuration.animatedBackgrounds?[theme.rawValue] == true },
                    set: { enabled in
                        var animations = deck.configuration.animatedBackgrounds ?? [:]
                        animations[theme.rawValue] = enabled
                        deck.configuration.animatedBackgrounds = animations
                    }
                ))
                Button("Eigenes Video wählen …", systemImage: "film") { chooseVideo() }.disabled(importingVideo)
                if importingVideo { ProgressView("Video wird optimiert …").controlSize(.small) }
                if let video = deck.configuration.backgroundVideo {
                    LabeledContent("Video", value: video.name)
                    Button("Video entfernen", role: .destructive) {
                        deck.configuration.backgroundVideo = nil
                        DeckMediaStore.remove(video, kind: .video)
                    }.disabled(importingVideo)
                }
                if let videoError { Text(videoError).foregroundStyle(.orange) }
            }
            Section("Live-Widgets") {
                Toggle("Titel aus Apple Music und Spotify anzeigen", isOn: Binding(
                    get: { deck.configuration.musicMetadata ?? false },
                    set: { deck.configuration.musicMetadata = $0 }
                ))
                Text("macOS fragt beim ersten Zugriff pro Player nach der Automation-Erlaubnis.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("WLAN-Namen erlauben", systemImage: "location") { DeckLiveStatus.shared.requestWiFiName() }
            }
            Section("Minecraft-Befehle") {
                MinecraftDeckControlFields(controls: Binding(
                    get: { deck.configuration.minecraftDefaults },
                    set: { deck.configuration.minecraftControls = $0 }
                ))
                Button("Minecraft-Standard wiederherstellen", systemImage: "arrow.counterclockwise") {
                    deck.configuration.minecraftControls = nil
                }
                .disabled(deck.configuration.minecraftControls == nil)
                if GameWindowAssistant.isTrusted {
                    Label("Bedienungshilfen erlaubt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Bedienungshilfen erlauben") { GameWindowAssistant.requestTrust() }
                }
                Text("Diese Einstellungen gelten für Minecraft-Makros. Einzelne Schritte können sie überschreiben.")
                    .font(.caption).foregroundStyle(.secondary)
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

    private func chooseVideo() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { result in
            guard result == .OK, let source = panel.url else { return }
            importingVideo = true
            videoError = nil
            Task {
                defer { importingVideo = false }
                do {
                    let installed = try await DeckMediaStore.installVideo(source)
                    let previous = deck.configuration.backgroundVideo
                    deck.configuration.backgroundVideo = installed
                    DeckMediaStore.remove(previous, kind: .video)
                } catch {
                    videoError = error.localizedDescription
                }
            }
        }
    }

    private var themeEditor: some View {
        let palette = deck.configuration.palette
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 18) {
                themeColor("Hintergrund", key: \.background, color: palette.background)
                themeColor("Kacheln", key: \.surface, color: palette.surface)
            }
            HStack(spacing: 18) {
                themeColor("Text", key: \.ink, color: palette.ink)
                themeColor("Bedienelemente", key: \.accent, color: palette.accent)
            }
            Slider(value: Binding(
                get: { Double(deck.configuration.palette.radius) },
                set: { updateTheme(\.cornerRadius, to: $0) }
            ), in: 0...24, step: 1) {
                Text("Ecken")
            }
            if palette.theme == .blocks {
                Toggle("Pixel-Landschaft anzeigen", isOn: Binding(
                    get: { deck.configuration.palette.showsLandscape },
                    set: { updateTheme(\.landscape, to: $0) }
                ))
            }
            Button("\(palette.theme.title) zurücksetzen", systemImage: "arrow.counterclockwise") {
                deck.configuration.themeOverrides?[palette.theme.rawValue] = nil
            }
            .disabled(palette.overrides == nil)
        }
        .padding(.vertical, 4)
    }

    private func themeColor(_ title: String, key: WritableKeyPath<DeckThemeOverrides, String?>, color: Color) -> some View {
        ColorPicker(title, selection: Binding(
            get: {
                let saved = deck.configuration.palette.overrides?[keyPath: key]
                return saved.flatMap(DeckHexColor.packedRGB).map(Color.init(rgb:)) ?? color
            },
            set: { updateTheme(key, to: $0.deckHex) }
        ), supportsOpacity: false)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func updateTheme<Value>(_ key: WritableKeyPath<DeckThemeOverrides, Value?>, to value: Value?) {
        let palette = deck.configuration.palette
        var overrides = palette.overrides ?? DeckThemeOverrides()
        overrides[keyPath: key] = value
        var all = deck.configuration.themeOverrides ?? [:]
        all[palette.theme.rawValue] = overrides
        deck.configuration.themeOverrides = all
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
    @State private var showMacroSteps = false
    @State private var draftSound: URL?
    @State private var soundError: String?
    private let deck = DeckController.shared

    init(button: DeckButton) { _button = State(initialValue: button) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Vorschau") { preview }
                if button.isArtworkOnly { artworkSettings }
                if button.isSingleLink && !showMacroSteps { directLink }
                appearance
                if !button.isArtworkOnly { artworkSettings }
                if let widget = button.widget {
                    Section(widget.title) {
                        if widget == .script {
                            DeckScriptEditor(definition: Binding(
                                get: { button.scriptWidget ?? DeckScriptDefinition() },
                                set: { button.scriptWidget = $0 }
                            ))
                        } else if widget == .live {
                            ForEach(DeckLiveSection.allCases) { section in
                                Toggle(section.title, isOn: Binding(
                                    get: { button.displayedLiveSections.contains(section) },
                                    set: { included in
                                        var sections = Set(button.displayedLiveSections)
                                        if included { sections.insert(section) } else { sections.remove(section) }
                                        button.liveSections = DeckLiveSection.allCases.filter(sections.contains)
                                    }
                                ))
                            }
                        } else {
                            Label(widget.title, systemImage: widget.symbol)
                        }
                    }
                } else {
                    functionPicker
                }
                if !button.isArtworkOnly && (button.widget?.hasAction != false || button.widget == .music || button.widget == .live) {
                    Section("Tastenton") {
                        Button("Eigenen Sound wählen …", systemImage: "waveform") { chooseSound() }
                        if let name = draftSound?.lastPathComponent ?? button.pressSound?.name {
                            LabeledContent("Sound", value: name)
                            Button("Sound entfernen", role: .destructive) {
                                draftSound = nil
                                button.pressSound = nil
                                soundError = nil
                            }
                        }
                        if let soundError { Text(soundError).foregroundStyle(.orange) }
                    }
                }
                if button.serverStatus {
                    Section("Minecraft Java") {
                        TextField("Serveradresse", text: $button.host, prompt: Text("simplexsmp.eu"))
                        TextField("Port", value: $button.port, format: .number.grouping(.never))
                    }
                } else if button.widget == nil && !button.isArtworkOnly && (!button.isSingleLink || showMacroSteps) {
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
                                        step.resetMinecraftControls()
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
                        }.disabled(button.steps.count >= DeckController.stepLimit || button.containsPowerAction)
                    }
                    if button.containsPowerAction {
                        Text("Sitzungsaktionen sind einzelne Tasten. Der Mac fragt vor dem Ausführen nach.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if button.steps.contains(where: { $0.action.requiresRemoteApproval }) {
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

    private enum TileFunction: String, CaseIterable {
        case action = "Aktion / Makro"
        case artwork = "Bild ohne Aktion"
        case server = "Minecraft-Spielerstatus"
    }

    private var functionPicker: some View {
        Section("Funktion") {
            Picker("Typ", selection: Binding(
                get: { button.serverStatus ? TileFunction.server : button.isArtworkOnly ? .artwork : .action },
                set: { mode in
                    button.serverStatus = mode == .server
                    button.decorative = mode == .artwork
                    if mode == .artwork {
                        button.steps = []
                        button.mark = .image
                        button.artworkPlacement = .cover
                    } else if mode == .action && button.steps.isEmpty {
                        button.steps = [DeckStep()]
                    }
                }
            )) {
                ForEach(TileFunction.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
            }
        }
    }

    private var directLink: some View {
        Section("Weblink") {
            TextField("Webadresse", text: Binding(
                get: { button.steps.first?.value ?? "" },
                set: { value in
                    guard !button.steps.isEmpty else { return }
                    let oldHost = URL(string: button.steps[0].input)?.host
                    button.steps[0].value = value
                    if button.title.isEmpty || button.title == oldHost {
                        button.title = URL(string: button.steps[0].input)?.host ?? ""
                    }
                }
            ), prompt: Text("simplexsmp.eu"))
            Button("Weitere Makro-Schritte bearbeiten") { showMacroSteps = true }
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

    private var palette: DeckPalette { deck.configuration.palette }

    private var artworkSettings: some View {
        Section("Icon und Bild") {
            if !button.isArtworkOnly {
                Picker("Darstellung", selection: Binding(
                    get: { button.mark ?? .symbol }, set: { button.mark = $0 }
                )) {
                    ForEach(DeckMark.allCases) { mark in Text(mark.title).tag(mark) }
                }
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
            .background {
                DeckTileSurface(palette: palette, tint: tint)
                    .clipShape(RoundedRectangle(cornerRadius: palette.radius))
            }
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
                    if !button.isArtworkOnly { button.mark = .symbol }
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
                if button.isArtworkOnly && button.title == "Bild" {
                    button.title = url.deletingPathExtension().lastPathComponent
                }
            } catch {
                artworkError = error.localizedDescription
            }
        }
    }

    private func chooseSound() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        guard let window = NSApp.keyWindow else { return }
        panel.beginSheetModal(for: window) { result in
            guard result == .OK else { return }
            draftSound = panel.url
            soundError = nil
        }
    }

    private func save() {
        guard (button.mark ?? .symbol) != .symbol || symbolAvailable else { return }
        var installedSound: DeckMediaFile?
        if let draftSound {
            do { installedSound = try DeckMediaStore.installSound(draftSound) }
            catch { soundError = error.localizedDescription; return }
        }
        do {
            if let imported, imported.artwork == button.artwork { try DeckArtworkStore.install(imported) }
            button.title = String(button.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
            button.symbol = symbolAvailable ? button.symbol.trimmingCharacters(in: .whitespacesAndNewlines) : "photo"
            if let installedSound { button.pressSound = installedSound }
            deck.save(button)
            deck.discardSoundIfUnused(installedSound)
            deck.discardArtworkIfUnused(imported?.artwork)
            dismiss()
        } catch {
            DeckMediaStore.remove(installedSound, kind: .sound)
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
            let defaults = deck.configuration.minecraftDefaults
            let controls = step.wrappedValue.minecraftControls(defaults: defaults)
            DisclosureGroup("Steuerung · Chat: \(controls.chatKey.title)") {
                MinecraftDeckControlFields(controls: Binding(
                    get: { step.wrappedValue.minecraftControls(defaults: defaults) },
                    set: { step.wrappedValue.updateMinecraftControls($0, defaults: defaults) }
                ))
                if step.wrappedValue.hasCustomMinecraftControls {
                    Button("Deck-Standard verwenden") { step.wrappedValue.resetMinecraftControls() }
                }
            }
        case .link: TextField("https://", text: step.value)
        case .prism:
            TextField("Ordnername der Instanz", text: step.value)
                .help("In Prism Launcher: Rechtsklick auf die Instanz → Instanzordner. Verwende den Namen des Ordners.")
        case .shortcut: TextField("Name des Kurzbefehls", text: step.value)
        case .wait: TextField("Sekunden (0,1–60, Dezimalpunkt)", text: step.value)
        case .clip, .screenshot, .pause, .shutdown, .restart, .logout: EmptyView()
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
