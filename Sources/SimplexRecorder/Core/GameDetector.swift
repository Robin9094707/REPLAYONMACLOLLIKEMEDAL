import AppKit
import CoreGraphics
import ApplicationServices

struct DetectedGame: Equatable, Identifiable {
    let pid: pid_t
    let name: String
    let bundleID: String?
    /// Size (points) of the largest window – window captures adapt their crop to it.
    let windowSize: CGSize
    /// CGWindowID of the game's main (largest) window, 0 if unknown.
    let windowID: UInt32
    var id: pid_t { pid }
}

struct RunningAppInfo: Identifiable {
    let pid: pid_t
    let name: String
    let ruleKey: String
    let icon: NSImage?
    /// Why this app counts as a game (nil = not a game).
    let detection: String?
    var id: pid_t { pid }
    var isGame: Bool { detection != nil }
}

/// Watches running apps and decides whether a game is running.
/// Cheap: one CGWindowList query every few seconds plus workspace notifications.
@MainActor
final class GameDetector: ObservableObject {
    @Published private(set) var currentGame: DetectedGame?
    @Published private(set) var runningApps: [RunningAppInfo] = []
    /// The app the user was last working in (never this app) – for quick include/exclude.
    @Published private(set) var frontmostApp: RunningAppInfo?

    private let settings: AppSettings
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var categoryCache: [String: Bool] = [:]
    private var missedScans = 0
    private var minecraftProcess: NSRunningApplication?
    private var continuity = ReplayContinuity()
    private var spaceRescan: Task<Void, Never>?
    private(set) var minecraftVisible = false

    func tracksMinecraft(_ pid: pid_t) -> Bool {
        guard let app = minecraftProcess else { return false }
        return !app.isTerminated && app.processIdentifier == pid
    }
    private var lastAppsSignature = ""

    // Launchers / stores – never recorded themselves.
    private static let ignoredBundleIDs: Set<String> = [
        "com.mojang.minecraftlauncher",
        "com.valvesoftware.steam",
        "com.valvesoftware.steam.helper",
        "com.epicgames.EpicGamesLauncher",
        "com.blizzard.bna",
        "net.battle.app",
        "com.riotgames.RiotGames.RiotClient",
        "com.riotgames.leagueoflegends",
        "org.prismlauncher.PrismLauncher",
        "com.modrinth.theseus",
        "com.overwolf.curseforge",
        "com.gog.galaxy",
        "com.ea.app",
        "com.ubisoft.connect",
        "com.discordapp.Discord",
        "com.hnc.Discord",
        "com.obsproject.obs-studio",
    ]

    private static let knownGameBundleIDs: Set<String> = [
        "com.riotgames.LeagueofLegends.GameClient",
        "com.roblox.RobloxPlayer",
        "com.blizzard.worldofwarcraft",
        "com.blizzard.starcraft2",
        "com.blizzard.hearthstone",
        "com.blizzard.diablo3",
        "com.blizzard.diablo4",
        "com.apple.Chess",
        "com.innersloth.amongus",
        "com.mojang.minecraftpe",
        "net.minecraft.bedrock",
    ]

    private static let gameBundlePrefixes = [
        "unity.", "com.feralinteractive.", "com.aspyr.", "com.valvesoftware.",
        "com.blizzard.", "com.ea.", "com.capcom.", "com.ubisoft.", "com.paradoxinteractive.",
        "com.larian.", "com.coffeestain.", "com.mihoyo.", "com.hoyoverse.",
    ]

