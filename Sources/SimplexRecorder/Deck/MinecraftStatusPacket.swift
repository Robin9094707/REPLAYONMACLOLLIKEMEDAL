import Foundation

struct MinecraftPlayers: Decodable, Equatable {
    let online: Int
    let max: Int
}

enum MinecraftStatusPacket {
    enum Problem: Error { case invalidPacket }

    private static let limit = 1_048_576

    static func request(host: String, port: UInt16) -> Data {
        let name = Array(host.utf8)
        var handshake: [UInt8] = [0]
        handshake += varInt(UInt32.max)
        handshake += varInt(UInt32(name.count))
        handshake += name
        handshake += [UInt8(port >> 8), UInt8(port & 255), 1]
        // A ping follows the status request because some servers wait for both packets.
        var request = Data(varInt(UInt32(handshake.count)))
        request.append(contentsOf: handshake)
        request.append(contentsOf: [1, 0, 9, 1])
        request.append(contentsOf: Array(repeating: 0, count: 8))
        return request
    }

    static func response(in bytes: [UInt8]) throws -> MinecraftPlayers? {
        var index = 0
        guard let length = try readVarInt(bytes, &index) else { return nil }
        guard (2...limit).contains(length) else { throw Problem.invalidPacket }
        guard bytes.count - index >= length else { return nil }
        let packet = Array(bytes[index..<(index + length)])
        index = 0
        guard try readVarInt(packet, &index) == 0, let jsonLength = try readVarInt(packet, &index),
              jsonLength == packet.count - index else { throw Problem.invalidPacket }
        struct Status: Decodable { let players: MinecraftPlayers }
        let players = try JSONDecoder().decode(Status.self, from: Data(packet[index...])).players
        guard players.online >= 0, players.max >= 0 else { throw Problem.invalidPacket }
        return players
    }

    private static func readVarInt(_ bytes: [UInt8], _ index: inout Int) throws -> Int? {
        var value: UInt32 = 0
        for shift in stride(from: 0, through: 28, by: 7) {
            guard index < bytes.count else { return nil }
            let byte = bytes[index]
            index += 1
            guard shift < 28 || byte <= 15 else { throw Problem.invalidPacket }
            value |= UInt32(byte & 127) << shift
            if byte & 128 == 0 { return Int(value) }
        }
        throw Problem.invalidPacket
    }

    private static func varInt(_ value: UInt32) -> [UInt8] {
        var remaining = value
        var bytes: [UInt8] = []
        while remaining >= 128 {
            bytes.append(UInt8(remaining & 127) | 128)
            remaining >>= 7
        }
        bytes.append(UInt8(remaining))
        return bytes
    }
}
