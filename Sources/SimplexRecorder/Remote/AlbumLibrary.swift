import AVKit
import SwiftUI

struct RelayAlbum: Identifiable, Decodable {
    let id: String
    let name: String
    let clipIds: [String]
    let shareUrl: URL?
}

struct RelayLibraryClip: Identifiable, Decodable {
    let id: String
    let name: String
    let game: String
    let created: Double
    let url: URL
    let thumbUrl: URL?
    let shareUrl: URL?
    let duration: Double?
    let size: Int64?

    var date: Date { Date(timeIntervalSince1970: created) }
}

struct RelayLibrary: Decodable {
    let clips: [RelayLibraryClip]
    let albums: [RelayAlbum]?
}

struct AlbumAPI: Equatable {
    let base: URL
    let password: String

    struct Change: Encodable {
        var name: String?
        var shared: Bool?
        var add: [String]?
        var remove: [String]?
    }

    func library() async throws -> RelayLibrary {
        try JSONDecoder().decode(RelayLibrary.self, from: await request("api/clips"))
    }

    func save(_ change: Change, album: RelayAlbum? = nil) async throws -> RelayAlbum {
        let path = album.map { "api/albums/\($0.id)" } ?? "api/albums"
        let data = try await request(path, method: album == nil ? "POST" : "PATCH",
                                     body: JSONEncoder().encode(change))
        return try JSONDecoder().decode(RelayAlbum.self, from: data)
    }

    func delete(_ album: RelayAlbum) async throws {
        _ = try await request("api/albums/\(album.id)", method: "DELETE")
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent(path), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("Bearer \(password)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONDecoder().decode(APIError.self, from: data))?.error
            throw APIError(error: message ?? "Relay meldet HTTP \(status).")
        }
        return data
    }

    private struct APIError: LocalizedError, Decodable {
        let error: String
        var errorDescription: String? { error }
    }
}

struct AlbumServer: Identifiable, Equatable {
    let id: String
    let title: String
    let api: AlbumAPI
}

enum ClipDateFilter: String, CaseIterable, Identifiable {
    case any = "Jeder Zeitraum"
    case today = "Heute"
    case week = "Letzte 7 Tage"
    case month = "Letzte 30 Tage"
    case day = "Bestimmtes Datum"

    var id: Self { self }

    func includes(_ date: Date, day: Date, now: Date = .now) -> Bool {
        let calendar = Calendar.current
        switch self {
        case .any: return true
        case .today: return calendar.isDate(date, inSameDayAs: now)
        case .day: return calendar.isDate(date, inSameDayAs: day)
        case .week, .month:
            let start = calendar.startOfDay(for: now)
            let days = self == .week ? 7 : 30
            guard let firstDay = calendar.date(byAdding: .day, value: 1 - days, to: start),
                  let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
            return date >= firstDay && date < tomorrow
        }
    }

    static func matches(_ query: String, date: Date, fields: [String]) -> Bool {
        let terms = query.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return true }
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let isoDay = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let dates = [isoDay,
                     date.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: Locale(identifier: "de_DE"))),
                     date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: "de_DE")))]
        let haystack = (fields + dates).joined(separator: " ")
        return terms.allSatisfy { haystack.localizedStandardContains(String($0)) }
    }
}

/// Native album management shared by the iPhone and Mac clients.
struct AlbumLibraryView: View {
    let servers: [AlbumServer]
    var preselectedClips: Set<String> = []

    @Environment(\.dismiss) private var dismiss
    @State private var serverID = ""
    @State private var library: RelayLibrary?
    @State private var albumID: String?
    @State private var selection = Set<String>()
    @State private var search = ""
    @State private var playing: RelayLibraryClip?
    @State private var editingName = false
    @State private var renaming = false
    @State private var name = ""
    @State private var confirmation: Confirmation?
    @State private var busy = false
    @State private var loadID = UUID()
    @State private var error: String?

