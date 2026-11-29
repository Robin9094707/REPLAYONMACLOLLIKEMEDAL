import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor
struct DeckView: View {
    @ObservedObject private var deck = DeckController.shared
    @ObservedObject private var remote = RemoteAgent.shared
    @State private var editing: DeckButton?
    @State private var editMode = false
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(.white.opacity(0.06))
            ScrollView {
                if deck.configuration.buttons.isEmpty {
                    ContentUnavailableView("Keine Tasten", systemImage: "square.grid.3x3",
                                           description: Text("Mit „Taste hinzufügen“ legst du dein erstes Makro an."))
                        .frame(maxWidth: .infinity, minHeight: 260)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 240), spacing: 13)], spacing: 13) {
                        ForEach(deck.configuration.buttons) { tile($0) }
                    }
                    .padding(24)
                }
            }
        }
        .foregroundStyle(.white)
        .background(Color(red: 0.065, green: 0.085, blue: 0.12))
        .preferredColorScheme(.dark)
        .frame(minWidth: 430, minHeight: 280)
        .onAppear { deck.setVisible(true) }
        .onDisappear { deck.setVisible(false) }
        .sheet(item: $editing) { button in DeckButtonEditor(button: button) }
        .sheet(isPresented: $showSettings) {
            VStack(alignment: .trailing) {
                DeckSettingsView().frame(minWidth: 510)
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

    private var header: some View {
        HStack(spacing: 16) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.system(size: 26))
                .foregroundStyle(.cyan)
                .frame(width: 51, height: 51)
                .background(.cyan.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                Text("Simplex Deck").font(.system(.title2, design: .rounded, weight: .bold))
                Text(connectionLabel).font(.caption).foregroundStyle(deck.ipadCount > 0 ? Color.green : .secondary)
            }
            Spacer()
            Button { showSettings = true } label: { Label("Einstellungen", systemImage: "slider.horizontal.3").labelStyle(.iconOnly) }
                .help("Deck-Einstellungen")
            Toggle("Bearbeiten", isOn: $editMode).toggleStyle(.button)
            Button("Taste hinzufügen", systemImage: "plus") { editing = DeckButton() }
                .buttonStyle(.borderedProminent)
                .disabled(deck.configuration.buttons.count >= DeckController.buttonLimit)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 17)
    }

    private var connectionLabel: String {
        if !deck.configuration.ipadEnabled { return "iPad-Deck deaktiviert" }
        if remote.state != .connected { return "Remote-Verbindung fehlt" }
        if deck.ipadCount == 0 { return "Warte auf Simplex Remote am iPad" }
        return deck.ipadCount == 1 ? "1 iPad erreichbar" : "\(deck.ipadCount) iPads erreichbar"
    }

    private func tile(_ button: DeckButton) -> some View {
        let color = button.color.tint
        let reading = deck.reading(for: button)
        let run = deck.runs[button.id]
        let disabled = !button.serverStatus && run?.running == true
        return Button {
            if editMode { editing = button } else { deck.activate(button) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: button.symbol).foregroundStyle(color).font(.title2.weight(.semibold))
                    Spacer()
                    if run?.running == true {
                        ProgressView().controlSize(.small)
                    } else if button.serverStatus {
                        Circle().fill(reading?.players == nil ? Color.gray : .green).frame(width: 7, height: 7)
                    } else if editMode {
                        Image(systemName: "pencil").foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 5)
                Text(button.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                if let text = button.serverStatus ? reading?.text ?? "Status wird geladen …" : run?.text {
                    Text(text).font(.caption.monospacedDigit()).foregroundStyle(run?.failed == true ? Color.orange : .secondary)
                        .lineLimit(2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 105, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 15)
                    .fill(LinearGradient(colors: [color.opacity(0.19), .white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(color.opacity(0.30)) }
            .contentShape(RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .disabled(disabled && !editMode)
        .contextMenu {
            Button("Bearbeiten", systemImage: "pencil") { editing = button }
            Button("Nach vorne", systemImage: "arrow.left") { deck.move(button.id, by: -1) }
            Button("Nach hinten", systemImage: "arrow.right") { deck.move(button.id, by: 1) }
            Button("Duplizieren", systemImage: "plus.square.on.square") {
                var copy = button
                copy.id = UUID()
                editing = copy
            }.disabled(deck.configuration.buttons.count >= DeckController.buttonLimit)
            Button("Entfernen", systemImage: "trash", role: .destructive) { deck.remove(button.id) }
                .disabled(run?.running == true)
        }
    }
}

@MainActor
struct DeckSettingsView: View {
    @ObservedObject private var deck = DeckController.shared
    @ObservedObject private var remote = RemoteAgent.shared

    var body: some View {
        Form {
            Section {
                Toggle("Deck auf gekoppelten iPads freigeben", isOn: $deck.configuration.ipadEnabled)
                Picker("Beim Start eines Makros am Mac", selection: $deck.configuration.sharing) {
                    ForEach(DeckSharing.allCases) { mode in Text(mode.title).tag(mode) }
                }.disabled(!deck.configuration.ipadEnabled)
                Toggle("Beim Teilen den Mac-Bildschirm kurz spiegeln", isOn: $deck.configuration.shareScreen)
                    .disabled(!deck.configuration.ipadEnabled || deck.configuration.sharing == .never)
            } header: {
                Text("iPad & Makros")
            } footer: {
                Text("Öffne Simplex Remote auf deinem gekoppelten iPad. Bei mehreren Macs wählst du dort den gewünschten Mac. Ist das iPad nicht erreichbar, läuft das Makro am Mac weiter.")
            }
            if remote.state != .connected {
                Section {
                    Button("Remote-Einstellungen öffnen") { WindowManager.shared.showSettings(tab: .remote) }
                } footer: {
                    Text("Das iPad-Deck verwendet die vorhandene Remote-Verbindung. Aktiviere dort die Fernsteuerung.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(idealHeight: 280)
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
                Section("Taste") {
                    TextField("Name", text: $button.title)
                    Picker("Symbol", selection: $button.symbol) {
                        ForEach(DeckButton.symbols, id: \.self) { symbol in
                            Label(symbol, systemImage: symbol).tag(symbol)
                        }
                    }
                    Picker("Farbe", selection: $button.color) {
                        ForEach(DeckColor.allCases) { color in Label(color.title, systemImage: "circle.fill").foregroundStyle(color.tint).tag(color) }
                    }
                    Picker("Funktion", selection: $button.serverStatus) {
                        Text("Aktion / Makro").tag(false)
                        Text("Minecraft-Spielerstatus").tag(true)
                    }
                }
                if button.serverStatus {
                    Section("Minecraft Java") {
                        TextField("Serveradresse", text: $button.host, prompt: Text("simplexsmp.eu"))
                        TextField("Port", value: $button.port, format: .number.grouping(.never))
                    }
                } else {
                    Section("Makro-Schritte") {
                        ForEach($button.steps) { $step in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Picker("Aktion", selection: $step.action) {
                                        ForEach(DeckAction.allCases) { action in Text(action.title).tag(action) }
                                    }
                                    .labelsHidden()
                                    .onChange(of: step.action) { _, _ in step.value = "" }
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
                    if button.steps.contains(where: { $0.action == .script || $0.action == .shortcut }) {
                        Section {
                            Toggle("Diese Taste auch vom iPad ausführen lassen", isOn: $button.allowRemoteScripts)
                        } footer: {
                            Text("Skripte und Kurzbefehle laufen mit deinen Benutzerrechten auf dem Mac.")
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
        .frame(width: 570, height: 510)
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
