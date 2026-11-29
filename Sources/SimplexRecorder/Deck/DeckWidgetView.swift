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
    var sections = DeckLiveSection.allCases
    var pressSound: DeckMediaFile?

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
            DeckMusicWidget(size: size, tint: tint, controlsEnabled: controlsEnabled, pressSound: pressSound)
        case .live:
            DeckLiveWidget(sections: sections, tint: tint, controlsEnabled: controlsEnabled, pressSound: pressSound)
        case .sidecar:
            DeckSidecarWidget()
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
    @ObservedObject private var status = DeckLiveStatus.shared
    let size: DeckTileSize
    let tint: Color
    let controlsEnabled: Bool
    var pressSound: DeckMediaFile? = nil
    var showDetails = true
    @State private var needsPermission = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if showDetails {
                Text(status.music?.title ?? status.musicStatus)
                    .font(.caption.weight(.semibold)).lineLimit(1)
                    .help(status.music?.title ?? status.musicStatus)
                if let music = status.music, size != .small {
                    Text([music.artist, music.player].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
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
                if GameWindowAssistant.isTrusted {
                    DeckSoundPlayer.shared.play(pressSound)
                    key.post()
                } else {
                    needsPermission = true
                }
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
            .frame(maxWidth: .infinity, minHeight: size == .small ? 26 : 30)
            .background(tint.opacity(key == .playPause ? 0.25 : 0.10), in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
    }
}

@MainActor
private struct DeckSidecarWidget: View {
    @ObservedObject private var status = DeckLiveStatus.shared

    var body: some View {
        Text(status.sidecar).font(.caption.weight(.medium)).lineLimit(2)
    }
}

@MainActor
private struct DeckLiveWidget: View {
    @ObservedObject private var status = DeckLiveStatus.shared
    @State private var showNotices = false
    let sections: [DeckLiveSection]
    let tint: Color
    let controlsEnabled: Bool
    let pressSound: DeckMediaFile?

    var body: some View {
        GeometryReader { geometry in
            let columns = max(1, min(sections.count, Int((geometry.size.width + 6) / 107)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .topLeading), count: columns),
                      alignment: .leading, spacing: 6) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 3) {
                        switch section {
                        case .music:
                            Label(status.music?.title ?? status.musicStatus, systemImage: "music.note")
                                .help(status.music?.title ?? status.musicStatus)
                            DeckMusicWidget(size: .small, tint: tint, controlsEnabled: controlsEnabled,
                                            pressSound: pressSound, showDetails: false)
                        case .network:
                            Label(status.network, systemImage: status.network.hasPrefix("Ethernet") ? "cable.connector" : "wifi")
                                .help(status.network)
                        case .sidecar:
                            Label(status.sidecar, systemImage: "ipad.landscape").help(status.sidecar)
                        case .clock:
                            TimelineView(.everyMinute) { frame in
                                Label(frame.date.formatted(.dateTime.hour().minute()), systemImage: "clock")
                                    .monospacedDigit()
                            }
                        case .notifications:
                            if controlsEnabled {
                                Button {
                                    DeckSoundPlayer.shared.play(pressSound)
                                    showNotices.toggle()
                                } label: { noticeBadge }
                                .buttonStyle(.plain)
                                .popover(isPresented: $showNotices) { notices }
                            } else { noticeBadge }
                        }
                    }
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .padding(6)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                }
            }
        }
    }

    private var noticeBadge: some View {
        HStack(spacing: 5) {
            Image(systemName: status.noticeCount > 0 ? "bell.badge.fill" : "bell")
                .foregroundStyle(tint)
            Text("\(status.noticeCount)").monospacedDigit()
        }
        .accessibilityLabel("\(status.noticeCount) Simplex-Mitteilungen öffnen")
        .help("Simplex-Mitteilungen öffnen")
    }

    private var notices: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Simplex-Mitteilungen").font(.headline)
                Spacer()
                Button("macOS-Mitteilungszentrale", systemImage: "arrow.up.right.square") {
                    if GameWindowAssistant.isTrusted {
                        showNotices = false
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(180))
                            InputInjector().pressKey("n", modifiers: ["fn"])
                        }
                    } else {
                        GameWindowAssistant.requestTrust()
                    }
                }
                .labelStyle(.iconOnly)
                .help("macOS-Mitteilungszentrale öffnen (Fn + N)")
            }
            if status.notices.isEmpty {
                Text("Keine Mitteilungen").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(status.notices) { notice in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(notice.title).font(.subheadline.weight(.semibold))
                                Text(notice.body).foregroundStyle(.secondary)
                                Text(notice.date, style: .relative).font(.caption2).foregroundStyle(.secondary)
                                if let file = notice.file {
                                    Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 315, height: status.notices.isEmpty ? 90 : 300)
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
