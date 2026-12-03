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
            reopenDeckWhenMonitorReturns = false
            layoutScreen = nil
            layoutTask?.cancel()
            stopAttempt()
            status = deviceName.isEmpty ? "iPad auswählen" : "Bereit"
        }
    }
    @Published var automaticallyConnect: Bool {
        didSet {
            defaults.set(automaticallyConnect, forKey: "deck.sidecar.automatic")
            if automaticallyConnect { scheduleAutomaticConnection() } else { stopAttempt() }
        }
    }
    @Published var fullScreen: Bool {
        didSet { defaults.set(fullScreen, forKey: "deck.sidecar.fullScreen") }
    }
    @Published var restoreLayout: Bool {
        didSet {
            defaults.set(restoreLayout, forKey: "deck.sidecar.restoreLayout")
            layoutTask?.cancel()
            layoutScreen = nil
            if restoreLayout { screensChanged() }
        }
    }
    @Published private(set) var layoutStatus = ""
    @Published private(set) var devices: [String] = []
    @Published private(set) var displays: [String] = []
    @Published private(set) var status = "iPad auswählen"

    private var rememberedDisplayName: String {
        get { defaults.string(forKey: "deck.sidecar.display") ?? "" }
        set { defaults.set(newValue, forKey: "deck.sidecar.display") }
    }
    private struct DisplayPosition: Codable {
        var anchorUUID: String?
        var anchorName: String
        var x: Int32
        var y: Int32
    }

    private var layoutTask: Task<Void, Never>?
    private var layoutScreen: CGDirectDisplayID?
    private var layoutKey: String { "deck.sidecar.position." + targetName.lowercased() }
    private var savedPosition: DisplayPosition? {
        defaults.data(forKey: layoutKey).flatMap { try? JSONDecoder().decode(DisplayPosition.self, from: $0) }
    }
    private var generation = 0
    private var observed: [Any] = []
    private var attempt: Task<Void, Never>?
    private var presentedDisplay: CGDirectDisplayID?
    private var deckClosedByUser = false
    private var reopenDeckWhenMonitorReturns = false
    private var pendingDisplayIDs: Set<CGDirectDisplayID>?
    private var confirmedConnection = false
    private var targetName: String { deviceName.trimmingCharacters(in: .whitespacesAndNewlines) }

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["deck.sidecar.automatic": true, "deck.sidecar.fullScreen": true, "deck.sidecar.restoreLayout": true])
        deviceName = defaults.string(forKey: "deck.sidecar.device") ?? ""
        automaticallyConnect = defaults.bool(forKey: "deck.sidecar.automatic")
        fullScreen = defaults.bool(forKey: "deck.sidecar.fullScreen")
        restoreLayout = defaults.bool(forKey: "deck.sidecar.restoreLayout")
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
        layoutScreen = nil
        _ = openDeck()
    }

    private func refreshDisplays() {
        let names = extendedDisplays.map(\.localizedName)
        displays = names.filter { name in names.filter { $0 == name }.count == 1 }
    }

    // Returns whether the menu command should open the regular Mac window.
    func openDeck() -> Bool {
        deckClosedByUser = false
        if let screen = targetScreen() {
            showWhenReady(on: screen, force: true)
            return false
        }
        if isSidecarConnected {
            reopenDeckWhenMonitorReturns = true
            return false
        }
        if automaticallyConnect && !targetName.isEmpty && attempt == nil {
            connectNow()
        }
        return NSScreen.screens.contains { screen in
            screen.deckDisplayID.map(isUsableMonitor) ?? false
        }
    }

    func closedDeck() {
        deckClosedByUser = true
        reopenDeckWhenMonitorReturns = false
        presentedDisplay = nil
    }

    func connectNow() {
        deckClosedByUser = false
        connect(forceDeck: true)
    }

    private func connect(forceDeck: Bool) {
        stopAttempt()
        guard !targetName.isEmpty else {
            status = "Wähle dein iPad in den Deck-Einstellungen"
            return
        }
        if let screen = targetScreen() {
            showWhenReady(on: screen, force: forceDeck)
            return
        }
        guard !InputInjector.isScreenLocked else {
            status = "Entsperre den Mac für Sidecar"
            return
        }
        status = "Suche „\(targetName)“ …"
        let current = generation
        attempt = Task {
            await connect(expected: current, forceDeck: forceDeck)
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
                    connect(forceDeck: false)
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

    private func connect(expected: Int, forceDeck: Bool) async {
        guard SXSidecar.isAvailable() else {
            status = "Automatisches Verbinden ist auf diesem macOS nicht verfügbar"
            return
        }
        for iteration in 0..<24 {
            guard !Task.isCancelled, generation == expected else { return }
            if let screen = targetScreen() {
                showWhenReady(on: screen, force: forceDeck)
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
        !targetName.isEmpty && SXSidecar.connectedDeviceNames().contains {
            $0.localizedCaseInsensitiveCompare(targetName) == .orderedSame
        }
    }

    private var extendedDisplays: [NSScreen] {
        NSScreen.screens.filter { screen in
            guard let id = screen.deckDisplayID else { return false }
            return id != RemoteAgent.shared.virtualDisplayID &&
                CGDisplayIsBuiltin(id) == 0 && CGDisplayIsInMirrorSet(id) == 0
        }
    }

    private func isUsableMonitor(_ id: CGDirectDisplayID) -> Bool {
        // Core Graphics uses model 'virt' for the fallback framebuffer on a headless Mac.
        CGDisplayIsActive(id) != 0 && CGDisplayModelNumber(id) != 0x76697274 &&
            id != RemoteAgent.shared.virtualDisplayID
    }

    func canPlaceDeck(on id: CGDirectDisplayID) -> Bool {
        guard CGDisplayIsActive(id) != 0, CGDisplayIsInMirrorSet(id) == 0 else { return false }
        return NSScreen.screens.contains { screen in
            guard let other = screen.deckDisplayID, other != id else { return false }
            return isUsableMonitor(other)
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
            showWhenReady(on: screen, force: false)
        } else {
            layoutTask?.cancel()
            layoutScreen = nil
            if presentedDisplay != nil || isSidecarConnected {
                presentedDisplay = nil
                WindowManager.shared.hideDeckForDisplayChange()
                status = isSidecarConnected ? "Sidecar verbunden · Deck braucht einen separaten Bildschirm" : "Sidecar getrennt"
            }
        }
    }

    private func showWhenReady(on screen: NSScreen, force: Bool) {
        guard let id = screen.deckDisplayID else { return }
        let shouldShow = !deckClosedByUser &&
            (force || automaticallyConnect || pendingDisplayIDs != nil || reopenDeckWhenMonitorReturns)
        guard canPlaceDeck(on: id) else {
            reopenDeckWhenMonitorReturns = shouldShow || presentedDisplay != nil
            pendingDisplayIDs = nil
            layoutTask?.cancel()
            layoutScreen = nil
            presentedDisplay = nil
            status = "Sidecar · \(screen.localizedName) · Deck wartet auf einen weiteren Monitor"
            WindowManager.shared.hideDeckForDisplayChange()
            return
        }
        guard restoreLayout, confirmedConnection || isSidecarConnected else {
            if shouldShow { show(on: screen, force: force) }
            return
        }

        // Resolve the screen again after WindowServer finishes attaching or moving it.
        // Restore before placing the Deck, which may enter native fullscreen.
        layoutTask?.cancel()
        layoutTask = Task {
            do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
            guard let current = targetScreen(), current.deckDisplayID == id, canPlaceDeck(on: id),
                  confirmedConnection || isSidecarConnected else { return }
            if layoutScreen != id, let position = savedPosition {
                if restore(position, on: id) { layoutScreen = id }
            } else {
                savePosition(of: id)
                layoutScreen = id
            }
            if shouldShow && !deckClosedByUser {
                let updated = NSScreen.screens.first { $0.deckDisplayID == id } ?? current
                show(on: updated, force: force)
            }
        }
    }

    var hasSavedPosition: Bool { savedPosition != nil }

    func saveCurrentPosition() {
        guard isSidecarConnected, let id = targetScreen()?.deckDisplayID else {
            layoutStatus = "Verbinde das iPad als separaten Bildschirm."
            return
        }
        layoutTask?.cancel()
        savePosition(of: id)
        layoutScreen = id
    }

    func forgetPosition() {
        layoutTask?.cancel()
        defaults.removeObject(forKey: layoutKey)
        layoutScreen = nil
        layoutStatus = "Gespeicherte Anordnung gelöscht"
    }

    private func savePosition(of id: CGDirectDisplayID) {
        let target = CGDisplayBounds(id)
        let neighbors = NSScreen.screens.compactMap { screen -> (NSScreen, CGFloat)? in
            guard let other = screen.deckDisplayID, other != id, isUsableMonitor(other),
                  CGDisplayIsInMirrorSet(other) == 0 else { return nil }
            let rect = CGDisplayBounds(other)
            let y = min(target.maxY, rect.maxY) - max(target.minY, rect.minY)
            let x = min(target.maxX, rect.maxX) - max(target.minX, rect.minX)
            let verticalEdge = abs(target.minX - rect.maxX) < 1 || abs(target.maxX - rect.minX) < 1
            let horizontalEdge = abs(target.minY - rect.maxY) < 1 || abs(target.maxY - rect.minY) < 1
            let overlap = max(verticalEdge ? y : 0, horizontalEdge ? x : 0)
            return overlap > 0 ? (screen, overlap) : nil
        }
        guard let screen = neighbors.max(by: { $0.1 < $1.1 })?.0,
              let other = screen.deckDisplayID, id != CGMainDisplayID() else { return }
        let anchor = CGDisplayBounds(other)
        let placement = DisplayPosition(anchorUUID: displayUUID(other), anchorName: screen.localizedName,
                                        x: Int32(target.minX - anchor.minX), y: Int32(target.minY - anchor.minY))
        if let data = try? JSONEncoder().encode(placement) {
            defaults.set(data, forKey: layoutKey)
            layoutStatus = "Anordnung gespeichert · neben „\(placement.anchorName)“"
        }
    }

    private func displayUUID(_ id: CGDirectDisplayID) -> String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(kCFAllocatorDefault, uuid) as String
    }

    private func restore(_ position: DisplayPosition, on id: CGDirectDisplayID) -> Bool {
        guard id != CGMainDisplayID() else {
            layoutStatus = "Wähle am Mac einen anderen Hauptbildschirm."
            return false
        }
        let screens = NSScreen.screens.filter { screen in
            guard let other = screen.deckDisplayID, other != id else { return false }
            return isUsableMonitor(other)
        }
        let byUUID = screens.first {
            guard let anchor = $0.deckDisplayID, let uuid = position.anchorUUID else { return false }
            return displayUUID(anchor) == uuid
        }
        let byName = screens.filter { $0.localizedName == position.anchorName }
        guard let anchor = (byUUID ?? (byName.count == 1 ? byName.first : nil))?.deckDisplayID else {
            layoutStatus = "„\(position.anchorName)“ fehlt · Anordnung bleibt gespeichert"
            return false
        }
        let origin = CGDisplayBounds(anchor).origin
        let x = Int32(origin.x) + position.x
        let y = Int32(origin.y) + position.y
        let current = CGDisplayBounds(id).origin
        if Int32(current.x) == x && Int32(current.y) == y {
            layoutStatus = "Gespeicherte Anordnung aktiv"
            return true
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            layoutStatus = "macOS konnte die Anordnung gerade nicht ändern."
            return false
        }
        guard CGConfigureDisplayOrigin(config, id, x, y) == .success else {
            CGCancelDisplayConfiguration(config)
            layoutStatus = "macOS hat die gespeicherte Position abgelehnt."
            return false
        }
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
            layoutStatus = "macOS konnte die gespeicherte Position gerade nicht übernehmen."
            return false
        }
        layoutStatus = "Gespeicherte Anordnung wiederhergestellt"
        return true
    }

    private func show(on screen: NSScreen, force: Bool) {
        guard !deckClosedByUser, let id = screen.deckDisplayID, canPlaceDeck(on: id) else { return }
        pendingDisplayIDs = nil
        reopenDeckWhenMonitorReturns = false
        status = "Sidecar · \(screen.localizedName)"
        guard force || presentedDisplay != id else { return }
        presentedDisplay = id
        WindowManager.shared.placeDeck(on: screen, fullScreen: fullScreen)
    }
}

extension NSScreen {
    var deckDisplayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
