import AppKit
import SwiftUI

@MainActor
struct DeckWidgetView: View {
    let kind: DeckWidget
    let size: DeckTileSize
    let roomy: Bool
    let tint: Color
    let palette: DeckPalette
    let controlsEnabled: Bool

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
        case .cpu, .gpu, .memory, .temperature:
            DeckMetricWidget(kind: kind, roomy: roomy, palette: palette)
        case .music:
            DeckMusicWidget(size: size, tint: tint, controlsEnabled: controlsEnabled)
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
private struct DeckMetricWidget: View {
    @ObservedObject private var monitor = SystemMonitor.shared
    let kind: DeckWidget
    let roomy: Bool
    let palette: DeckPalette

    private struct Reading {
        let value: String
        var fraction: Double?
        var detail: String?
        var level: Int?
    }

    var body: some View {
        let reading = currentReading(for: monitor.snapshot)
        let colors = palette.metricColors
        let color: Color = switch reading.level {
        case 0: colors.green
        case 1: colors.yellow
        case 2: colors.red
        default: palette.ink
        }
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(reading.value)
                    .font(.system(roomy ? .largeTitle : .title2, design: palette.design, weight: .semibold))
                    .monospacedDigit().minimumScaleFactor(0.65).lineLimit(1)
                if roomy, let detail = reading.detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .foregroundStyle(color)
            if let fraction = reading.fraction {
                GeometryReader { geometry in
                    Capsule().fill(color.opacity(0.18))
                        .overlay(alignment: .leading) {
                            Capsule().fill(color).frame(width: geometry.size.width * min(max(fraction, 0), 1))
                        }
                }
                .frame(height: roomy ? 6 : 4)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.title)
        .accessibilityValue([reading.value, reading.detail, severity(reading.level)].compactMap { $0 }.joined(separator: ", "))
    }

    private func severity(_ level: Int?) -> String? {
        switch level {
        case 0: return "Normal"
        case 1: return "Erhöht"
        case 2: return "Hoch"
        default: return nil
        }
    }

    private func currentReading(for stats: SystemSnapshot) -> Reading {
        switch kind {
        case .cpu:
            return percent(stats.cpuUsage, warning: 0.55, high: 0.85, detail: "Alle Kerne")
        case .gpu:
            guard let usage = stats.gpuUsage else { return Reading(value: "–", detail: "Kein Messwert") }
            return percent(usage, warning: 0.55, high: 0.85, detail: "GPU-Spitzenwert")
        case .memory:
            return percent(stats.memoryFraction, warning: 0.70, high: 0.90,
                           detail: "\(Int64(stats.memoryUsed).compactBytes) / \(Int64(stats.memoryTotal).compactBytes)")
        case .temperature:
            guard let temp = stats.cpuTemperature else {
                let level: Int? = switch stats.thermalState {
                case .nominal: 0
                case .fair: 1
                case .serious, .critical: 2
                @unknown default: nil
                }
                return Reading(value: stats.thermalText, detail: "macOS-Thermalstatus", level: level)
            }
            let level = temp >= 85 ? 2 : temp >= 65 ? 1 : 0
            return Reading(value: "\(Int(temp.rounded())) °C", fraction: (temp - 25) / 75,
                           detail: "CPU-Sensor", level: level)
        default:
            return Reading(value: "–")
        }
    }

    private func percent(_ fraction: Double, warning: Double, high: Double, detail: String) -> Reading {
        let level = fraction >= high ? 2 : fraction >= warning ? 1 : 0
        return Reading(value: "\(Int((fraction * 100).rounded())) %", fraction: fraction, detail: detail, level: level)
    }
}

@MainActor
private struct DeckMusicWidget: View {
    let size: DeckTileSize
    let tint: Color
    let controlsEnabled: Bool
    @State private var needsPermission = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: size == .small ? 2 : 5) {
                control("Zurück", symbol: "backward.end.fill", key: .previous)
                control("Wiedergabe / Pause", symbol: "playpause.fill", key: .playPause)
                control("Weiter", symbol: "forward.end.fill", key: .next)
            }
            if size == .large {
                HStack(spacing: 5) {
                    control("Leiser", symbol: "speaker.wave.1", key: .volumeDown)
                    control("Stumm", symbol: "speaker.slash", key: .mute)
                    control("Lauter", symbol: "speaker.wave.3", key: .volumeUp)
                }
            }
        }
        .alert("Bedienungshilfen für Medientasten", isPresented: $needsPermission) {
            Button("Erlaubnis anfragen") { GameWindowAssistant.requestTrust() }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Erlaube Simplex Suite den Zugriff, damit die Medientasten deine laufende Wiedergabe steuern können.")
        }
    }

    @ViewBuilder
    private func control(_ title: String, symbol: String, key: MediaKey) -> some View {
        if controlsEnabled {
            Button {
                if GameWindowAssistant.isTrusted { key.post() } else { needsPermission = true }
            } label: {
                controlFace(symbol, key: key)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .help(title)
        } else {
            controlFace(symbol, key: key)
        }
    }

    private func controlFace(_ symbol: String, key: MediaKey) -> some View {
        Image(systemName: symbol)
            .font(.system(size: size == .small ? 11 : 14, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: size == .large ? 30 : 32)
            .background(tint.opacity(key == .playPause ? 0.25 : 0.10), in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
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
