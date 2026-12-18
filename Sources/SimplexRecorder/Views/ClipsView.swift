import Combine
import SwiftUI
import AppKit
import AVKit
import AVFoundation
import UniformTypeIdentifiers

// MARK: - Gallery (Medal-style)

private enum ClipScope: String, CaseIterable, Identifiable {
    case all = "Alle"
    case cloud = "Auf dem Server"
    case local = "Nur am Mac"
    var id: String { rawValue }
}

private struct ClipSection: Identifiable {
    let title: String
    var clips: [GalleryClip]
    var id: String { title }
}

private struct GalleryClip: Identifiable {
    var local: Clip?
    var cloud: RelayLibraryClip?
    var id: String { local.map { "local:" + $0.url.path } ?? "server:" + (cloud?.id ?? "") }
    var name: String { cloud?.name ?? local?.name ?? "Clip" }
    var game: String {
        let title = cloud?.game ?? local?.game ?? ""
        return title.isEmpty ? "Clips" : title
    }
    var date: Date { cloud?.date ?? local?.date ?? .distantPast }
    var size: Int64 { local?.size ?? cloud?.size ?? 0 }
}

private struct GameCount: Identifiable {
    let name: String
    let count: Int
    var id: String { name }
}

private enum ClipSort: String, CaseIterable, Identifiable {
    case newest = "Neueste zuerst"
    case oldest = "Älteste zuerst"
    case largest = "Größte zuerst"
    var id: String { rawValue }
}

struct ClipsView: View {
    @EnvironmentObject private var library: ClipLibrary
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var uploader = ClipUploader.shared
    @ObservedObject private var config = RemoteConfig.shared
    @State private var playing: CinemaSession?
    @State private var confirmCleanup = false
    @State private var exportError: String?
    @State private var exporting = false
    @State private var search = ""
    @State private var gameFilter: String?
    @State private var dateFilter: ClipDateFilter = .any
    @State private var date = Date()
    @State private var albumsOpen = false
    @State private var albumClips = Set<String>()
    @State private var scope: ClipScope = .all
    @State private var sort: ClipSort = .newest
    @State private var pendingDelete: Clip?

    private var entries: [GalleryClip] {
        let server = Dictionary(uploader.serverClips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var linked = Set<String>()
        let local = library.clips.map { clip in
            let cloud = uploader.record(for: clip.url).flatMap { record in server[record.id] }
            if let cloud { linked.insert(cloud.id) }
            return GalleryClip(local: clip, cloud: cloud)
        }
        return local + uploader.serverClips.filter { !linked.contains($0.id) }.map { GalleryClip(local: nil, cloud: $0) }
    }

    private func games(in entries: [GalleryClip]) -> [GameCount] {
        var counts: [String: Int] = [:]
        for clip in entries { counts[clip.game, default: 0] += 1 }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map { GameCount(name: $0.key, count: $0.value) }
    }

    private func filtered(_ entries: [GalleryClip]) -> [GalleryClip] {
        let result = entries.filter { clip in
            guard gameFilter == nil || clip.game == gameFilter else { return false }
            guard dateFilter.includes(clip.date, day: date),
                  ClipDateFilter.matches(search, date: clip.date, fields: [clip.name, clip.game]) else { return false }
            switch scope {
            case .all: return true
            case .cloud: return clip.cloud != nil
            case .local: return clip.local != nil && clip.cloud == nil
            }
        }
        switch sort {
        case .newest: return result.sorted { $0.date > $1.date }
        case .oldest: return result.sorted { $0.date < $1.date }
        case .largest: return result.sorted { $0.size > $1.size }
        }
    }

    private func sections(for filtered: [GalleryClip]) -> [ClipSection] {
        guard sort != .largest else { return [ClipSection(title: "", clips: filtered)] }
        var result: [ClipSection] = []
        for clip in filtered {
            let title = Self.dayTitle(clip.date)
            if result.last?.title == title {
                result[result.count - 1].clips.append(clip)
            } else {
                result.append(ClipSection(title: title, clips: [clip]))
            }
        }
        return result
    }

    static func dayTitle(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Heute" }
        if cal.isDateInYesterday(date) { return "Gestern" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: Date())).day ?? 99
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        if days < 7 {
            f.dateFormat = "EEEE"
        } else {
            f.dateFormat = cal.isDate(date, equalTo: Date(), toGranularity: .year) ? "d. MMMM" : "d. MMMM yyyy"
        }
        return f.string(from: date)
    }

