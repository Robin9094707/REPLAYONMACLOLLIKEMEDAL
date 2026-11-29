import Foundation

@main
enum DeckSmokeTest {
    static func main() throws {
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
        precondition(DeckGridPlan.rows(spans: [2, 1, 2, 1, 1], columns: 3) == [[0, 1], [2, 3], [4]])
        precondition(DeckGridPlan.rows(spans: [2, 1], columns: 1) == [[0], [1]])
        precondition(MinecraftCommandBatch.commands(" list\r\n\n /say Hallo\n//set stone ") == ["/list", "/say Hallo", "//set stone"])
        precondition(MinecraftCommandBatch.commands("/\n") == nil)
        precondition(MinecraftCommandBatch.commands(String(repeating: "a", count: 256)) == nil)
        precondition(MinecraftCommandBatch.commands(Array(repeating: "/list", count: 33).joined(separator: "\n")) == nil)
        precondition(MinecraftCommandBatch.isChatKey("T") && !MinecraftCommandBatch.isChatKey(""))
        precondition(!DeckButton(title: "Minecraft", steps: [DeckStep(action: .minecraft, value: "/list")]).remoteAllowed)
        precondition(DeckButton(title: "Uhr", steps: [], size: .wide, widget: .clock).valid)
        precondition(DeckWidget.allCases.allSatisfy { DeckButton.symbols.contains($0.symbol) })
        precondition(DeckAction.shell.isValid("printf 'Hallo'") && !DeckAction.shell.isValid(""))

        var customized = migrated
        customized.theme = .blocks
        customized.animateArtwork = false
        customized.buttons[0].mark = .placeholder
        customized.buttons[0].placeholder = "SMP"
        customized.buttons[0].accent = "#6E975C"
        customized.buttons[0].artwork = DeckArtwork(id: UUID(), format: .gif, aspect: 1.5)
        let roundtrip = try JSONDecoder().decode(DeckConfiguration.self, from: JSONEncoder().encode(customized))
        precondition(roundtrip.theme == .blocks && roundtrip.animateArtwork == false)
        precondition(roundtrip.buttons[0].id == migrated.buttons[0].id)
        precondition(roundtrip.buttons[0].placeholder == "SMP" && roundtrip.buttons[0].artwork == customized.buttons[0].artwork)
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
}