    init(settings: AppSettings) {
        self.settings = settings
    }

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
        ]
        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.scan() }
            }
            observers.append(token)
        }
        observers.append(nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                        object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.scan()
                self?.spaceRescan?.cancel()
                self?.spaceRescan = Task { @MainActor [weak self] in
                    for delay in [350, 850, 1500] {
                        do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                        self?.scan()
                    }
                }
            }
        })
        let timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
        timer.tolerance = 1
        self.timer = timer
        scan()
    }

    // MARK: Scanning

    private struct WindowSummary {
        var largestSize: CGSize = .zero
        var largestID: UInt32 = 0
        var visible = false
        var titles: [String] = []
        var hasGameSizedWindow: Bool { largestSize.width >= 320 && largestSize.height >= 240 }
    }

    func scan() {
        if let app = minecraftProcess, app.isTerminated || settings.excludedApps.contains(Self.ruleKey(for: app)) {
            minecraftProcess = nil
            continuity = ReplayContinuity()
        }
        let windows = Self.collectWindows(trackedPID: minecraftProcess?.processIdentifier)
        let me = ProcessInfo.processInfo.processIdentifier
        var games: [DetectedGame] = []
        var apps: [RunningAppInfo] = []

        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            guard pid != me, !app.isTerminated else { continue }
            let summary = windows[pid]
            var detection = classify(app, summary: summary)
            if tracksMinecraft(pid), summary?.hasGameSizedWindow == true {
                detection = "Minecraft Java Edition"
            }
            let name = displayName(for: app, detection: detection)

            if app.activationPolicy == .regular {
                apps.append(RunningAppInfo(pid: pid, name: app.localizedName ?? name,
                                           ruleKey: Self.ruleKey(for: app), icon: app.icon,
                                           detection: detection))
            }
            if detection != nil && !(tracksMinecraft(pid) && summary?.hasGameSizedWindow != true) {
                games.append(DetectedGame(pid: pid, name: name, bundleID: app.bundleIdentifier,
                                          windowSize: Self.rounded(summary?.largestSize ?? .zero),
                                          windowID: summary?.largestID ?? 0))
            }
        }

        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let frontApp = NSWorkspace.shared.frontmostApplication, frontApp.processIdentifier != me,
           frontApp.activationPolicy == .regular {
            let info = apps.first { $0.pid == frontApp.processIdentifier }
            if info?.pid != frontmostApp?.pid || info?.detection != frontmostApp?.detection {
                frontmostApp = info
            }
        }
        // Keep only a previously identified, still living Java process across F11.
        // Another foreground game and explicit exclusions always take precedence.
        minecraftVisible = false
        if let current = currentGame, let app = minecraftProcess, current.pid == app.processIdentifier {
            let summary = windows[current.pid]
            let hasWindow = summary?.hasGameSizedWindow == true
            let keep = continuity.keepDuringSwitch(sameProcess: !app.isTerminated,
                excluded: settings.excludedApps.contains(Self.ruleKey(for: app)),
                hasWindow: hasWindow, now: ProcessInfo.processInfo.systemUptime)
            if !hasWindow || !games.contains(where: { $0.pid == current.pid }) {
                games.removeAll { $0.pid == current.pid }
                if keep { games.append(current) }
                else { missedScans = 2 }
            }
        }
        let chosen = games.first(where: { $0.pid == front })
            ?? games.first(where: { $0.pid == currentGame?.pid })
            ?? games.max(by: { $0.windowSize.width * $0.windowSize.height < $1.windowSize.width * $1.windowSize.height })

        if let chosen {
            missedScans = 0
            if !tracksMinecraft(chosen.pid) {
                let app = NSRunningApplication(processIdentifier: chosen.pid)
                let titles = windows[chosen.pid]?.titles ?? []
                if let app, isJavaLike(app), titles.contains(where: Self.isMinecraftWindowTitle) {
                    minecraftProcess = app
                } else {
                    minecraftProcess = nil
                }
                continuity = ReplayContinuity()
            }
            minecraftVisible = tracksMinecraft(chosen.pid) && windows[chosen.pid]?.visible == true
            if chosen != currentGame { currentGame = chosen }
        } else if let current = currentGame {
            missedScans += 1
            let stillAlive = NSRunningApplication(processIdentifier: current.pid).map { !$0.isTerminated } ?? false
            let excluded = NSRunningApplication(processIdentifier: current.pid)
                .map { settings.excludedApps.contains(Self.ruleKey(for: $0)) } ?? false
            if missedScans >= 2 || !stillAlive || excluded {
                currentGame = nil
                missedScans = 0
            }
        }

        apps.sort { lhs, rhs in
            if lhs.isGame != rhs.isGame { return lhs.isGame }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        let signature = apps.map { "\($0.pid):\($0.detection ?? "-")" }.joined(separator: "|")
        if signature != lastAppsSignature {
            lastAppsSignature = signature
            runningApps = apps
        }
    }

    // MARK: Classification

    static func ruleKey(for app: NSRunningApplication) -> String {
        app.bundleIdentifier ?? app.executableURL?.lastPathComponent ?? app.localizedName ?? "pid-\(app.processIdentifier)"
    }

    private func classify(_ app: NSRunningApplication, summary: WindowSummary?) -> String? {
        let key = Self.ruleKey(for: app)
        if settings.excludedApps.contains(key) { return nil }
        if settings.includedApps.contains(key) { return "Manuell als Spiel markiert" }

        guard let summary, summary.hasGameSizedWindow else { return nil }

        let bundleID = app.bundleIdentifier ?? ""
        if Self.ignoredBundleIDs.contains(bundleID) { return nil }

        // Minecraft Java Edition runs inside a plain `java` process.
        if isJavaLike(app),
           summary.titles.contains(where: Self.isMinecraftWindowTitle),
           !bundleID.localizedCaseInsensitiveContains("launcher") {
            return "Minecraft Java Edition"
        }

        if bundleID.hasPrefix("com.apple.") {
            return Self.knownGameBundleIDs.contains(bundleID) ? "Bekanntes Spiel" : nil
        }
        if Self.knownGameBundleIDs.contains(bundleID) { return "Bekanntes Spiel" }
        if Self.gameBundlePrefixes.contains(where: { bundleID.hasPrefix($0) }) { return "Spiele-Engine / Publisher erkannt" }

        let path = app.bundleURL?.path ?? app.executableURL?.path ?? ""
        if path.contains("/steamapps/common/") { return "Steam-Spiel" }
        if path.contains("/Epic Games/") { return "Epic-Games-Spiel" }
        if path.localizedCaseInsensitiveContains("/CrossOver/") || path.localizedCaseInsensitiveContains("/Whisky/") {
            return nil
        }

        if isGameCategory(app) { return "App-Kategorie „Spiele“" }
        return nil
    }

    /// Resolves the Java game process independently of recording rules and the launcher.
    func minecraftApplication() -> NSRunningApplication? {
        let windows = Self.collectWindows()
        let candidates = NSWorkspace.shared.runningApplications.filter { app in
            guard !app.isTerminated, isJavaLike(app),
                  !Self.ignoredBundleIDs.contains(app.bundleIdentifier ?? ""),
                  app.bundleIdentifier?.localizedCaseInsensitiveContains("launcher") != true,
                  app.localizedName?.localizedCaseInsensitiveContains("launcher") != true,
                  windows[app.processIdentifier]?.hasGameSizedWindow == true else { return false }
            let titles = windows[app.processIdentifier]?.titles ?? []
            if titles.contains(where: Self.isMinecraftWindowTitle) { return true }
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.20)
            var values: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &values) == .success,
                  let axWindows = values as? [AXUIElement] else { return false }
            return axWindows.prefix(5).contains { window in
                var name: CFTypeRef?
                return AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &name) == .success
                    && (name as? String).map(Self.isMinecraftWindowTitle) == true
            }
        }
        let preferredPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return candidates.first { $0.processIdentifier == preferredPID }
            ?? candidates.first { $0.processIdentifier == frontmostApp?.pid }
            ?? (candidates.count == 1 ? candidates[0] : nil)
    }

    private static func isMinecraftWindowTitle(_ title: String) -> Bool {
        title.localizedCaseInsensitiveContains("Minecraft") && !title.localizedCaseInsensitiveContains("Launcher")
    }

    private func isJavaLike(_ app: NSRunningApplication) -> Bool {
        let exe = app.executableURL?.lastPathComponent.lowercased() ?? ""
        let name = app.localizedName?.lowercased() ?? ""
        let bundle = app.bundleIdentifier?.lowercased() ?? ""
        return exe == "java" || exe == "javaw" || name == "java" || name.hasPrefix("minecraft")
            || bundle.contains("java") || bundle.contains("openjdk") || app.bundleIdentifier == nil
    }

    private func isGameCategory(_ app: NSRunningApplication) -> Bool {
        guard let url = app.bundleURL else { return false }
        if let cached = categoryCache[url.path] { return cached }
        let category = Bundle(url: url)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String ?? ""
        let result = category.contains("games")
        categoryCache[url.path] = result
        return result
    }

    private func displayName(for app: NSRunningApplication, detection: String?) -> String {
        if detection == "Minecraft Java Edition" { return "Minecraft" }
        return app.localizedName ?? app.executableURL?.lastPathComponent ?? "Spiel"
    }

    private static func rounded(_ size: CGSize) -> CGSize {
        CGSize(width: (size.width / 8).rounded() * 8, height: (size.height / 8).rounded() * 8)
    }

    private static func collectWindows(trackedPID: pid_t? = nil) -> [pid_t: WindowSummary] {
        guard let list = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return [:]
        }
        var result: [pid_t: WindowSummary] = [:]
        for window in list {
            guard let pidNumber = window[kCGWindowOwnerPID as String] as? Int,
                  let layer = window[kCGWindowLayer as String] as? Int else { continue }
            let pid = pid_t(pidNumber)
            let visible = (window[kCGWindowIsOnscreen as String] as? Bool) == true
            let tracked = trackedPID == pid
            guard layer == 0 || (tracked && visible && layer > 0) else { continue }
            var summary = result[pid] ?? WindowSummary()
            if let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
               let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
               (!tracked || (rect.width >= 320 && rect.height >= 240)),
               (tracked && visible != summary.visible ? visible :
                    rect.width * rect.height > summary.largestSize.width * summary.largestSize.height) {
                summary.visible = visible
                summary.largestSize = rect.size
                summary.largestID = (window[kCGWindowNumber as String] as? UInt32)
                    ?? UInt32(truncatingIfNeeded: (window[kCGWindowNumber as String] as? Int) ?? 0)
            }
            if let title = window[kCGWindowName as String] as? String, !title.isEmpty {
                summary.titles.append(title)
            }
            result[pid] = summary
        }
        return result
    }
}
