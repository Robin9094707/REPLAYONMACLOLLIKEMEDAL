import AppKit
import Combine
import VirtualDisplayBridge

@MainActor
final class DeckSidecar: ObservableObject {
    static let shared = DeckSidecar()
    private let defaults = UserDefaults.standard

    @Published var deviceName: String {
        didSet {
            guard oldValue != deviceName else { return }
            defaults.set(deviceName, forKey: "deck.sidecar.device")
            rememberedDisplayName = ""
            stopAttempt()
            status = deviceName.isEmpty ? "iPad auswählen" : "Bereit"
        }
    }
    @Published var automaticallyConnect: Bool {
        didSet {
            defaults.set(automaticallyConnect, forKey: "deck.sidecar.automatic")
            if !automaticallyConnect { stopAttempt() }
        }
    }
    @Published var fullScreen: Bool {
        didSet { defaults.set(fullScreen, forKey: "deck.sidecar.fullScreen") }
    }
    @Published private(set) var devices: [String] = []
    @Published private(set) var displays: [String] = []
    @Published private(set) var status = "iPad auswählen"

    private var rememberedDisplayName: String {
        get { defaults.string(forKey: "deck.sidecar.display") ?? "" }
        set { defaults.set(newValue, forKey: "deck.sidecar.display") }
    }
    private var generation = 0
    private var observed: [Any] = []
    private var attempt: Task<Void, Never>?
    private var presentedDisplay: CGDirectDisplayID?
    private var deckClosedByUser = false
    private var pendingDisplayIDs: Set<CGDirectDisplayID>?
    private var confirmedConnection = false
    private var targetName: String { deviceName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["deck.sidecar.automatic": true, "deck.sidecar.fullScreen": true])
        deviceName = defaults.string(forKey: "deck.sidecar.device") ?? ""
        automaticallyConnect = defaults.bool(forKey: "deck.sidecar.automatic")
        fullScreen = defaults.bool(forKey: "deck.sidecar.fullScreen")
    }

    func start() {
        guard observed.isEmpty else { return }
        observed.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in DeckSidecar.shared.screensChanged() } })
        observed.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in Task { @MainActor in DeckSidecar.shared.scheduleAutomaticConnection() } })
        scheduleAutomaticConnection()
    }

    func refreshDevices() {
        devices = Array(Set(SXSidecar.deviceNames() + SXSidecar.connectedDeviceNames()))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        refreshDisplays()
    }

    func useDisplay(named name: String) {
        guard !targetName.isEmpty, extendedDisplays.filter({ $0.localizedName == name }).count == 1 else { return }
        rememberedDisplayName = name
        openDeck()
    }

    private func refreshDisplays() {
        let names = extendedDisplays.map(\.localizedName)
        displays = names.filter { name in names.filter { $0 == name }.count == 1 }
    }

    func openDeck() {
        deckClosedByUser = false
        if let screen = targetScreen() {
            show(on: screen, force: true)
        } else if automaticallyConnect && !targetName.isEmpty && attempt == nil {
            connectNow()
        }
    }

    func closedDeck() { deckClosedByUser = true }

    func connectNow() {
        deckClosedByUser = false
        stopAttempt()
        guard !targetName.isEmpty else {
            status = "Wähle dein iPad in den Deck-Einstellungen"
            return
        }
        if let screen = targetScreen() {
            show(on: screen, force: true)
            return
        }
        guard !InputInjector.isScreenLocked else {
            status = "Entsperre den Mac für Sidecar"
            return
        }
        status = "Suche „\(targetName)“ …"
        let current = generation
        attempt = Task {
            await connect(expected: current)
            if current == generation { attempt = nil }
        }
    }

    private func scheduleAutomaticConnection() {
        guard automaticallyConnect, !targetName.isEmpty else { return }
        stopAttempt()
        let current = generation
        attempt = Task {
            for _ in 0..<15 {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, current == generation else { return }
                if !InputInjector.isScreenLocked {
                    attempt = nil
                    connectNow()
                    return
                }
            }
            attempt = nil
        }
    }

    private func stopAttempt() {
        generation += 1
        attempt?.cancel()
        attempt = nil
        pendingDisplayIDs = nil
        confirmedConnection = false
    }

    private func connect(expected: Int) async {
        guard SXSidecar.isAvailable() else {
            status = "Automatisches Verbinden ist auf diesem macOS nicht verfügbar"
            return
        }
        for iteration in 0..<24 {
            guard !Task.isCancelled, generation == expected else { return }
            if let screen = targetScreen() {
                show(on: screen, force: false)
                return
            }
            if pendingDisplayIDs == nil {
                if isSidecarConnected {
                    status = "Warte auf einen erweiterten iPad-Bildschirm"
                } else if iteration < 9 {
                    pendingDisplayIDs = Set(NSScreen.screens.compactMap(\.deckDisplayID))
                    let started = SXSidecar.connect(to: targetName) { error in
                        let detail = error?.localizedDescription
                        Task { @MainActor in DeckSidecar.shared.connectionFinished(detail, expected: expected) }
                    }
                    if started { status = "Verbinde „\(targetName)“ …" }
                    else { pendingDisplayIDs = nil }
                }
            }
            try? await Task.sleep(for: .milliseconds(800))
        }
        guard generation == expected, !Task.isCancelled else { return }
        pendingDisplayIDs = nil
        status = isSidecarConnected ? "Wähle für das iPad „Als separaten Bildschirm verwenden“" : "„\(targetName)“ ist gerade nicht erreichbar"
    }

    private func connectionFinished(_ detail: String?, expected: Int) {
        guard expected == generation, pendingDisplayIDs != nil else { return }
        if let detail {
            DiagnosticsLog.write("sidecar connection: \(detail)")
            status = "Sidecar konnte nicht verbinden · im Kontrollzentrum versuchen"
            stopAttempt()
        } else {
            confirmedConnection = true
            screensChanged()
        }
    }

    var connectionLabel: String {
        guard !targetName.isEmpty else { return "Kein iPad ausgewählt" }
        return isSidecarConnected ? "\(targetName) verbunden" : "\(targetName) getrennt"
    }

    private var isSidecarConnected: Bool {
        SXSidecar.connectedDeviceNames().contains { $0.localizedCaseInsensitiveCompare(targetName) == .orderedSame }
    }

    private var extendedDisplays: [NSScreen] {
        NSScreen.screens.filter { screen in
            guard let id = screen.deckDisplayID else { return false }
            return CGDisplayIsBuiltin(id) == 0 && CGDisplayIsInMirrorSet(id) == 0
        }
    }

    private func targetScreen() -> NSScreen? {
        guard !targetName.isEmpty else { return nil }
        let candidates = extendedDisplays
        let matches = candidates.filter {
            $0.localizedName.localizedCaseInsensitiveCompare(targetName) == .orderedSame || $0.localizedName == rememberedDisplayName
        }
        if matches.count == 1 { return matches[0] }

        // Name and EDID can differ. A newly extended display is adopted only during our
        // connection attempt and after the selected device appears in Sidecar's connected list.
        if let previous = pendingDisplayIDs, confirmedConnection || isSidecarConnected {
            let added = candidates.filter { $0.deckDisplayID.map { !previous.contains($0) } ?? false }
            if added.count == 1 {
                rememberedDisplayName = added[0].localizedName
                return added[0]
            }
        }
        return nil
    }

    private func screensChanged() {
        refreshDisplays()
        guard !targetName.isEmpty else { return }
        if let screen = targetScreen() {
            if (automaticallyConnect || pendingDisplayIDs != nil) && !deckClosedByUser { show(on: screen, force: false) }
        } else if presentedDisplay != nil {
            presentedDisplay = nil
            status = "Sidecar getrennt"
        }
    }

    private func show(on screen: NSScreen, force: Bool) {
        guard !deckClosedByUser, let id = screen.deckDisplayID else { return }
        pendingDisplayIDs = nil
        status = "Sidecar · \(screen.localizedName)"
        guard force || presentedDisplay != id else { return }
        presentedDisplay = id
        WindowManager.shared.placeDeck(on: screen, fullScreen: fullScreen)
    }
}

private extension NSScreen {
    var deckDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
