import SwiftUI

@MainActor
struct DeckWidgetView: View {
    let kind: DeckWidget
    let roomy: Bool
    let tint: Color

    var body: some View {
        switch kind {
        case .clock:
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 4) {
                    value(context.date.formatted(.dateTime.hour().minute()))
                    if roomy {
                        Text(context.date, format: .dateTime.weekday(.wide).day().month(.abbreviated))
                            .font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    }
                }
            }
        case .system:
            DeckSystemWidget(roomy: roomy, tint: tint)
        case .replay:
            DeckReplayWidget(roomy: roomy, tint: tint)
        case .recording:
            DeckRecordingWidget()
        case .script:
            EmptyView()
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).font(.system(roomy ? .largeTitle : .title2, design: .rounded, weight: .bold))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
    }
}

@MainActor
private struct DeckSystemWidget: View {
    @ObservedObject private var monitor = SystemMonitor.shared
    let roomy: Bool
    let tint: Color

    var body: some View {
        let snapshot = monitor.snapshot
        VStack(alignment: .leading, spacing: 5) {
            metric("CPU", snapshot.cpuUsage)
            metric("RAM", snapshot.memoryFraction)
            if roomy { Text("\(snapshot.diskFree.compactBytes) frei · \(snapshot.temperatureText)").font(.caption).foregroundStyle(.secondary) }
        }
        .font(.caption.weight(.medium))
    }

    private func metric(_ label: String, _ fraction: Double) -> some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 28, alignment: .leading).foregroundStyle(.secondary)
            ProgressView(value: min(max(fraction, 0), 1)).tint(tint).accessibilityHidden(true)
            Text("\(Int(fraction * 100)) %").monospacedDigit().frame(minWidth: 35, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

@MainActor
private struct DeckReplayWidget: View {
    @ObservedObject private var state = AppState.shared
    let roomy: Bool
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if state.isRecording {
                Text("\(Int(state.bufferedSeconds)) s")
                    .font(.system(roomy ? .title : .title3, design: .rounded, weight: .bold)).monospacedDigit()
                if roomy {
                    ProgressView(value: min(state.bufferedSeconds / max(Double(state.settings.replayDuration), 1), 1)).tint(tint)
                }
                Text(state.canSaveClip ? "Tippen zum Speichern" : "Puffer baut sich auf")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text("Wartet auf ein Spiel").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}

@MainActor
private struct DeckRecordingWidget: View {
    @ObservedObject private var recorder = ScreenRecorder.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let start = recorder.startedAt, recorder.isRecording {
                Text(start, style: .timer).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
                Label("Aufnahme läuft", systemImage: "circle.fill").font(.caption).foregroundStyle(.red)
            } else {
                Text("Bereit").font(.headline)
                Text("Keine Bildschirmaufnahme").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}
