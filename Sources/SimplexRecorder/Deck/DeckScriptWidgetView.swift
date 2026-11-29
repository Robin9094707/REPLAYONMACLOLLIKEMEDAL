import SwiftUI
import AppKit

@MainActor
struct DeckScriptWidgetView: View {
    let id: UUID
    let definition: DeckScriptDefinition
    let request: Int
    let tint: Color
    let roomy: Bool

    @State private var output: DeckScriptEngine.Output?
    @State private var problem: String?
    private let deck = DeckController.shared

    private struct RefreshKey: Equatable {
        let definition: DeckScriptDefinition
        let request: Int
    }

    var body: some View {
        Group {
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.orange).lineLimit(roomy ? 3 : 2)
                    .help(problem)
            } else if let output {
                DeckScriptValue(output: output, tint: tint, roomy: roomy)
            } else {
                ProgressView().controlSize(.small).accessibilityLabel("Widget wird geladen")
            }
        }
        .task(id: RefreshKey(definition: definition, request: request)) {
            let refresh = definition.refresh.rawValue
            repeat {
                do {
                    let current = try await DeckScriptEngine.evaluate(definition, metrics: deck.scriptMetrics())
                    guard !Task.isCancelled else { return }
                    output = current
                    problem = nil
                    deck.recordScriptResult(current, definition: definition, for: id)
                } catch {
                    guard !Task.isCancelled else { return }
                    problem = error.localizedDescription
                }
                if refresh == 0 { return }
                try? await Task.sleep(for: .seconds(refresh))
            } while !Task.isCancelled
        }
    }
}

struct DeckScriptValue: View {
    let output: DeckScriptEngine.Output
    let tint: Color
    let roomy: Bool

    var body: some View {
        let color = output.color.flatMap(DeckHexColor.packedRGB).map(Color.init(rgb:)) ?? tint
        VStack(alignment: .leading, spacing: 3) {
            if let value = output.value {
                HStack(spacing: 6) {
                    if let icon = output.icon, NSImage(systemSymbolName: icon, accessibilityDescription: nil) != nil {
                        Image(systemName: icon).font(.caption.weight(.semibold)).foregroundStyle(color)
                    }
                    Text(value).font(.system(roomy ? .title : .headline, design: .monospaced, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
            }
            if let detail = output.detail {
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(roomy ? 2 : 1)
            }
            if let progress = output.progress {
                ProgressView(value: min(max(progress, 0), 1)).tint(color)
            }
        }
    }
}

@MainActor
struct DeckScriptEditor: View {
    @Binding var definition: DeckScriptDefinition
    @State private var result: DeckScriptEngine.Output?
    @State private var error: String?
    @State private var running = false
    @State private var showingReference = false

    var body: some View {
        TextEditor(text: $definition.source)
            .font(.system(.callout, design: .monospaced))
            .frame(minHeight: 118)
            .accessibilityLabel("JavaScript-Quellcode")
        Picker("Aktualisierung", selection: $definition.refresh) {
            ForEach(DeckScriptDefinition.Refresh.allCases) { refresh in
                Text(refresh.title).tag(refresh)
            }
        }
        HStack {
            Button("Ausführen", systemImage: "play") { test() }
                .disabled(!definition.valid || running)
            Menu("Beispiele") {
                Button("CPU und RAM") { definition.source = DeckScriptDefinition.example }
                Button("Simplex SMP") {
                    definition.source = """
                    const server = mac.simplexSMP;
                    return server
                      ? { value: server.online + "/" + server.max, detail: "Spieler online", icon: "person.2.fill" }
                      : { value: "—", detail: "Serverstatus nicht verfügbar" };
                    """
                }
                Button("Aufnahmestatus") {
                    definition.source = """
                    return { value: mac.recording ? "REC" : "Bereit", detail: mac.replaySeconds + " s Replay-Puffer" };
                    """
                }
            }
            Button("Skript-Referenz") { showingReference.toggle() }
                .popover(isPresented: $showingReference, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Daten für dein Widget").font(.headline)
                        Text("mac.cpuPercent\nmac.memoryPercent\nmac.diskFreeGB\nmac.replaySeconds\nmac.recording\nmac.time\nmac.simplexSMP?.online / .max")
                        Text("Gib einen Wert oder ein Objekt mit value, detail, progress, icon und color zurück.")
                    }
                    .font(.system(.callout, design: .monospaced)).padding(16).frame(width: 330)
                    .textSelection(.enabled)
                }
            if running { ProgressView().controlSize(.small) }
        }
        if let result { DeckScriptValue(output: result, tint: .accentColor, roomy: true).padding(.vertical, 4) }
        if let error { Text(error).foregroundStyle(.orange).font(.caption).textSelection(.enabled) }
    }

    private func test() {
        let script = definition
        running = true
        result = nil
        error = nil
        Task {
            defer { running = false }
            do {
                let output = try await DeckScriptEngine.evaluate(script, metrics: DeckController.shared.scriptMetrics())
                if script == definition { result = output }
            } catch {
                if script == definition { self.error = error.localizedDescription }
            }
        }
    }
}
