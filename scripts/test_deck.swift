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
