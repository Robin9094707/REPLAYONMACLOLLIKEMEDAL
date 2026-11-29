import AppKit
import Combine
import Carbon

@MainActor
final class DeckController: ObservableObject {
    static let shared = DeckController()
    static let buttonLimit = 96
    static let stepLimit = 32

    @Published var configuration: DeckConfiguration {
        didSet {
            if let data = try? JSONEncoder().encode(configuration) {
                UserDefaults.standard.set(data, forKey: Self.defaultsKey)
            }
            refreshServers()
            updateWidgetSampling()
            refreshLiveStatus()
        }
    }
    @Published private(set) var readings: [UUID: Reading] = [:]
    @Published private(set) var runs: [UUID: Run] = [:]
    @Published private(set) var widgetRequests: [UUID: Int] = [:]
    @Published private(set) var deckFullScreen = false

    struct Reading {
        let host: String
        let port: Int
        let players: MinecraftPlayers?

        var text: String {
            if let players { return "\(players.online)/\(players.max) online" }
            return "Nicht erreichbar"
        }
    }

    struct Run {
        let id: UUID
        var text: String
        var running: Bool
        var failed = false
    }

    private static let defaultsKey = "simplex.deck.configuration.v1"
    private var localVisible = false
    private var liveSampling: Task<Void, Never>?
    private var powerConfirmationOpen = false
    private var maintenance: Task<Void, Never>?
    private var queries: Set<UUID> = []
    private var lastQueries: [UUID: TimeInterval] = [:]
    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private init() {
        configuration = UserDefaults.standard.data(forKey: Self.defaultsKey)
            .flatMap { try? JSONDecoder().decode(DeckConfiguration.self, from: $0) } ?? DeckConfiguration()
    }

    func setVisible(_ visible: Bool) {
        guard localVisible != visible else { return }
        localVisible = visible
        if visible { refreshServers() }
        updateWidgetSampling()
        maintain()
        refreshLiveStatus()
    }

    func setDeckFullScreen(_ value: Bool) {
        if deckFullScreen != value { deckFullScreen = value }
    }

    private func updateWidgetSampling() {
        if localVisible && configuration.buttons.contains(where: { $0.widget?.usesSystemMonitor == true }) {
            SystemMonitor.shared.acquire("deck", perApp: false,
                                         gpu: configuration.buttons.contains { $0.widget == .gpu })
        } else {
            SystemMonitor.shared.release("deck")
        }
    }

    func save(_ item: DeckButton) {
        guard item.valid, item.steps.count <= Self.stepLimit else { return }
        if let index = configuration.buttons.firstIndex(where: { $0.id == item.id }) {
            let old = configuration.buttons[index]
            configuration.buttons[index] = item
            if old.artwork?.id != item.artwork?.id { discardArtworkIfUnused(old.artwork) }
            if old.pressSound != item.pressSound { discardSoundIfUnused(old.pressSound) }
        } else if configuration.buttons.count < Self.buttonLimit {
            configuration.buttons.append(item)
        }
    }

    func remove(_ id: UUID) {
        guard runs[id]?.running != true else { return }
        let removed = configuration.buttons.first { $0.id == id }
        configuration.buttons.removeAll { $0.id == id }
        discardArtworkIfUnused(removed?.artwork)
        discardSoundIfUnused(removed?.pressSound)
        widgetRequests[id] = nil
        readings[id] = nil
        lastQueries[id] = nil
        runs[id] = nil
    }

    func discardSoundIfUnused(_ sound: DeckMediaFile?) {
        guard let sound, !configuration.buttons.contains(where: { $0.pressSound == sound }) else { return }
        DeckMediaStore.remove(sound, kind: .sound)
    }

    func discardArtworkIfUnused(_ artwork: DeckArtwork?) {
        guard let artwork, !configuration.buttons.contains(where: { $0.artwork?.id == artwork.id }) else { return }
        DeckArtworkStore.remove(artwork)
    }

    func move(_ id: UUID, by offset: Int) {
        guard let from = configuration.buttons.firstIndex(where: { $0.id == id }),
              configuration.buttons.indices.contains(from + offset) else { return }
        var buttons = configuration.buttons
        let to = from + offset
        let source = buttons[from].position
        buttons[from].position = buttons[to].position
        buttons[to].position = source
        buttons.swapAt(from, to)
        configuration.buttons = buttons
    }

    func place(_ id: UUID, at position: DeckPosition, columns: Int) {
        guard let index = configuration.buttons.firstIndex(where: { $0.id == id }),
              DeckGridPlan.positions(for: configuration.buttons, columns: columns)[index] != position else { return }
        configuration.buttons = DeckGridPlan.moving(configuration.buttons, index: index, to: position, columns: columns)
    }

    func resetLayout() {
        configuration.buttons = configuration.buttons.map { button in
            var button = button
            button.position = nil
            return button
        }
    }

