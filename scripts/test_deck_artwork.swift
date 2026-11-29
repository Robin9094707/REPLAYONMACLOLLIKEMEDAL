import Foundation
import ImageIO

@main
enum DeckArtworkSmokeTest {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAYAAAC09K7GAAAAFUlEQVR4nGNkCFD4z4AEmBjQAIYAAETtAXX+4/mlAAAAAElFTkSuQmCC")!
        let gif = Data(base64Encoded: "R0lGODlhBgAEAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACAAAACwAAAAABgAEAAAICwABCBxIsKDBgQEBACH5BAELAAEALAAAAAAGAAQAgQAA/wAAAAAAAAAAAAgLAAEIHEiwoMGBAQEAOw==")!
        let pngURL = folder.appendingPathComponent("test.png")
        let gifURL = folder.appendingPathComponent("test.gif")
        try png.write(to: pngURL)
        try gif.write(to: gifURL)
        let still = try DeckArtworkStore.prepare(pngURL)
        let animated = try DeckArtworkStore.prepare(gifURL)
        precondition(still.artwork.format == .png && still.artwork.aspect == 4.0 / 3.0)
        precondition(animated.artwork.format == .gif && animated.artwork.aspect == 1.5)
        precondition(animated.data == gif)
        let frames = CGImageSourceCreateWithData(animated.data as CFData, nil).map(CGImageSourceGetCount)
        precondition(frames == 2)
        let firstFrame = DeckArtworkStore.still(for: animated.artwork, draft: animated.data, pixels: 96)
        precondition(firstFrame?.width == 6 && firstFrame?.height == 4)
        precondition(DeckArtworkStore.previewSize(145) == 192)
        try Data([0, 1, 2]).write(to: pngURL)
        do {
            _ = try DeckArtworkStore.prepare(pngURL)
            preconditionFailure("Invalid artwork was accepted")
        } catch DeckArtworkStore.Failure.unsupported {}
        print("PNG and animated GIF import tests passed")
    }
}
