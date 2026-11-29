import AppKit

@MainActor
final class MinecraftDeckRunner {
    static let shared = MinecraftDeckRunner()
    private let input = InputInjector()
    private var running = false

    enum Failure: LocalizedError {
        case busy, permission, missingGame, focus, invalid

        var errorDescription: String? {
            switch self {
            case .busy: return "Eine Minecraft-Befehlsfolge läuft bereits"
            case .permission: return "Erlaube Simplex Suite unter „Bedienungshilfen“"
            case .missingGame: return "Öffne eine Welt oder einen Server in Minecraft Java"
            case .focus: return "Minecraft hat den Fokus verloren · Befehlsfolge angehalten"
            case .invalid: return "Minecraft-Befehlsfolge ist ungültig"
            }
        }
    }

    func run(_ step: DeckStep, defaults: MinecraftDeckControls) async throws {
        guard !running else { throw Failure.busy }
        guard GameWindowAssistant.isTrusted else { throw Failure.permission }
        let controls = step.minecraftControls(defaults: defaults)
        guard controls.valid, let commands = MinecraftCommandBatch.commands(step.input),
              let chat = code(for: controls.chatKey), let submit = code(for: controls.submitKey) else {
            throw Failure.invalid
        }
        guard let app = AppState.shared.detector.minecraftApplication() else { throw Failure.missingGame }

        running = true
        defer { running = false }
        let pid = app.processIdentifier
        app.unhide()
        app.activate(options: [.activateIgnoringOtherApps])
        for _ in 0..<16 {
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { break }
            try await Task.sleep(for: .milliseconds(100))
        }

        for (index, command) in commands.enumerated() {
            try ensureFocused(pid)
            input.pressKey(code: chat, to: pid)
            try await Task.sleep(for: .seconds(controls.chatDelay))
            try ensureFocused(pid)
            input.pressKey("a", modifiers: ["cmd"], to: pid)
            input.typeText(command, to: pid)
            try await Task.sleep(for: .milliseconds(130))
            try ensureFocused(pid)
            input.pressKey(code: submit, to: pid)
            if index < commands.count - 1 { try await Task.sleep(for: .seconds(controls.interval)) }
        }
    }

    private func code(for key: MinecraftDeckKey) -> UInt16? {
        key.code ?? InputInjector.keyCodes[key.name.lowercased()].map { UInt16($0) }
    }

    private func ensureFocused(_ pid: pid_t) throws {
        guard !InputInjector.isScreenLocked, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            throw Failure.focus
        }
    }
}
