import Foundation
import AppKit

@main
enum DeckSmokeTest {
    @MainActor static func main() throws {
        let configuration = DeckConfiguration()
        let data = try JSONEncoder().encode(configuration)
        let restored = try JSONDecoder().decode(DeckConfiguration.self, from: data)
        precondition(!restored.ipadEnabled && restored.sharing == .ask)
        precondition(restored.buttons.allSatisfy(\.valid))
        precondition(restored.buttons.first?.serverHost == "simplexsmp.eu")

        var script = DeckButton(title: "Skript", steps: [DeckStep(action: .script, value: "/tmp/test.sh")])
        precondition(script.valid && !script.remoteAllowed)
        script.allowRemoteScripts = true
        precondition(script.remoteAllowed)
        precondition(!DeckAction.link.isValid("file:///tmp/test.sh"))
        precondition(!DeckAction.prism.isValid("--help"))
        precondition(!DeckAction.wait.isValid("nan"))
        precondition(DeckAction.wait.isValid("0.5"))

        let legacy = #"{"buttons":[{"id":"7CDAB8F3-0951-4D08-B87B-7548E71774AD","title":"Alt","symbol":"bolt.fill","color":"blue","serverStatus":false,"host":"simplexsmp.eu","port":25565,"allowRemoteScripts":false,"steps":[{"id":"31FA60E1-C170-472E-B18F-2975817BAC43","action":"clip","value":""}]}],"ipadEnabled":true,"sharing":"ask","shareScreen":false}"#
        let migrated = try JSONDecoder().decode(DeckConfiguration.self, from: Data(legacy.utf8))
        precondition(migrated.buttons.first?.tileSize == .standard && migrated.buttons.first?.valid == true)
        precondition(migrated.ipadEnabled && migrated.tileDensity == nil)
        try verifyMinecraftControls(migrated)
        try verifyGridInput(migrated)
        try verifyLiveDeck(migrated)
        let tiles = [DeckTileSize.wide, .standard, .wide, .standard, .standard].map {
            DeckButton(title: "Kachel", size: $0)
        }
        let initial = DeckGridPlan.positions(for: tiles, columns: 3)
        precondition(initial == [DeckPosition(row: 0, column: 0), DeckPosition(row: 0, column: 2),
                                 DeckPosition(row: 1, column: 0), DeckPosition(row: 1, column: 2),
                                 DeckPosition(row: 2, column: 0)])
        let isolated = DeckPosition(row: 3, column: 1)
        let placed = DeckGridPlan.moving(tiles, index: 0, to: isolated, columns: 3)
        precondition(DeckGridPlan.positions(for: placed, columns: 3) == [isolated] + Array(initial.dropFirst()))
        let singleColumn = DeckGridPlan.positions(for: placed, columns: 1)
        precondition(Set(singleColumn).count == tiles.count && singleColumn.allSatisfy { $0.column == 0 })
        let swapped = DeckGridPlan.moving(tiles, index: 0, to: initial[2], columns: 3)
        precondition(swapped[2].position == initial[0] && swapped[0].position == initial[2])
        let overlapping = DeckGridPlan.moving(tiles, index: 0, to: DeckPosition(row: 1, column: 1), columns: 3)
        let overlapPositions = DeckGridPlan.positions(for: overlapping, columns: 3)
        let occupied = overlapping.indices.flatMap { index in
            (0..<overlapping[index].tileSize.columns).map {
                DeckPosition(row: overlapPositions[index].row, column: overlapPositions[index].column + $0)
            }
        }
        precondition(Set(occupied).count == occupied.count)
        precondition(MinecraftCommandBatch.commands(" list\r\n\n /say Hallo\n//set stone ") == ["/list", "/say Hallo", "//set stone"])
        precondition(MinecraftCommandBatch.commands("/\n") == nil)
        precondition(MinecraftCommandBatch.commands(String(repeating: "a", count: 256)) == nil)
        precondition(MinecraftCommandBatch.commands(Array(repeating: "/list", count: 33).joined(separator: "\n")) == nil)
        precondition(MinecraftDeckKey(name: "T").valid && !MinecraftDeckKey(name: "").valid)
        precondition(!DeckButton(title: "Minecraft", steps: [DeckStep(action: .minecraft, value: "/list")]).remoteAllowed)
        precondition(DeckButton(title: "Uhr", steps: [], size: .wide, widget: .clock).valid)
        precondition(DeckWidget.allCases.allSatisfy { DeckButton.symbols.contains($0.symbol) })
        precondition(DeckAction.shell.isValid("printf 'Hallo'") && !DeckAction.shell.isValid(""))

        var customized = migrated
        customized.theme = .blocks
        customized.themeOverrides = ["blocks": DeckThemeOverrides(cornerRadius: 1, landscape: false)]
        customized.animateArtwork = false
        customized.buttons[0].mark = .placeholder
        customized.buttons[0].placeholder = "SMP"
        customized.buttons[0].accent = "#6E975C"
        customized.buttons[0].artwork = DeckArtwork(id: UUID(), format: .gif, aspect: 1.5)
        customized.buttons[0].position = isolated
        let roundtrip = try JSONDecoder().decode(DeckConfiguration.self, from: JSONEncoder().encode(customized))
        precondition(roundtrip.theme == .blocks && roundtrip.animateArtwork == false)
        precondition(roundtrip.buttons[0].id == migrated.buttons[0].id)
        precondition(roundtrip.buttons[0].placeholder == "SMP" && roundtrip.buttons[0].artwork == customized.buttons[0].artwork)
        precondition(roundtrip.buttons[0].position == isolated && roundtrip.themeOverrides?["blocks"]?.landscape == false)
        let art = DeckButton(title: "GIF", steps: [], artwork: customized.buttons[0].artwork, mark: .image, decorative: true)
        precondition(art.valid && art.isArtworkOnly && !art.remoteAllowed)
        let link = DeckButton(title: "SMP", steps: [DeckStep(action: .link, value: "simplexsmp.eu")])
        precondition(link.valid && link.isSingleLink && link.steps[0].input == "https://simplexsmp.eu")
        precondition(!DeckAction.link.isValid(DeckLink.normalized("file:///tmp/test.sh")))
        precondition(DeckHexColor.packedRGB("#6e975C") == 0x6e975c)
        precondition(DeckHexColor.packedRGB("-00001") == nil && DeckHexColor.packedRGB("##FFFFF") == nil)
        var widget = DeckButton(title: "Auslastung", steps: [], widget: .script, scriptWidget: DeckScriptDefinition())
        precondition(widget.valid)
        widget.scriptWidget?.source = "  "
        precondition(!widget.valid)

        var peer = DeckPeer(lastSeen: 10, visible: true)
        let request = UUID()
        precondition(!peer.consume(token: UUID(), request: request))
        precondition(peer.consume(token: peer.token, request: request))
        precondition(!peer.consume(token: peer.token, request: request))
        precondition(peer.isReachable(at: 22) && !peer.isReachable(at: 23))

        let host = "simplexsmp.eu"
        let query = MinecraftStatusPacket.request(host: host, port: 25565)
        var expected: [UInt8] = [UInt8(host.utf8.count + 10), 0, 255, 255, 255, 255, 15, UInt8(host.utf8.count)]
        expected += host.utf8
        expected += [99, 221, 1, 1, 0, 9, 1]
        expected += Array(repeating: 0, count: 8)
        precondition(Array(query) == expected)

        let json = Array(#"{"players":{"online":13,"max":60}}"#.utf8)
        let frame = [UInt8(json.count + 2), 0, UInt8(json.count)] + json
        for count in 0..<frame.count {
            let players = try MinecraftStatusPacket.response(in: Array(frame.prefix(count)))
            precondition(players == nil)
        }
        let players = try MinecraftStatusPacket.response(in: frame + [9, 1, 0])
        precondition(players == MinecraftPlayers(online: 13, max: 60))
        for invalid: [UInt8] in [[255, 255, 255, 255, 255], [2, 1, 0]] {
            do {
                _ = try MinecraftStatusPacket.response(in: invalid)
                preconditionFailure("Invalid status packet was accepted")
            } catch MinecraftStatusPacket.Problem.invalidPacket {}
        }
        print("Simplex Deck smoke tests passed")
    }

    private static func verifyLiveDeck(_ legacy: DeckConfiguration) throws {
        precondition(legacy.musicMetadata == nil && legacy.backgroundVideo == nil)
        var live = DeckButton(title: "Live", steps: [], size: .fullRow, widget: .live)
        precondition(live.valid && live.displayedLiveSections == DeckLiveSection.allCases)
        live.liveSections = []
        precondition(!live.valid)
        live.liveSections = [.music, .network]
        live.pressSound = DeckMediaFile(id: UUID(), name: "tap.wav")
        let tiles = [live, DeckButton(title: "Four", size: .quadruple), DeckButton(title: "Three", size: .triple)]
        let layout = DeckGridPlan.positions(for: tiles, columns: 4)
        precondition(layout == (0..<3).map { DeckPosition(row: $0, column: 0) })
        precondition(DeckGridPlan.positions(for: tiles, columns: 2) == layout)
        var config = legacy
        config.buttons.append(live)
        config.musicMetadata = true
        config.animatedBackgrounds = ["blocks": true]
        config.backgroundVideo = DeckMediaFile(id: UUID(), name: "space.mp4")
        let decoded = try JSONDecoder().decode(DeckConfiguration.self, from: JSONEncoder().encode(config))
        precondition(decoded.musicMetadata == true && decoded.animatedBackgrounds?["blocks"] == true)
        precondition(decoded.backgroundVideo == config.backgroundVideo && decoded.buttons.last?.pressSound == live.pressSound)
        precondition(decoded.buttons.last?.displayedLiveSections == [.music, .network])
        for action in DeckAction.powerActions {
            var power = DeckButton(title: action.title, allowRemoteScripts: true, steps: [DeckStep(action: action)])
            precondition(power.valid && !power.remoteAllowed)
            power.steps.append(DeckStep(action: .wait, value: "1"))
            precondition(!power.valid)
        }
    }

    private static func verifyMinecraftControls(_ legacy: DeckConfiguration) throws {
        precondition(legacy.minecraftDefaults == MinecraftDeckControls())
        let physicalE = MinecraftDeckKey(name: "E", code: 14)
        var settings = legacy
        settings.minecraftControls = MinecraftDeckControls(chatKey: physicalE, chatDelay: 0.4, interval: 1)
        settings.toolbarMode = .hideInFullScreen
        settings.gridSpacing = .tight
        let encoded = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(DeckConfiguration.self, from: encoded)
        precondition(decoded.minecraftDefaults.chatKey == physicalE && decoded.minecraftDefaults.chatDelay == 0.4)
        precondition(decoded.gridSpacing == .tight)
        precondition(decoded.toolbarMode?.hides(fullScreen: true) == true)
        precondition(decoded.toolbarMode?.hides(fullScreen: false) == false)
        precondition(DeckToolbarMode.hidden.hides(fullScreen: false) && !DeckToolbarMode.shown.hides(fullScreen: true))
        let legacyStep = #"{"id":"31FA60E1-C170-472E-B18E-2975817BAC43","action":"minecraft","value":"/list","minecraftChatKey":"T","minecraftInterval":0.5}"#
        var step = try JSONDecoder().decode(DeckStep.self, from: Data(legacyStep.utf8))
        let defaults = decoded.minecraftDefaults
        precondition(step.minecraftControls(defaults: defaults).chatKey.name == "T")
        precondition(step.minecraftControls(defaults: defaults).interval == 0.5)
        step.resetMinecraftControls()
        precondition(!step.hasCustomMinecraftControls && step.minecraftControls(defaults: defaults) == defaults)
        var changed = defaults
        changed.submitKey = MinecraftDeckKey(name: "enter")
        step.updateMinecraftControls(changed, defaults: defaults)
        precondition(step.customMinecraftChatKey == nil && step.minecraftSubmitKey == changed.submitKey)
        precondition(step.minecraftControls(defaults: .init()).chatKey.name == "t")
        precondition(step.minecraftControls(defaults: defaults).valid)
        precondition(!MinecraftDeckKey(name: "E", code: 128).valid)
        step.minecraftChatDelay = 0
        precondition(!DeckButton(title: "Makro", steps: [step]).valid)
    }

    @MainActor
    private static func verifyGridInput(_ legacy: DeckConfiguration) throws {
        let buttons = legacy.buttons + [DeckButton(title: "Breit", size: .wide)]
        let grid = DeckGridGeometry(buttons: buttons, columns: 4, width: 436, spacing: 12,
                                    tileHeights: [80, 130], emptyRowHeight: 100, editing: true)
        let origin = CGPoint(x: 28, y: 50)
        let empty = CGPoint(x: 366, y: 180)
        let target = DeckPosition(row: 1, column: 3)
        guard let legacyTile = grid.tile(at: origin),
              let wide = grid.tile(at: CGPoint(x: 255, y: 50)) else {
            preconditionFailure("Expected hit on an existing tile")
        }
        precondition(legacyTile.id == legacy.buttons[0].id && grid.tile(at: empty) == nil)
        precondition(grid.destination(at: empty, for: legacyTile, grabbedColumn: 0) == target)
        precondition(grid.destination(at: empty, for: wide, grabbedColumn: 1) == DeckPosition(row: 1, column: 2))
        precondition(grid.destination(at: CGPoint(x: 440, y: 180), for: legacyTile, grabbedColumn: 0) == nil)

        _ = NSApplication.shared
        let root = NSView(frame: CGRect(x: 0, y: 0, width: grid.width + 20, height: grid.height + 20))
        let view = DeckGridInputView(frame: CGRect(x: 10, y: 10, width: grid.width, height: grid.height))
        root.addSubview(view)
        view.configure(geometry: grid, selected: nil, accent: .systemBlue, radius: 4)
        precondition(view.hitTest(root.convert(origin, from: view)) === view)
        precondition(view.hitTest(root.convert(empty, from: view)) == nil)
        var edited: UUID?
        var selected: UUID?
        var placements: [DeckPosition] = []
        view.edit = { edited = $0 }
        view.select = { selected = $0 }
        view.place = { id, position in
            precondition(id == legacyTile.id)
            placements.append(position)
        }
        func event(_ type: NSEvent.EventType, at point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [],
                               timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, at: origin))
        view.mouseDragged(with: event(.leftMouseDragged, at: empty))
        precondition(placements.isEmpty && edited == nil)
        view.mouseUp(with: event(.leftMouseUp, at: empty))
        precondition(placements == [target] && edited == nil)
        view.mouseDown(with: event(.leftMouseDown, at: origin))
        view.mouseUp(with: event(.leftMouseUp, at: origin))
        precondition(edited == legacyTile.id)
        let handle = CGPoint(x: 82, y: 20)
        view.mouseDown(with: event(.leftMouseDown, at: handle))
        view.mouseUp(with: event(.leftMouseUp, at: handle))
        precondition(selected == legacyTile.id)
        view.configure(geometry: grid, selected: legacyTile, accent: .systemBlue, radius: 4)
        view.mouseDown(with: event(.leftMouseDown, at: empty))
        precondition(placements == [target, target] && selected == nil)

        var moved = legacy
        moved.buttons = DeckGridPlan.moving(legacy.buttons, index: 0, to: target, columns: 4)
        let saved = try JSONDecoder().decode(DeckConfiguration.self, from: JSONEncoder().encode(moved))
        precondition(saved.buttons[0].id == legacyTile.id && saved.buttons[0].position == target)
        precondition(saved.buttons[0].steps.first?.action == .clip)
    }
}