    private enum Confirmation: String, Identifiable {
        case share = "Album freigeben"
        case revoke = "Freigabe beenden"
        case delete = "Album löschen"

        var id: Self { self }
        var description: String {
            switch self {
            case .share: return "Alle Personen mit dem Link können die Clips im Album ansehen."
            case .revoke: return "Der Albumlink wird deaktiviert. Einzelne Clip-Links bleiben verfügbar."
            case .delete: return "Die Clips bleiben in der Bibliothek und in anderen Alben."
            }
        }
    }

    private var server: AlbumServer? { servers.first { $0.id == serverID } }
    private var album: RelayAlbum? { library?.albums?.first { $0.id == albumID } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if servers.count > 1 {
                    Picker("Server", selection: $serverID) {
                        ForEach(servers) { Text($0.title).tag($0.id) }
                    }
                    .padding(.horizontal)
                    .disabled(busy)
                }
                content
            }
            .navigationTitle("Alben")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Aktualisieren", systemImage: "arrow.clockwise") {
                        if let server { Task { await load(server) } }
                    }
                    .disabled(server == nil || busy)
                }
            }
            .task(id: serverID) {
                if serverID.isEmpty, let first = servers.first {
                    serverID = first.id
                    return
                }
                guard let server else { return }
                library = nil
                albumID = nil
                selection = servers.first?.id == server.id ? preselectedClips : []
                await load(server)
            }
            .alert(renaming ? "Album umbenennen" : "Neues Album", isPresented: $editingName) {
                TextField("Albumname", text: $name)
                Button("Abbrechen", role: .cancel) {}
                Button("Speichern") { saveName() }
            }
            .alert(item: $confirmation) { action in
                Alert(title: Text(action.rawValue), message: Text(action.description),
                      primaryButton: action == .share
                        ? .default(Text(action.rawValue)) { confirm(action) }
                        : .destructive(Text(action.rawValue)) { confirm(action) },
                      secondaryButton: .cancel())
            }
            .sheet(item: $playing) { clip in
                AlbumClipPlayer(clip: clip)
            }
        }
        #if os(macOS)
        .frame(minWidth: 650, minHeight: 520)
        #endif
    }

    @ViewBuilder
    private var content: some View {
        List {
            if let error {
                Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
            }
            if busy { ProgressView() }
            if servers.isEmpty {
                Text("Richte einen Relay-Server ein, um gemeinsame Alben zu nutzen.")
            } else if let library {
                if let albums = library.albums {
                    Section("Alben") {
                        Picker("Ansicht", selection: $albumID) {
                            Text("Alle Serverclips").tag(nil as String?)
                            ForEach(albums) { item in
                                Text("\(item.name) (\(item.clipIds.count))").tag(Optional(item.id))
                            }
                        }
                        .onChange(of: albumID) { _, _ in selection.removeAll() }
                        Button("Neues Album", systemImage: "folder.badge.plus") { edit(nil) }
                        if let album {
                            Menu("Album verwalten", systemImage: "ellipsis.circle") {
                                if let url = album.shareUrl {
                                    ShareLink(item: url) { Label("Albumlink teilen", systemImage: "square.and.arrow.up") }
                                    Button("Freigabe beenden", role: .destructive) { confirmation = .revoke }
                                } else {
                                    Button("Albumlink erstellen") { confirmation = .share }
                                }
                                Button("Umbenennen") { edit(album) }
                                Button("Album löschen", role: .destructive) { confirmation = .delete }
                            }
                        }
                    }
                    .disabled(busy)
                    clipList(library.clips, albums: albums)
                } else {
                    Text("Aktualisiere relay.py auf dem Server, um Alben zu verwenden.")
                    clipList(library.clips, albums: [])
                }
            }
        }
        .searchable(text: $search, prompt: "Titel, Spiel oder Datum")
    }

    private func clipList(_ clips: [RelayLibraryClip], albums: [RelayAlbum]) -> some View {
        let memberIDs = album.map { Set($0.clipIds) }
        let shown = clips.filter {
            (memberIDs?.contains($0.id) ?? true) && ClipDateFilter.matches(search, date: $0.date, fields: [$0.name, $0.game])
        }
        return Section(album?.name ?? "Serverclips") {
            if !selection.isEmpty {
                Menu("\(selection.count) ausgewählt · Zum Album", systemImage: "folder.badge.plus") {
                    ForEach(albums) { target in
                        Button(target.name) { change(target, .init(add: Array(selection))) }
                    }
                    Button("Neues Album") { edit(nil) }
                }
                if let album {
                    Button("Aus Album entfernen", systemImage: "minus.circle") {
                        change(album, .init(remove: Array(selection)))
                    }
                }
            }
            if shown.isEmpty { Text("Keine Clips in dieser Ansicht").foregroundStyle(.secondary) }
            ForEach(shown) { clip in
                HStack(spacing: 12) {
                    Button {
                        if !selection.insert(clip.id).inserted { selection.remove(clip.id) }
                    } label: {
                        Image(systemName: selection.contains(clip.id) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selection.contains(clip.id) ? Color.accentColor : .secondary)
                            .font(.title3)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(selection.contains(clip.id) ? "Auswahl aufheben" : "Clip auswählen")
                    Button { playing = clip } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: clip.thumbUrl) { image in
                                image.resizable().scaledToFill()
                            } placeholder: {
                                Image(systemName: "play.rectangle").foregroundStyle(.secondary)
                            }
                            .frame(width: 72, height: 42).clipped()
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(clip.name).fontWeight(.medium).lineLimit(1)
                                Text("\(clip.game) · \(clip.date.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "play.circle").foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .disabled(busy)
    }

    private func load(_ server: AlbumServer) async {
        let id = UUID()
        loadID = id
        busy = true
        defer { if id == loadID { busy = false } }
        do {
            let updated = try await server.api.library()
            guard id == loadID, server.id == serverID, !Task.isCancelled else { return }
            library = updated
            error = nil
            selection.formIntersection(updated.clips.map(\.id))
            if let albumID, !(updated.albums?.contains { $0.id == albumID } ?? false) {
                self.albumID = nil
            }
        } catch {
            if id == loadID, !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func edit(_ album: RelayAlbum?) {
        renaming = album != nil
        name = album?.name ?? ""
        editingName = true
    }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 120, let server else {
            error = "Der Albumname muss 1 bis 120 Zeichen haben."
            return
        }
        let target = renaming ? album : nil
        let initial = Array(selection)
        perform(server) {
            let saved = try await server.api.save(.init(name: trimmed, add: target == nil ? initial : nil), album: target)
            selection.removeAll()
            albumID = saved.id
        }
    }

    private func change(_ album: RelayAlbum, _ change: AlbumAPI.Change) {
        guard let server else { return }
        perform(server) {
            _ = try await server.api.save(change, album: album)
            selection.removeAll()
        }
    }

    private func confirm(_ action: Confirmation) {
        guard let album, let server else { return }
        switch action {
        case .share: change(album, .init(shared: true))
        case .revoke: change(album, .init(shared: false))
        case .delete:
            perform(server) {
                try await server.api.delete(album)
                albumID = nil
            }
        }
    }

    private func perform(_ server: AlbumServer, operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            do {
                try await operation()
                await load(server)
            } catch {
                let message = error.localizedDescription
                await load(server)
                self.error = message
            }
        }
    }
}

struct AlbumClipPlayer: View {
    let clip: RelayLibraryClip
    @State private var player: AVPlayer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            HStack {
                Text(clip.name).font(.headline)
                Spacer()
                Button("Schließen") { dismiss() }
            }
            .padding()
            VideoPlayer(player: player).aspectRatio(16 / 9, contentMode: .fit)
        }
        .onAppear {
            let player = AVPlayer(url: clip.url)
            self.player = player
            player.play()
        }
        .onDisappear { player?.pause() }
    }
}