    func activate(_ button: DeckButton) {
        if let action = button.steps.first?.action, action.isPowerAction {
            confirmPowerAction(action, button: button)
            return
        }
        if let widget = button.widget {
            if widget.hasAction { DeckSoundPlayer.shared.play(button.pressSound) }
            activate(widget, for: button.id)
            return
        }
        if button.serverStatus {
            DeckSoundPlayer.shared.play(button.pressSound)
            refresh(button, force: true)
            return
        }
        guard !button.isArtworkOnly, runs[button.id]?.running != true else { return }
        DeckSoundPlayer.shared.play(button.pressSound)
        run(button)
    }

    private func confirmPowerAction(_ action: DeckAction, button: DeckButton) {
        guard button.valid, !powerConfirmationOpen, let window = NSApp.keyWindow else { return }
        let alert = NSAlert()
        alert.messageText = "\(action.title)?"
        alert.informativeText = "Sichere zuvor deine offenen Arbeiten."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Abbrechen")
        alert.addButton(withTitle: action.title)
        powerConfirmationOpen = true
        alert.beginSheetModal(for: window) { response in
            self.powerConfirmationOpen = false
            guard response == .alertSecondButtonReturn,
                  !InputInjector.isScreenLocked,
                  let current = self.configuration.buttons.first(where: { $0.id == button.id }),
                  current.steps.first?.action == action else { return }
            DeckSoundPlayer.shared.play(current.pressSound)
            self.run(current)
        }
    }

    private func maintain() {
        guard maintenance == nil, localVisible else { return }
        maintenance = Task { [weak self] in
            while let self {
                try? await Task.sleep(for: .seconds(3))
                guard self.localVisible else {
                    self.maintenance = nil
                    return
                }
                self.refreshServers()
                self.refreshLiveStatus()
            }
        }
    }

    private func refreshLiveStatus() {
        let visible = localVisible
        let widgets = configuration.buttons
        let sections = Set(widgets.filter { $0.widget == .live }.flatMap(\.displayedLiveSections))
        let music = visible && (widgets.contains { $0.widget == .music } || sections.contains(.music))
        let network = visible && sections.contains(.network)
        let notices = localVisible && sections.contains(.notifications)
        let sidecar = visible && (widgets.contains { $0.widget == .sidecar } || sections.contains(.sidecar))
        DeckLiveStatus.shared.setNetworkActive(network)
        guard visible, liveSampling == nil, music || network || notices || sidecar else { return }
        liveSampling = Task {
            await DeckLiveStatus.shared.sample(musicEnabled: configuration.musicMetadata == true, readMusic: music,
                                               readNetwork: network, readNotices: notices, readSidecar: sidecar)
            liveSampling = nil
        }
    }

    private func refreshServers() {
        guard localVisible else { return }
        for button in configuration.buttons where button.serverStatus { refresh(button) }
    }

    private func refresh(_ button: DeckButton, force: Bool = false) {
        guard button.valid, !queries.contains(button.id) else { return }
        let interval: TimeInterval = force ? 2 : 20
        if let last = lastQueries[button.id], uptime - last < interval,
           readings[button.id].map({ $0.host == button.serverHost && $0.port == button.port }) ?? true {
            return
        }
        queries.insert(button.id)
        lastQueries[button.id] = uptime
        Task {
            let players = await MinecraftStatusQuery.players(host: button.serverHost, port: button.port)
            queries.remove(button.id)
            guard let latest = configuration.buttons.first(where: { $0.id == button.id }), latest.serverStatus else { return }
            guard latest.serverHost == button.serverHost, latest.port == button.port else {
                lastQueries[button.id] = nil
                refresh(latest)
                return
            }
            readings[button.id] = Reading(host: button.serverHost, port: button.port, players: players)
        }
    }

    func reading(for button: DeckButton) -> Reading? {
        guard let reading = readings[button.id], reading.host == button.serverHost, reading.port == button.port else {
            return nil
        }
        return reading
    }

    private func activate(_ widget: DeckWidget, for id: UUID) {
        if widget == .replay && AppState.shared.canSaveClip { AppState.shared.saveClip() }
        if widget == .script { widgetRequests[id, default: 0] &+= 1 }
    }

    func scriptMetrics() -> DeckScriptEngine.Metrics {
        let app = AppState.shared
        let system = SystemMonitor.shared.snapshot
        let server = configuration.buttons.first { $0.serverStatus && $0.serverHost.lowercased() == "simplexsmp.eu" }
        let count = server.flatMap { reading(for: $0)?.players }
        return DeckScriptEngine.Metrics(
            cpuPercent: Int(system.cpuUsage * 100), memoryPercent: Int(system.memoryFraction * 100),
            diskFreeGB: Double(system.diskFree) / 1_000_000_000, replaySeconds: Int(app.bufferedSeconds),
            recording: ScreenRecorder.shared.isRecording, time: Date.now.timeIntervalSince1970,
            simplexSMP: count.map { .init(online: $0.online, max: $0.max) }
        )
    }

