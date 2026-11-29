import Foundation

enum DeckScriptEngine {
    struct Output: Decodable {
        var value: String?
        var detail: String?
        var progress: Double?
        var icon: String?
        var color: String?
        var error: String?
    }

    struct Metrics: Encodable {
        struct Server: Encodable {
            var online: Int
            var max: Int
        }

        var cpuPercent: Int
        var memoryPercent: Int
        var diskFreeGB: Double
        var replaySeconds: Int
        var recording: Bool
        var time: Double
        var simplexSMP: Server?
    }

    private struct Request: Encodable {
        let source: String
        let mac: Metrics
    }

    enum Failure: LocalizedError {
        case runnerMissing, timeLimit, response, script(String)

        var errorDescription: String? {
            switch self {
            case .runnerMissing: return "Widget-Laufzeit fehlt in dieser Installation."
            case .timeLimit: return "Das Skript hat das Zeitlimit von drei Sekunden erreicht."
            case .response: return "Die Widget-Laufzeit hat kein gültiges Ergebnis geliefert."
            case .script(let message): return message
            }
        }
    }

    private static let worker = DispatchQueue(label: "com.simplex.recorder.widgets", qos: .utility)

    static func evaluate(_ definition: DeckScriptDefinition, metrics: Metrics) async throws -> Output {
        guard definition.valid else { throw Failure.script("Schreib ein JavaScript mit einem Rückgabewert.") }
        let data = try JSONEncoder().encode(Request(source: definition.source, mac: metrics))
        let runner = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/SimplexWidgetRunner")
        let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("SimplexWidgetRunner")
        let executable = [runner, sibling].compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0.path) }
        guard let executable else { throw Failure.runnerMissing }
        return try await withCheckedThrowingContinuation { continuation in
            worker.async {
                continuation.resume(with: Result { try run(executable, request: data) })
            }
        }
    }

    private static func run(_ executable: URL, request: Data) throws -> Output {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("input.json")
        try request.write(to: input)
        let file = try FileHandle(forReadingFrom: input)
        defer { try? file.close() }

        let process = Process()
        let result = Pipe()
        let finished = DispatchSemaphore(value: 0)
        process.executableURL = executable
        process.currentDirectoryURL = directory
        process.environment = [:]
        process.standardInput = file
        process.standardOutput = result
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        try? result.fileHandleForWriting.close()

        guard finished.wait(timeout: .now() + 3) == .success else {
            if process.isRunning { process.terminate() }
            throw Failure.timeLimit
        }
        let bytes = result.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0, bytes.count <= 8_192,
              let decoded = try? JSONDecoder().decode(Output.self, from: bytes) else { throw Failure.response }
        if let error = decoded.error { throw Failure.script(error) }
        return decoded
    }
}
