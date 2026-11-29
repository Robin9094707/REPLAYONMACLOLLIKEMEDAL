import Foundation
import Network

// After construction, the connection and all mutable state are confined to the status queue.
final class MinecraftStatusQuery: @unchecked Sendable {
    private static let queue = DispatchQueue(label: "com.simplex.recorder.minecraft-status")
    private let connection: NWConnection
    private let request: Data
    private var received: [UInt8] = []
    private var completion: ((MinecraftPlayers?) -> Void)?
    private var timeout: DispatchWorkItem?

    private init(host: String, port: NWEndpoint.Port, completion: @escaping (MinecraftPlayers?) -> Void) {
        connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        request = MinecraftStatusPacket.request(host: host, port: port.rawValue)
        self.completion = completion
    }

    static func players(host: String, port: Int) async -> MinecraftPlayers? {
        guard let number = UInt16(exactly: port), let endpoint = NWEndpoint.Port(rawValue: number) else { return nil }
        return await withCheckedContinuation { continuation in
            let query = MinecraftStatusQuery(host: host, port: endpoint) { continuation.resume(returning: $0) }
            Self.queue.async { query.start() }
        }
    }

    private func start() {
        // The connection and timeout retain the query until finish clears both callbacks.
        let timeout = DispatchWorkItem { self.finish(nil) }
        self.timeout = timeout
        Self.queue.asyncAfter(deadline: .now() + 5, execute: timeout)
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                self.connection.send(content: self.request, completion: .contentProcessed { error in
                    if error == nil { self.receive() } else { self.finish(nil) }
                })
            case .failed, .cancelled: self.finish(nil)
            default: break
            }
        }
        connection.start(queue: Self.queue)
    }

    private func receive() {
        guard completion != nil else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { data, _, complete, error in
            if let data { self.received.append(contentsOf: data) }
            do {
                if let players = try MinecraftStatusPacket.response(in: self.received) {
                    self.finish(players)
                } else if complete || error != nil {
                    self.finish(nil)
                } else {
                    self.receive()
                }
            } catch {
                self.finish(nil)
            }
        }
    }

    private func finish(_ players: MinecraftPlayers?) {
        guard let completion else { return }
        self.completion = nil
        timeout?.cancel()
        timeout = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        completion(players)
    }
}