    private func run(_ button: DeckButton) {
        guard button.valid, !button.isArtworkOnly, runs[button.id]?.running != true else { return }
        let id = UUID()
        let total = button.steps.count
        let minecraftDefaults = configuration.minecraftDefaults
        runs[button.id] = Run(id: id, text: "Startet …", running: true)
        Task {
            do {
                for (index, step) in button.steps.enumerated() {
                    runs[button.id]?.text = total > 1 ? "\(index + 1)/\(total) · \(step.action.title)" : step.action.title
                    try await perform(step, minecraftDefaults: minecraftDefaults)
                }
                let text = button.steps.allSatisfy { $0.action == .minecraft } ? "Befehle gesendet" : "Ausgeführt"
                runs[button.id] = Run(id: id, text: text, running: false)
            } catch {
                let text = (error as? StepError)?.message ?? (error as? LocalizedError)?.errorDescription ?? "Aktion fehlgeschlagen"
                runs[button.id] = Run(id: id, text: text, running: false, failed: true)
            }
        }
    }

    private struct StepError: Error { let message: String }

    private func perform(_ step: DeckStep, minecraftDefaults: MinecraftDeckControls) async throws {
        let input = step.input
        switch step.action {
        case .app:
            let url = URL(fileURLWithPath: input)
            guard FileManager.default.fileExists(atPath: url.path) else { throw StepError(message: "App wurde nicht gefunden") }
            do {
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } catch { throw StepError(message: "App ließ sich nicht öffnen") }
        case .link:
            guard let url = URL(string: input), NSWorkspace.shared.open(url) else {
                throw StepError(message: "Webseite ließ sich nicht öffnen")
            }
        case .prism:
            let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.prismlauncher.PrismLauncher")
                ?? ["/Applications/Prism Launcher.app", "/Applications/PrismLauncher.app",
                    NSHomeDirectory() + "/Applications/Prism Launcher.app",
                    NSHomeDirectory() + "/Applications/PrismLauncher.app"]
                    .map(URL.init(fileURLWithPath:))
                    .first { FileManager.default.fileExists(atPath: $0.path) }
            guard let installed, let executable = Bundle(url: installed)?.executableURL else {
                throw StepError(message: "Prism Launcher wurde nicht gefunden")
            }
            try await process(executable, arguments: ["--launch", input], wait: false)
        case .script:
            let file = URL(fileURLWithPath: input)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
                throw StepError(message: "Skriptdatei wurde nicht gefunden")
            }
            let interpreter: String?
            switch file.pathExtension.lowercased() {
            case "scpt", "applescript": interpreter = "/usr/bin/osascript"
            case "sh" where !FileManager.default.isExecutableFile(atPath: file.path): interpreter = "/bin/bash"
            case "zsh" where !FileManager.default.isExecutableFile(atPath: file.path): interpreter = "/bin/zsh"
            default: interpreter = nil
            }
            let executable = interpreter.map(URL.init(fileURLWithPath:)) ?? file
            let arguments = (step.scriptArguments ?? "").split(whereSeparator: \.isNewline).map(String.init)
            try await process(executable, arguments: (interpreter == nil ? [] : [file.path]) + arguments,
                              directory: file.deletingLastPathComponent())
        case .shell:
            try await process(URL(fileURLWithPath: "/bin/zsh"), arguments: ["-c", input],
                              directory: FileManager.default.homeDirectoryForCurrentUser)
        case .minecraft:
            try await MinecraftDeckRunner.shared.run(step, defaults: minecraftDefaults)
        case .shortcut:
            try await process(URL(fileURLWithPath: "/usr/bin/shortcuts"), arguments: ["run", input])
        case .wait:
            if let duration = Double(input) { try await Task.sleep(for: .seconds(duration)) }
        case .clip:
            guard AppState.shared.canSaveClip else { throw StepError(message: "Noch kein Clip im Puffer") }
            AppState.shared.saveClip()
        case .screenshot:
            guard AppState.shared.isRecording else { throw StepError(message: "Keine Spielaufnahme aktiv") }
            AppState.shared.takeScreenshot()
        case .pause:
            AppState.shared.togglePause()
        case .shutdown, .restart, .logout:
            let eventID: AEEventID = switch step.action {
            case .restart: AEEventID(kAEShowRestartDialog)
            case .shutdown: AEEventID(kAEShowShutdownDialog)
            default: AEEventID(kAELogOut)
            }
            let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow")
            let event = NSAppleEventDescriptor.appleEvent(withEventClass: AEEventClass(kCoreEventClass), eventID: eventID,
                                               targetDescriptor: target, returnID: -1, transactionID: 0)
            _ = try event.sendEvent(options: [.noReply, .canInteract], timeout: 2)
        }
    }

    private func process(_ executable: URL, arguments: [String], directory: URL? = nil, wait: Bool = true) async throws {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            let status: Int32 = try await withCheckedThrowingContinuation { continuation in
                if wait { process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) } }
                do {
                    try process.run()
                    if !wait { continuation.resume(returning: 0) }
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                }
            }
            if status != 0 { throw StepError(message: "Prozess endete mit Code \(status)") }
        } catch let error as StepError {
            throw error
        } catch {
            throw StepError(message: "Prozess ließ sich nicht starten")
        }
    }
}
