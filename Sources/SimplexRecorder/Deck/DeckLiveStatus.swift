import AppKit
import Combine
import CoreLocation
import CoreWLAN
import Network
import UserNotifications

@MainActor
final class DeckLiveStatus: ObservableObject {
    static let shared = DeckLiveStatus()

    struct Music: Equatable {
        let title: String
        let artist: String
        let player: String
    }

    struct Notice: Identifiable, Equatable {
        let id: String
        let title: String
        let body: String
        let date: Date
        let file: URL?
    }

    @Published private(set) var music: Music?
    @Published private(set) var musicStatus = "Titelanzeige ausgeschaltet"
    @Published private(set) var network = "Netzwerkstatus wird geladen …"
    @Published private(set) var sidecar = "Sidecar-Status wird geladen …"
    @Published private(set) var notices: [Notice] = []
    @Published private(set) var noticeCount = 0
    private let location = CLLocationManager()
    private var pathMonitor: NWPathMonitor?
    private var path: NWPath?
    private var lastMusicRead = -Double.infinity
    private var sampling = false

    func requestWiFiName() { location.requestWhenInUseAuthorization() }

    func setNetworkActive(_ active: Bool) {
        if active && pathMonitor == nil {
            let monitor = NWPathMonitor()
            pathMonitor = monitor
            monitor.pathUpdateHandler = { [weak self, weak monitor] path in
                Task { @MainActor in
                    guard let self, let monitor, self.pathMonitor === monitor else { return }
                    self.path = path
                    self.updateNetwork()
                }
            }
            monitor.start(queue: DispatchQueue(label: "com.simplex.deck.network"))
        } else if !active, let monitor = pathMonitor {
            monitor.cancel()
            pathMonitor = nil
            path = nil
        }
    }

    func sample(musicEnabled: Bool, readMusic: Bool, readNetwork: Bool, readNotices: Bool, readSidecar: Bool) async {
        guard !sampling else { return }
        sampling = true
        defer { sampling = false }
        if readNetwork { updateNetwork() }
        if readSidecar {
            let label = DeckSidecar.shared.connectionLabel
            if sidecar != label { sidecar = label }
        }
        if readNotices {
            let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
            if noticeCount != delivered.count { noticeCount = delivered.count }
            let next = delivered.sorted { $0.date > $1.date }.prefix(20).map { notification in
                let content = notification.request.content
                return Notice(id: notification.request.identifier, title: content.title, body: content.body,
                              date: notification.date, file: (content.userInfo["path"] as? String).map(URL.init(fileURLWithPath:)))
            }
            if notices != next { notices = next }
        }
        guard readMusic && musicEnabled else {
            lastMusicRead = -.infinity
            setMusic(nil, status: musicEnabled ? "Keine Musik spielt" : "Titelanzeige ausgeschaltet")
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastMusicRead >= 6 else { return }
        lastMusicRead = now
        let players = [("Spotify", "com.spotify.client"), ("Music", "com.apple.Music")].filter { _, bundle in
            NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundle && !$0.isTerminated }
        }.map(\.0)
        let result = await Task.detached(priority: .utility) { Self.readPlayers(players) }.value
        setMusic(result.music, status: result.status)
    }

    private func setMusic(_ next: Music?, status: String) {
        if music != next { music = next }
        if musicStatus != status { musicStatus = status }
    }

    private func updateNetwork() {
        guard let path else { return }
        let next: String
        if let ssid = CWWiFiClient.shared().interface()?.ssid() {
            next = "WLAN · \(ssid)"
        } else if path.status != .satisfied {
            next = "Offline"
        } else if path.usesInterfaceType(.wifi) {
            next = "WLAN verbunden"
        } else if path.usesInterfaceType(.wiredEthernet) {
            next = "Ethernet verbunden"
        } else {
            next = "Netzwerk verbunden"
        }
        if network != next { network = next }
    }

    nonisolated private static func readPlayers(_ players: [String]) -> (music: Music?, status: String) {
        var couldNotRead = false
        for player in players {
            let script = """
            with timeout of 3 seconds
                if application "\(player)" is running then
                    tell application "\(player)"
                        if player state is playing then
                            set trackName to name of current track
                            set trackArtist to ""
                            try
                                set trackArtist to artist of current track
                            end try
                            return "PLAYING" & linefeed & trackName & linefeed & trackArtist
                        end if
                    end tell
                end if
            end timeout
            """
            let process = Process()
            let output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", script]
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            do {
                try process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else {
                    couldNotRead = true
                    continue
                }
                let lines = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines)
                if lines.first == "PLAYING" {
                    let title = lines.count > 1 ? String(lines[1].prefix(160)) : ""
                    let artist = lines.count > 2 ? String(lines[2].prefix(120)) : ""
                    return (Music(title: title.isEmpty ? "Titel unbekannt" : title,
                                  artist: artist, player: player == "Music" ? "Apple Music" : player), "")
                }
            } catch {
                couldNotRead = true
            }
        }
        return (nil, couldNotRead ? "Titel nicht verfügbar · Automation prüfen" : "Keine Musik spielt")
    }
}

enum DeckMediaCommand: String, CaseIterable, Identifiable {
    case previous, playPause, next

    var id: Self { self }
    var key: MediaKey {
        switch self {
        case .previous: return .previous
        case .playPause: return .playPause
        case .next: return .next
        }
    }
}