    var body: some View {
        let entries = self.entries
        let shown = filtered(entries)
        VStack(spacing: 0) {
            header(shown: shown, entries: entries)
            if let message = uploader.syncError, scope != .local {
                Label("Server-Clips konnten nicht aktualisiert werden: " + message, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.bottom, 8)
            }
            Divider().opacity(0.5)
            if shown.isEmpty {
                emptyState(hasEntries: !entries.isEmpty)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
                        ForEach(sections(for: shown)) { section in
                            Section {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230, maximum: 420), spacing: 18)],
                                          alignment: .leading, spacing: 20) {
                                    ForEach(section.clips) { clip in
                                        if let local = clip.local {
                                            ClipCard(clip: local, onPlay: { playing = CinemaSession(shown, clip) }, onDelete: { pendingDelete = local },
                                                     onAlbum: { manageAlbums(for: local) })
                                        } else if let cloud = clip.cloud {
                                            ServerClipCard(clip: cloud, onPlay: { playing = CinemaSession(shown, clip) },
                                                           onAlbum: { albumClips = [cloud.id]; albumsOpen = true },
                                                           onExport: { export(cloud) })
                                        }
                                    }
                                }
                                .padding(.horizontal, 20)
                                .padding(.bottom, 14)
                            } header: {
                                if !section.title.isEmpty {
                                    Text(section.title)
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 20).padding(.vertical, 8)
                                        .background(.bar)
                                }
                            }
                        }
                    }
                    .padding(.top, 6)
                }
            }
            Divider().opacity(0.5)
            footer
        }
        .onAppear {
            AppState.shared.refreshLibrary()
            Task { await uploader.sync() }
        }
        .sheet(item: $playing) { session in
            ClipCinema(session: session)
        }
        .alert("Download fehlgeschlagen", isPresented: Binding(
            get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK") { exportError = nil }
        } message: { Text(exportError ?? "") }
        .confirmationDialog("Lokale Clip-Kopien entfernen?", isPresented: $confirmCleanup, titleVisibility: .visible) {
            Button("Geprüfte Kopien in den Papierkorb", role: .destructive) {
                let clips = library.clips
                Task { await uploader.cleanLocalCopies(clips) }
            }
        } message: {
            Text("Nur Clips, deren aktuelle Datei auf dem Server bestätigt wird, werden verschoben. Server-Clips bleiben verfügbar. Speicherplatz wird frei, wenn du den Papierkorb leerst.")
        }
        .sheet(isPresented: $albumsOpen) {
            AlbumLibraryView(servers: albumServers, preselectedClips: albumClips)
        }
        .confirmationDialog("Clip überall löschen?", isPresented: Binding(
            get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
            if let clip = pendingDelete {
                Button("Überall löschen", role: .destructive) { uploader.deleteEverywhere([clip]) }
                if uploader.record(for: clip.url) != nil {
                    Button("Nur geprüfte Mac-Kopie entfernen") { Task { await uploader.cleanLocalCopies([clip]) } }
                }
            }
        } message: {
            Text("Der Clip wird am Mac in den Papierkorb gelegt und vom Server, aus der Web-Galerie und vom iPhone entfernt. Geteilte Links funktionieren danach nicht mehr.")
        }
    }

    private var albumServers: [AlbumServer] {
        let config = RemoteConfig.shared
        guard config.isConfigured, let url = config.httpBaseURL else { return [] }
        return [AlbumServer(id: url.absoluteString, title: url.host ?? url.absoluteString,
                            api: AlbumAPI(base: url, password: config.serverPassword))]
    }

    private func manageAlbums(for clip: Clip? = nil) {
        albumClips = []
        if let clip, let record = uploader.record(for: clip.url),
           record.server == albumServers.first?.id {
            albumClips = [record.id]
        }
        albumsOpen = true
    }

    // MARK: Header

    private func header(shown: [GalleryClip], entries: [GalleryClip]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Clips").font(.system(size: 26, weight: .heavy, design: .rounded))
                Text("\(shown.count) · \(shown.reduce(Int64(0)) { $0 + $1.size }.formattedBytes)")
                    .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Titel, Spiel oder Datum", text: $search).textFieldStyle(.plain).frame(width: 185)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Menu {
                    Picker("Sortierung", selection: $sort) {
                        ForEach(ClipSort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Sortierung")
                Button { manageAlbums() } label: { Label("Alben", systemImage: "folder.badge.plus") }
                    .buttonStyle(.bordered)
                Menu {
                    Button("Clip-Ordner öffnen", systemImage: "folder") { AppState.shared.openClipFolder() }
                    Button("Lokale Kopien aufräumen …", systemImage: "internaldrive") { confirmCleanup = true }
                        .disabled(!uploader.hasServer || library.clips.isEmpty || uploader.cleaning)
                    Toggle("Neue Clips nur auf dem Server behalten", isOn: $config.serverOnlyClips)
                        .disabled(!uploader.isAvailable)
                } label: { Image(systemName: "internaldrive") }
                .menuStyle(.borderlessButton).fixedSize().help("Lokaler Clip-Speicher")
            }
            HStack(spacing: 10) {
                Picker("Zeitraum", selection: $dateFilter) {
                    ForEach(ClipDateFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().fixedSize()
                if dateFilter == .day {
                    DatePicker("Aufnahmedatum", selection: $date, displayedComponents: .date).labelsHidden()
                }
                Picker("", selection: $scope) {
                    ForEach(ClipScope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip(nil, count: entries.count)
                        ForEach(games(in: entries)) { chip($0.name, count: $0.count) }
                    }
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 12)
    }

    private func chip(_ name: String?, count: Int) -> some View {
        let on = gameFilter == name
        return Button {
            withAnimation(.snappy(duration: 0.2)) { gameFilter = name }
        } label: {
            HStack(spacing: 5) {
                Text(name ?? "Alle").lineLimit(1)
                Text("\(count)").foregroundStyle(on ? Color.white.opacity(0.75) : Color.secondary)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(Capsule().fill(on ? AnyShapeStyle(LinearGradient.simplex) : AnyShapeStyle(Color.primary.opacity(0.07))))
            .foregroundStyle(on ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: Empty / footer

    private func emptyState(hasEntries: Bool) -> some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(LinearGradient.simplex)
                    .frame(width: 78, height: 78)
                    .shadow(color: Color.purple.opacity(0.45), radius: 22, y: 10)
                Image(systemName: "play.fill").font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
            }
            Text(uploader.syncing && scope != .local ? "Lade Server-Clips …" : (hasEntries ? "Keine Treffer" : "Noch keine Clips"))
                .font(.title2.weight(.bold))
            Text(scope == .cloud ? "Hier erscheinen Clips vom Relay, auch wenn sie nicht auf diesem Mac gespeichert sind."
                 : hasEntries ? "Ändere den Filter oder den Suchbegriff."
                 : "Starte ein Spiel und drücke \(settings.clipHotKey.displayString), um die letzten \(settings.replayDuration) Sekunden als Clip zu speichern.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func export(_ clip: RelayLibraryClip) {
        guard !exporting else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = clip.name.replacingOccurrences(of: "/", with: "-") + ".mp4"
        exporting = true
        panel.begin { result in
            Task { @MainActor in
                defer { exporting = false }
                guard result == .OK, let target = panel.url else { return }
                do {
                    let (file, response) = try await URLSession.shared.download(from: clip.url)
                    defer { try? FileManager.default.removeItem(at: file) }
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                          http.mimeType?.hasPrefix("video/") == true else { throw URLError(.badServerResponse) }
                    let staged = try FileManager.default.replaceItemAtIfPresent(target, with: file)
                    NSWorkspace.shared.activateFileViewerSelecting([staged])
                } catch { exportError = error.localizedDescription }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if uploader.hasServer {
                let uploading = uploader.progress.count
                let waiting = max(0, uploader.queued.count - uploading)
                Image(systemName: uploading > 0 ? "icloud.and.arrow.up" : "checkmark.icloud.fill")
                    .foregroundStyle(uploading > 0 ? Color.accentColor : Color.green)
                    .symbolEffect(.pulse, isActive: uploading > 0)
                Group {
                    if uploading > 0 {
                        Text("Lädt hoch … \(uploading) aktiv\(waiting > 0 ? " · \(waiting) wartend" : "")")
                    } else {
                        Text("\(uploader.serverClips.count) auf dem Server · \(library.clips.count) am Mac")
                    }
                }
                .font(.caption.weight(.medium))
                if !uploader.failed.isEmpty {
                    Button("\(uploader.failed.count) fehlgeschlagen – erneut") { uploader.retryFailed() }
                        .buttonStyle(.link).font(.caption)
                }
                if uploader.cleaning || exporting {
                    ProgressView().controlSize(.small)
                    Text(uploader.cleaning ? "Prüfe lokale Kopien …" : "Lade Clip …").font(.caption)
                } else if let result = uploader.cleanupResult {
                    Text(result).font(.caption).foregroundStyle(.secondary)
                } else if let s = uploader.storage {
                    Text("· Server \(s.used.formattedBytes) von \(s.limit.formattedBytes)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let url = uploader.webAppURL {
                    Button { NSWorkspace.shared.open(url) } label: { Label("Web-Galerie", systemImage: "safari") }
                        .buttonStyle(.borderless).font(.caption.weight(.semibold))
                }
                Button { Task { await uploader.sync() } } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .rotationEffect(.degrees(uploader.syncing ? 360 : 0))
                        .animation(uploader.syncing ? .linear(duration: 1).repeatForever(autoreverses: false) : .default,
                                   value: uploader.syncing)
                }
                .buttonStyle(.borderless).help("Mit dem Server abgleichen")
            } else {
                Image(systemName: "icloud.slash").foregroundStyle(.secondary)
                Text("Kein Server eingerichtet – Einstellungen → Remote").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("Doppelklick: abspielen & schneiden").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
    }
}

private extension FileManager {
    func replaceItemAtIfPresent(_ destination: URL, with file: URL) throws -> URL {
        if fileExists(atPath: destination.path) {
            return try replaceItemAt(destination, withItemAt: file) ?? destination
        }
        try moveItem(at: file, to: destination)
        return destination
    }
}

private struct ServerClipCard: View {
    let clip: RelayLibraryClip
    var onPlay: () -> Void
    var onAlbum: () -> Void
    var onExport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button(action: onPlay) {
                Color.black.opacity(0.24)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: clip.thumbUrl) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.clear
                        }
                    }
                    .overlay {
                        Image(systemName: "play.fill").font(.title2)
                            .padding(13).background(.ultraThinMaterial, in: Circle())
                    }
                    .overlay(alignment: .topLeading) {
                        Label("Server", systemImage: "icloud.fill").font(.caption.weight(.semibold))
                            .padding(6).background(.ultraThinMaterial, in: Capsule()).padding(8)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .accessibilityLabel("Clip abspielen: " + clip.name)
            }
            .buttonStyle(.plain)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(clip.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text([clip.game, clip.date.formatted(date: .abbreviated, time: .shortened),
                          clip.size?.formattedBytes ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Menu {
                    Button("Abspielen", systemImage: "play", action: onPlay)
                    Button("Herunterladen …", systemImage: "arrow.down.circle", action: onExport)
                    Button("Zu Album hinzufügen", systemImage: "folder.badge.plus", action: onAlbum)
                    if let link = clip.shareUrl {
                        Button("Link kopieren", systemImage: "link") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(link.absoluteString, forType: .string)
                        }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel("Clip-Aktionen")
            }
            .padding(.horizontal, 2)
        }
    }
}

extension LinearGradient {
    static let simplex = LinearGradient(colors: [Color(red: 0.49, green: 0.36, blue: 1.0), Color(red: 1.0, green: 0.30, blue: 0.55)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing)
}

// MARK: - Card

struct ClipCard: View {
    let clip: Clip
    var onPlay: () -> Void
    var onDelete: () -> Void = {}
    var onAlbum: (() -> Void)?
    @ObservedObject private var uploader = ClipUploader.shared
    @State private var thumbnail: NSImage?
    @State private var duration: Double?
    @State private var hovering = false
    @State private var previewing = false
    @State private var hoverTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        LinearGradient(colors: [Color.primary.opacity(0.10), Color.primary.opacity(0.04)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                            .overlay(Image(systemName: "film").font(.title2).foregroundStyle(.tertiary))
                    }
                }
                if previewing {
                    HoverVideoPreview(url: clip.url).transition(.opacity)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                    .allowsHitTesting(false)
                overlayBadges
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(hovering ? AnyShapeStyle(LinearGradient.simplex) : AnyShapeStyle(Color.primary.opacity(0.08)),
                              lineWidth: hovering ? 2 : 1))
            .shadow(color: .black.opacity(hovering ? 0.35 : 0.12), radius: hovering ? 16 : 5, y: hovering ? 10 : 3)
            .scaleEffect(hovering ? 1.015 : 1)
            .offset(y: hovering ? -2 : 0)

            VStack(alignment: .leading, spacing: 3) {
                Text(clip.name).font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                Text("\(clip.game) · \(clip.date.formatted(.relative(presentation: .named))) · \(clip.size.formattedBytes)")
                    .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
        .contentShape(Rectangle())
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hovering)
        .onHover { inside in
            hovering = inside
            hoverTask?.cancel()
            if inside {
                hoverTask = Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { previewing = true } }
                }
            } else {
                previewing = false
            }
        }
        .onDisappear { hoverTask?.cancel(); previewing = false }
        .onTapGesture(count: 2) { ClipEditor.shared.open(clip.url, game: clip.game) }
        .onDrag { NSItemProvider(contentsOf: clip.url) ?? NSItemProvider() }
        .contextMenu { menu }
        .task(id: clip.url) {
            thumbnail = await ThumbnailCache.shared.thumbnail(for: clip.url)
            duration = await ThumbnailCache.shared.duration(for: clip.url)
        }
    }

    private var overlayBadges: some View {
        VStack {
            HStack(alignment: .top) {
                cloudBadge
                Spacer()
                if hovering {
                    HStack(spacing: 6) {
                        if uploader.isAvailable {
                            iconButton(uploader.link(for: clip.url) == nil ? "icloud.and.arrow.up" : "link",
                                       help: uploader.link(for: clip.url) == nil ? "Hochladen & Link kopieren" : "Link kopieren") {
                                uploader.upload(clip.url, game: clip.game)
                            }
                        }
                        iconButton("scissors", help: "Abspielen & schneiden") {
                            ClipEditor.shared.open(clip.url, game: clip.game)
                        }
                        iconButton("trash", help: "Überall löschen", action: onDelete)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            Spacer()
            HStack {
                Button(action: onPlay) {
                    Image(systemName: "play.fill").font(.system(size: 12, weight: .bold))
                        .padding(9).background(.ultraThinMaterial, in: Circle())
                }.buttonStyle(.plain).help("Im Kino öffnen")
                Spacer()
                if let duration {
                    Text(String(format: "%d:%02d", Int(duration) / 60, Int(duration) % 60))
                        .font(.system(size: 11, weight: .bold)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
        }
        .foregroundStyle(.white)
        .padding(8)
    }

    @ViewBuilder
    private var cloudBadge: some View {
        switch uploader.state(for: clip.url) {
        case .uploaded:
            badge("checkmark.icloud.fill", tint: .green, help: "Auf dem Server – Link kopieren über Rechtsklick")
        case .uploading(let p):
            ZStack {
                Circle().stroke(Color.white.opacity(0.25), lineWidth: 2.5)
                Circle().trim(from: 0, to: max(0.03, p)).stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.3), value: p)
            }
            .frame(width: 16, height: 16)
            .padding(5).background(.black.opacity(0.55), in: Circle())
            .help("Wird hochgeladen … \(Int(p * 100)) %")
        case .queued:
            badge("clock.arrow.circlepath", tint: .white, help: "Wartet auf den Upload")
        case .failed(let message):
            badge("exclamationmark.icloud.fill", tint: .orange, help: "Upload fehlgeschlagen: \(message)")
        case .local:
            if uploader.isAvailable {
                badge("icloud.slash", tint: .white.opacity(0.8), help: "Nur am Mac")
            }
        }
    }

    private func badge(_ symbol: String, tint: Color, help: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(tint)
            .padding(6)
            .background(.black.opacity(0.55), in: Circle())
            .help(help)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .frame(width: 26, height: 26)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private var menu: some View {
        Button("Im Kino öffnen", action: onPlay)
        Button("Abspielen & schneiden") { ClipEditor.shared.open(clip.url, game: clip.game) }
        if uploader.isAvailable {
            if let link = uploader.link(for: clip.url) {
                if let onAlbum {
                    Button("Zu Album hinzufügen", systemImage: "folder.badge.plus", action: onAlbum)
                }
                Button("Link kopieren") { uploader.copyLink(for: clip.url) }
                if let url = URL(string: link) {
                    Button("Im Browser öffnen") { NSWorkspace.shared.open(url) }
                }
            } else {
                Button("Hochladen & Link kopieren") { uploader.upload(clip.url, game: clip.game) }
            }
        }
        Button("Mit QuickTime öffnen") { NSWorkspace.shared.open(clip.url) }
        Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([clip.url]) }
        Button("Datei kopieren (für Discord & Co.)") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([clip.url as NSURL])
        }
        Divider()
        Button("Überall löschen …", role: .destructive, action: onDelete)
    }
}

// MARK: - Muted looping preview while hovering

struct HoverVideoPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.play(url)
        return view
    }

    func updateNSView(_ nsView: PreviewView, context: Context) {}

    static func dismantleNSView(_ nsView: PreviewView, coordinator: ()) {
        nsView.stop()
    }

    final class PreviewView: NSView {
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private let playerLayer = AVPlayerLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(playerLayer)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.frame = bounds
            CATransaction.commit()
        }

        func play(_ url: URL) {
            let item = AVPlayerItem(url: url)
            let queue = AVQueuePlayer()
            queue.isMuted = true
            looper = AVPlayerLooper(player: queue, templateItem: item)
            player = queue
            playerLayer.player = queue
            queue.play()
        }

        func stop() {
            player?.pause()
            looper?.disableLooping()
            playerLayer.player = nil
            player = nil
            looper = nil
        }
    }
}

// Keep navigation stable across background sync and gallery refreshes.
private struct CinemaSession: Identifiable {
    let id = UUID()
    let items: [GalleryClip]
    let start: Int

    init(_ clips: [GalleryClip], _ selected: GalleryClip) {
        items = clips
        start = clips.firstIndex { $0.id == selected.id } ?? 0
    }
}

private struct ClipCinema: View {
    @Environment(\.dismiss) private var dismiss
    let session: CinemaSession
    @State private var index: Int
    @State private var player = AVPlayer()
    @State private var speed: Float = 1
    @State private var looping = false
    @State private var failed = false
    @State private var observation: AnyCancellable?

    init(session: CinemaSession) {
        self.session = session
        _index = State(initialValue: session.start)
    }

    private var clip: GalleryClip { session.items[index] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: clip.local == nil ? "icloud.fill" : "internaldrive.fill")
                    .foregroundStyle(.mint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(clip.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text("\(clip.game) · \(clip.date.formatted()) · \(clip.size.formattedBytes)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding()
            ZStack {
                Color.black
                VideoPlayer(player: player)
                if failed {
                    VStack {
                        Text("Clip nicht verfügbar").font(.headline)
                        Button("Erneut versuchen") { load() }
                    }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            HStack(spacing: 12) {
                Button { index -= 1 } label: { Image(systemName: "backward.end.fill") }
                    .keyboardShortcut(.leftArrow, modifiers: []).disabled(index == 0).help("Vorheriger Clip")
                Text("\(index + 1) / \(session.items.count)").monospacedDigit()
                Button { index += 1 } label: { Image(systemName: "forward.end.fill") }
                    .keyboardShortcut(.rightArrow, modifiers: []).disabled(index + 1 >= session.items.count).help("Nächster Clip")
                Spacer()
                Button { jump(-5) } label: { Image(systemName: "gobackward.5") }.help("5 Sekunden zurück")
                Button { jump(5) } label: { Image(systemName: "goforward.5") }.help("5 Sekunden vor")
                Toggle(isOn: $looping) { Image(systemName: "repeat.1") }.toggleStyle(.button).help("Wiederholen")
                Picker("Tempo", selection: $speed) {
                    ForEach([Float(0.25), 0.5, 1, 1.5, 2], id: \.self) { rate in
                        Text(String(format: "%g×", rate)).tag(rate)
                    }
                }.frame(width: 126)
                .onChange(of: speed) { _, value in
                    player.defaultRate = value
                    if player.rate != 0 { player.rate = value }
                }
            }.padding()
        }
        .frame(minWidth: 680, idealWidth: 880, minHeight: 440, idealHeight: 590)
        .preferredColorScheme(.dark)
        .onChange(of: index, initial: true) { _, _ in load() }
        .onDisappear { observation = nil; player.pause(); player.replaceCurrentItem(with: nil) }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
            guard looping, let item = note.object as? AVPlayerItem, item === player.currentItem else { return }
            player.seek(to: .zero)
            player.play()
        }
    }

    private func jump(_ delta: Double) {
        guard let end = player.currentItem?.duration.seconds, end.isFinite else { return }
        let target = max(0, min(end, player.currentTime().seconds + delta))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }

    private func load() {
        observation = nil
        failed = false
        let local = clip.local?.url
        let url = local.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? clip.cloud?.url
        player.pause()
        player.replaceCurrentItem(with: nil)
        guard let url else { failed = true; return }
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.defaultRate = speed
        player.play()
        observation = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak item] status in
                guard let item, player.currentItem === item else { return }
                failed = status == .failed
            }
    }
}
