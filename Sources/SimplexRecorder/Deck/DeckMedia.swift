import AppKit
import AVFoundation
import SwiftUI

enum DeckMediaStore {
    enum Kind: String {
        case sound, video
        var fileExtension: String { self == .video ? "mp4" : "audio" }
    }

    private static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SimplexSuite/Deck Media", isDirectory: true)
    }

    static func url(for file: DeckMediaFile, kind: Kind) -> URL {
        folder.appendingPathComponent("\(kind.rawValue)-\(file.id.uuidString).\(kind.fileExtension)")
    }

    static func remove(_ file: DeckMediaFile?, kind: Kind) {
        guard let file else { return }
        try? FileManager.default.removeItem(at: url(for: file, kind: kind))
    }

    static func installSound(_ source: URL) throws -> DeckMediaFile {
        try validate(source, maxBytes: 12 * 1024 * 1024)
        let data = try Data(contentsOf: source)
        guard let player = try? AVAudioPlayer(data: data), player.duration.isFinite,
              (0.01...12).contains(player.duration) else {
            throw ImportError(message: "Wähle einen Ton von höchstens 12 Sekunden, etwa MP3, M4A oder WAV.")
        }
        let file = makeFile(source)
        try data.write(to: url(for: file, kind: .sound), options: .atomic)
        return file
    }

    static func installVideo(_ source: URL) async throws -> DeckMediaFile {
        try validate(source, maxBytes: 700 * 1024 * 1024)
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration)
        guard duration.seconds.isFinite, (0.2...120).contains(duration.seconds),
              let sourceTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw ImportError(message: "Wähle ein lesbares Video mit einer Länge zwischen 0,2 und 120 Sekunden.")
        }

        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ImportError(message: "Videospur konnte nicht erstellt werden.")
        }
        let range = try await sourceTrack.load(.timeRange)
        try track.insertTimeRange(range, of: sourceTrack, at: .zero)
        let sourceSize = try await sourceTrack.load(.naturalSize)
        let orientation = try await sourceTrack.load(.preferredTransform)
        let bounds = CGRect(origin: .zero, size: sourceSize).applying(orientation).standardized
        guard bounds.width > 0, bounds.height > 0, bounds.width.isFinite, bounds.height.isFinite else {
            throw ImportError(message: "Ungültige Bildgröße im Video.")
        }
        let scale = min(1, 1280 / bounds.width, 720 / bounds.height)
        let renderSize = CGSize(width: max(2, floor(bounds.width * scale / 2) * 2),
                                height: max(2, floor(bounds.height * scale / 2) * 2))
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        let transform = orientation.concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        layer.setTransform(transform, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: range.duration)
        instruction.layerInstructions = [layer]
        let video = AVMutableVideoComposition()
        video.renderSize = renderSize
        video.frameDuration = CMTime(value: 1, timescale: 24)
        video.instructions = [instruction]
        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1280x720) else {
            throw ImportError(message: "Dieses Videoformat konnte nicht umgewandelt werden.")
        }
        let file = makeFile(source)
        export.outputURL = url(for: file, kind: .video)
        export.outputFileType = .mp4
        export.videoComposition = video
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                export.exportAsynchronously { continuation.resume() }
            }
        } onCancel: {
            export.cancelExport()
        }
        guard export.status == .completed, !Task.isCancelled else {
            remove(file, kind: .video)
            throw export.error ?? ImportError(message: "Das Hintergrundvideo konnte nicht importiert werden.")
        }
        return file
    }

    private static func validate(_ source: URL, maxBytes: Int) throws {
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, (1...maxBytes).contains(size) else {
            throw ImportError(message: "Die Datei ist leer, zu groß oder kein reguläres Medium.")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private static func makeFile(_ source: URL) -> DeckMediaFile {
        DeckMediaFile(id: UUID(), name: source.lastPathComponent)
    }

    private struct ImportError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}

@MainActor
final class DeckSoundPlayer {
    static let shared = DeckSoundPlayer()
    private var player: AVAudioPlayer?

    func play(_ file: DeckMediaFile?) {
        guard let file, let data = try? Data(contentsOf: DeckMediaStore.url(for: file, kind: .sound)),
              let next = try? AVAudioPlayer(data: data) else { return }
        player?.stop()
        next.volume = 0.65
        player = next
        next.play()
    }
}

struct DeckVideoBackdrop: NSViewRepresentable {
    let file: DeckMediaFile

    func makeNSView(context: Context) -> PlayerView { PlayerView(frame: .zero) }

    func updateNSView(_ view: PlayerView, context: Context) {
        view.configure(DeckMediaStore.url(for: file, kind: .video))
    }

    static func dismantleNSView(_ view: PlayerView, coordinator: ()) { view.stop() }

    final class PlayerView: NSView {
        private let videoLayer = AVPlayerLayer()
        private var player: AVQueuePlayer?
        private var looper: AVPlayerLooper?
        private var source: URL?

        func configure(_ url: URL) {
            guard source != url else { return }
            stop()
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            source = url
            wantsLayer = true
            layer = videoLayer
            videoLayer.videoGravity = .resizeAspectFill
            let queue = AVQueuePlayer()
            queue.isMuted = true
            player = queue
            videoLayer.player = queue
            looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
            updatePlayback()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(occlusionChanged(_:)),
                                                       name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            updatePlayback()
        }

        @objc private func occlusionChanged(_ notification: Notification) { updatePlayback() }

        private func updatePlayback() {
            if window?.occlusionState.contains(.visible) == true { player?.play() }
            else { player?.pause() }
        }

        func stop() {
            player?.pause()
            looper?.disableLooping()
            looper = nil
            videoLayer.player = nil
            player = nil
            source = nil
        }
    }
}
