import AppKit
import SwiftUI

enum SettingsTab: Int, CaseIterable {
    case general, recording, hotkeys, games, windows, keyboard, system, remote, storage, clips, deck

    var title: String {
        switch self {
        case .general: return "Allgemein"
        case .recording: return "Aufnahme"
        case .hotkeys: return "Tastenkürzel"
        case .games: return "Spiele"
        case .windows: return "Fenster"
        case .keyboard: return "Tastatur"
        case .system: return "System"
        case .remote: return "Remote"
        case .storage: return "Speicher"
        case .clips: return "Clips"
        case .deck: return "Deck"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .recording: return "record.circle"
        case .hotkeys: return "keyboard"
        case .games: return "gamecontroller"
        case .windows: return "macwindow.on.rectangle"
        case .keyboard: return "command"
        case .system: return "cpu"
        case .remote: return "iphone.radiowaves.left.and.right"
        case .storage: return "externaldrive"
        case .clips: return "film.stack"
        case .deck: return "square.grid.3x3.fill"
        }
    }
}

/// Native AppKit windows (toolbar-style preferences like the system apps).
@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    static let shared = WindowManager()

    private var settingsWindow: NSWindow?
    private var settingsTabs: NSTabViewController?
    private var onboardingWindow: NSWindow?
    private var taskManagerWindow: NSWindow?
    private var cleanerWindow: NSWindow?
    private var clipboardWindow: NSWindow?
    private var clipboardTarget: NSRunningApplication?
    private var deckWindow: NSWindow?
    private var pendingDeckPlacement: (displayID: CGDirectDisplayID, fullScreen: Bool)?
    private var hidingDeckForDisplayChange = false
    private var deckFrameBeforeMaximize: NSRect?

    private func inject<V: View>(_ view: V) -> some View {
        let state = AppState.shared
        return view
            .environmentObject(state)
            .environmentObject(state.settings)
            .environmentObject(state.detector)
            .environmentObject(state.storage)
            .environmentObject(state.library)
    }

    func showSettings(tab: SettingsTab? = nil) {
        if settingsWindow == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            for item in SettingsTab.allCases {
                let controller = NSHostingController(rootView: AnyView(inject(settingsView(for: item))))
                controller.sizingOptions = []
                controller.preferredContentSize = NSSize(width: 920, height: 600)
                let tabItem = NSTabViewItem(viewController: controller)
                tabItem.label = item.title
                tabItem.image = NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.title)
                tabs.addTabViewItem(tabItem)
            }
            let window = NSWindow(contentViewController: tabs)
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.toolbarStyle = .preference
            window.title = "Simplex Suite"
            window.setContentSize(NSSize(width: 920, height: 600))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
            settingsTabs = tabs
        }
        if let tab { settingsTabs?.selectedTabViewItemIndex = tab.rawValue }
        present(settingsWindow)
    }

    func showOnboarding() {
        if onboardingWindow == nil {
            let controller = NSHostingController(rootView: AnyView(inject(OnboardingView())))
            controller.sizingOptions = []
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.setContentSize(NSSize(width: 620, height: 560))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            onboardingWindow = window
        }
        present(onboardingWindow)
    }

    func showTaskManager() {
        if taskManagerWindow == nil {
            taskManagerWindow = makeToolWindow(title: "Taskmanager", view: AnyView(TaskManagerView()),
                                               size: NSSize(width: 820, height: 600), autosave: "SimplexTaskManager")
        }
        present(taskManagerWindow)
    }

    func showCleaner() {
        if cleanerWindow == nil {
            cleanerWindow = makeToolWindow(title: "Aufräumen & Deinstallieren", view: AnyView(CleanerView()),
                                           size: NSSize(width: 900, height: 640), autosave: "SimplexCleaner")
        }
        present(cleanerWindow)
    }

    func showClipboard() {
        guard !InputInjector.isScreenLocked else { return }
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            clipboardTarget = front
        }
        if clipboardWindow == nil {
            clipboardWindow = makeToolWindow(title: "Zwischenablage",
                                            view: AnyView(ClipboardHistoryView(paste: pasteFromHistory)),
                                            size: NSSize(width: 630, height: 510), autosave: "SimplexClipboard")
        }
        present(clipboardWindow)
    }

    private func pasteFromHistory(_ entry: ClipboardHistory.Entry) -> Bool {
        guard AXIsProcessTrusted(), let target = clipboardTarget, !target.isTerminated,
              ClipboardHistory.shared.copy(entry) else { return false }
        clipboardWindow?.close()
        target.activate()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))
            guard !InputInjector.isScreenLocked,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier else { return }
            InputInjector().pressKey("v", modifiers: ["cmd"], to: target.processIdentifier)
        }
        return true
    }

    func showDeck() {
        guard DeckSidecar.shared.openDeck() else { return }
        present(prepareDeck())
    }

    func hideDeckForDisplayChange() {
        pendingDeckPlacement = nil
        guard let window = deckWindow, window.isVisible || window.isMiniaturized else { return }
        hidingDeckForDisplayChange = true
        defer { hidingDeckForDisplayChange = false }
        window.close()
        deckWindow = nil
        deckFrameBeforeMaximize = nil
        DeckController.shared.setDeckFullScreen(false)
    }

    func toggleDeckFullScreen() {
        guard let window = deckWindow else { return }
        if window.styleMask.contains(.fullScreen) {
            pendingDeckPlacement = nil
            window.toggleFullScreen(nil)
        } else if let previous = deckFrameBeforeMaximize {
            deckFrameBeforeMaximize = nil
            window.setFrame(previous, display: true)
            DeckController.shared.setDeckFullScreen(false)
        } else if let screen = window.screen, !NSScreen.screensHaveSeparateSpaces {
            deckFrameBeforeMaximize = window.frame
            window.setFrame(screen.visibleFrame, display: true)
            DeckController.shared.setDeckFullScreen(true)
        } else {
            window.toggleFullScreen(nil)
        }
    }

    func placeDeck(on screen: NSScreen, fullScreen: Bool) {
        guard let displayID = screen.deckDisplayID, DeckSidecar.shared.canPlaceDeck(on: displayID) else { return }
        let window = prepareDeck()
        if window.styleMask.contains(.fullScreen) {
            if window.screen?.deckDisplayID != displayID || !fullScreen {
                pendingDeckPlacement = (displayID, fullScreen)
                window.toggleFullScreen(nil)
            }
            return
        }

        let visible = screen.visibleFrame
        let normal = deckFrameBeforeMaximize ?? window.frame
        let size = CGSize(width: min(normal.width, visible.width), height: min(normal.height, visible.height))
        let frame = CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                           width: size.width, height: size.height)
        let maximize = fullScreen && !NSScreen.screensHaveSeparateSpaces
        deckFrameBeforeMaximize = maximize ? frame : nil
        window.setFrame(maximize ? visible : frame, display: true)
        DeckController.shared.setDeckFullScreen(maximize)
        present(window)
        if fullScreen && NSScreen.screensHaveSeparateSpaces {
            window.toggleFullScreen(nil)
        }
    }

    private func prepareDeck() -> NSWindow {
        if let deckWindow {
            DeckController.shared.setVisible(true)
            return deckWindow
        }
        let window = makeToolWindow(title: "Simplex Deck", view: AnyView(DeckView()),
                                    size: NSSize(width: 940, height: 620), autosave: "SimplexDeck")
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentMinSize = NSSize(width: 525, height: 280)
        deckWindow = window
        DeckController.shared.setVisible(true)
        return window
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        guard (notification.object as? NSWindow) === deckWindow else { return }
        DeckController.shared.setDeckFullScreen(true)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        guard (notification.object as? NSWindow) === deckWindow else { return }
        DeckController.shared.setDeckFullScreen(false)
        guard let placement = pendingDeckPlacement else { return }
        pendingDeckPlacement = nil
        guard let screen = NSScreen.screens.first(where: { $0.deckDisplayID == placement.displayID }) else { return }
        placeDeck(on: screen, fullScreen: placement.fullScreen)
    }

    private func makeToolWindow(title: String, view: AnyView, size: NSSize, autosave: String) -> NSWindow {
        let controller = NSHostingController(rootView: AnyView(inject(view)))
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = false
        window.title = title
        window.setContentSize(size)
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName(autosave)
        return window
    }

    func closeOnboarding() {
        onboardingWindow?.close()
    }

    private func present(_ window: NSWindow?) {
        guard let window else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @ViewBuilder
    private func settingsView(for tab: SettingsTab) -> some View {
        switch tab {
        case .general: GeneralSettingsView()
        case .recording: RecordingSettingsView()
        case .hotkeys: HotKeySettingsView()
        case .games: GamesSettingsView()
        case .windows: WindowSettingsView()
        case .keyboard: KeyboardSettingsView()
        case .system: SystemSettingsView()
        case .remote: RemoteSettingsView()
        case .storage: StorageSettingsView()
        case .clips: ClipsView()
        case .deck: DeckSettingsView()
        }
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === deckWindow {
            pendingDeckPlacement = nil
            DeckController.shared.setDeckFullScreen(deckFrameBeforeMaximize != nil || deckWindow?.styleMask.contains(.fullScreen) == true)
            DeckController.shared.setVisible(false)
            if !hidingDeckForDisplayChange { DeckSidecar.shared.closedDeck() }
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            let ours = [self.settingsWindow, self.onboardingWindow, self.taskManagerWindow, self.cleanerWindow, self.clipboardWindow, self.deckWindow]
            let visible = ours.contains { $0?.isVisible == true }
            if !visible { NSApp.setActivationPolicy(.accessory) }
        }
    }
}
