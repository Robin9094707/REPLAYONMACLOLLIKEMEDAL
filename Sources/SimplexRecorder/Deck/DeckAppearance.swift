import AppKit
import SwiftUI

extension DeckConfiguration {
    var palette: DeckPalette {
        let selected = theme ?? .studio
        return DeckPalette(theme: selected, overrides: themeOverrides?[selected.rawValue])
    }
}

struct DeckPalette {
    let theme: DeckTheme
    var overrides: DeckThemeOverrides? = nil

    var isLight: Bool { theme == .paper }
    var radius: CGFloat { CGFloat((overrides?.cornerRadius).flatMap { $0.isFinite ? min(max($0, 0), 24) : nil } ?? (theme == .blocks ? 4 : 15)) }
    var design: Font.Design { theme == .blocks ? .monospaced : .default }
    var showsLandscape: Bool { theme == .blocks && (overrides?.landscape ?? true) }

    var background: Color {
        if let rgb = overrides?.background.flatMap(DeckHexColor.packedRGB) { return Color(rgb: rgb) }
        switch theme {
        case .studio: return Color(rgb: 0x121821)
        case .graphite: return Color(rgb: 0x20201e)
        case .paper: return Color(rgb: 0xf3efe7)
        case .blocks: return Color(rgb: 0x19251e)
        }
    }

    var surface: Color {
        if let rgb = overrides?.surface.flatMap(DeckHexColor.packedRGB) { return Color(rgb: rgb) }
        switch theme {
        case .studio: return Color(rgb: 0x222b38)
        case .graphite: return Color(rgb: 0x302f2c)
        case .paper: return Color(rgb: 0xfffdf7)
        case .blocks: return Color(rgb: 0x384439)
        }
    }

    var ink: Color {
        if let rgb = overrides?.ink.flatMap(DeckHexColor.packedRGB) { return Color(rgb: rgb) }
        switch theme {
        case .studio: return Color(rgb: 0xf3f5f9)
        case .graphite: return Color(rgb: 0xeeeae1)
        case .paper: return Color(rgb: 0x252820)
        case .blocks: return Color(rgb: 0xf6edda)
        }
    }

    var accent: Color {
        if let rgb = overrides?.accent.flatMap(DeckHexColor.packedRGB) { return Color(rgb: rgb) }
        switch theme {
        case .studio: return Color(rgb: 0x8eb8e8)
        case .graphite: return Color(rgb: 0xe1ad73)
        case .paper: return Color(rgb: 0x315e63)
        case .blocks: return Color(rgb: 0xb3d484)
        }
    }

    var line: Color { ink.opacity(isLight ? 0.17 : 0.16) }

    var metricColors: (green: Color, yellow: Color, red: Color) {
        isLight ? (Color(rgb: 0x24623e), Color(rgb: 0x805907), Color(rgb: 0xa22a2a))
            : (Color(rgb: 0xa6db8a), Color(rgb: 0xf3cd68), Color(rgb: 0xff9388))
    }

    func tint(_ color: DeckColor) -> Color {
        let rgb: UInt32
        if isLight {
            switch color {
            case .blue: rgb = 0x2b6482
            case .purple: rgb = 0x674a88
            case .green: rgb = 0x435f36
            case .orange: rgb = 0x8e501e
            case .pink: rgb = 0x914965
            case .gray: rgb = 0x5b6258
            }
        } else {
            switch color {
            case .blue: rgb = 0x9bbce5
            case .purple: rgb = 0xc0a8e3
            case .green: rgb = 0xb1d796
            case .orange: rgb = 0xe6ad70
            case .pink: rgb = 0xe4a0b4
            case .gray: rgb = 0xc0c8cf
            }
        }
        return Color(rgb: rgb)
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255,
                  green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }

    var deckHex: String? {
        guard let color = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        return String(format: "#%02X%02X%02X", Int((color.redComponent * 255).rounded()),
                      Int((color.greenComponent * 255).rounded()), Int((color.blueComponent * 255).rounded()))
    }
}

struct DeckTileSurface: View {
    let palette: DeckPalette
    let tint: Color

    var body: some View {
        if palette.theme == .blocks {
            Canvas { context, size in
                let bounds = CGRect(origin: .zero, size: size)
                context.fill(Path(bounds), with: .color(palette.surface))
                let edge: CGFloat = 3
                context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: edge)), with: .color(tint.opacity(0.7)))
                context.fill(Path(CGRect(x: 0, y: edge, width: edge, height: max(0, size.height - edge))), with: .color(.white.opacity(0.13)))
                context.fill(Path(CGRect(x: size.width - edge, y: edge, width: edge, height: max(0, size.height - edge))), with: .color(.black.opacity(0.32)))
                context.fill(Path(CGRect(x: 0, y: size.height - edge, width: size.width, height: edge)), with: .color(.black.opacity(0.45)))
                let step = floor(size.width / 19)
                for index in 0..<3 {
                    let position = size.width - CGFloat(index * 2 + 2) * step
                    let y = size.height - CGFloat((index % 2) + 2) * 6
                    context.fill(Path(CGRect(x: position, y: y, width: 5, height: 5)), with: .color(tint.opacity(0.19)))
                }
            }
        } else {
            palette.surface
        }
    }
}

struct DeckBackdrop: View {
    let palette: DeckPalette
    var animated = false
    var video: DeckMediaFile?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            palette.background
            if palette.showsLandscape { BlockLandscape() }
            if !reduceMotion {
                if let video {
                    DeckVideoBackdrop(file: video).overlay(palette.background.opacity(0.40))
                } else if animated {
                    TimelineView(.animation(minimumInterval: 1.0 / 12)) { frame in
                        atmosphere(at: frame.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func atmosphere(at time: TimeInterval) -> some View {
        Canvas { context, size in
            if palette.showsLandscape {
                let sky = size.height * 0.51
                let unit = max(5, floor(size.width / 105))
                for index in 0..<4 {
                    let travel = size.width + 18 * unit
                    let x = floor(((time * (3 + Double(index)) + Double(index) * 249)
                        .truncatingRemainder(dividingBy: travel)) / unit) * unit - 12 * unit
                    let y = sky * (0.24 + Double(index) * 0.18)
                    var cloud = Path()
                    cloud.addRect(CGRect(x: x, y: y, width: 12 * unit, height: 2 * unit))
                    cloud.addRect(CGRect(x: x + 2 * unit, y: y - unit, width: 6 * unit, height: unit))
                    context.fill(cloud, with: .color(palette.ink.opacity(0.10)))
                }
            } else {
                let x = size.width * (0.5 + 0.35 * sin(time / 9))
                let y = size.height * (0.4 + 0.2 * cos(time / 13))
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(
                    Gradient(colors: [palette.accent.opacity(0.16), .clear]),
                    center: CGPoint(x: x, y: y), startRadius: 0, endRadius: max(size.width, size.height) * 0.62
                ))
            }
        }
    }
}

private struct BlockLandscape: View {
    private let far = [6, 6, 9, 9, 7, 7, 10, 10, 12, 12, 10, 8, 8, 5, 5, 7, 7, 9, 8, 6, 6, 8, 7, 5]
    private let near = [2, 3, 3, 5, 5, 4, 3, 3, 2, 4, 4, 4, 5, 6, 6, 5, 3, 3, 3, 4, 5, 5, 3, 2]

    var body: some View {
        Canvas { context, size in
            let side = size.width / CGFloat(far.count)
            let step = max(3, min(15, size.height / 21))
            for (heights, color) in [(far, Color(rgb: 0x2f4733)), (near, Color(rgb: 0x25382b))] {
                var path = Path()
                for (index, level) in heights.enumerated() {
                    let height = CGFloat(level) * step
                    path.addRect(CGRect(x: CGFloat(index) * side, y: size.height - height,
                                        width: side + 0.5, height: height))
                }
                context.fill(path, with: .color(color.opacity(0.82)))
            }
            let moon = CGRect(x: size.width * 0.80, y: size.height * 0.18,
                              width: step * 2, height: step * 2)
            context.fill(Path(moon), with: .color(Color(rgb: 0xc2b78a).opacity(0.35)))
        }
        .accessibilityHidden(true)
    }
}

struct DeckThemePicker: View {
    @Binding var selection: DeckTheme
    var overrides: [String: DeckThemeOverrides]? = nil

    var body: some View {
        HStack(spacing: 8) {
            ForEach(DeckTheme.allCases) { theme in
                let palette = DeckPalette(theme: theme, overrides: overrides?[theme.rawValue])
                Button { selection = theme } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        DeckBackdrop(palette: palette)
                            .overlay {
                                HStack(spacing: 4) {
                                    sample(palette, accent: palette.accent)
                                    sample(palette, accent: palette.ink.opacity(0.65))
                                }
                                .padding(9)
                            }
                            .frame(height: 47)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        Text(theme.title).font(.caption.weight(selection == theme ? .semibold : .regular))
                            .lineLimit(1)
                    }
                    .padding(5)
                    .background(selection == theme ? Color.accentColor.opacity(0.13) : .clear,
                                in: RoundedRectangle(cornerRadius: 8))
                    .overlay {
                        if selection == theme {
                            RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.7))
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == theme ? [.isSelected] : [])
            }
        }
    }

    private func sample(_ palette: DeckPalette, accent: Color) -> some View {
        DeckTileSurface(palette: palette, tint: accent)
            .clipShape(RoundedRectangle(cornerRadius: min(4, palette.radius)))
            .overlay(alignment: .topLeading) {
                Rectangle().fill(accent).frame(width: 6, height: 6).padding(4)
            }
            .overlay {
                RoundedRectangle(cornerRadius: palette.theme == .blocks ? 2 : 4).strokeBorder(palette.line)
            }
    }
}

struct DeckArtworkView: View {
    let artwork: DeckArtwork
    var draft: Data?
    var fill = false
    var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var payload: Payload?

    private struct Request: Equatable, Sendable {
        let id: UUID
        let pixels: Int
        let animated: Bool
    }

    private struct Payload {
        let request: Request
        var still: CGImage?
        var gif: Data?
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let aspect = max(0.01, min(CGFloat(artwork.aspect), 100))
            let height = fill ? max(size.height, size.width / aspect) : min(size.height, size.width / aspect)
            let animated = artwork.format == .gif && animate && !reduceMotion
            let edgeInPixels = Double(max(height, height * aspect) * displayScale)
            let request = Request(id: artwork.id, pixels: animated ? 0 : DeckArtworkStore.previewSize(edgeInPixels),
                                  animated: animated)
            artworkImage(request)
                .frame(width: height * aspect, height: height)
                .position(x: size.width / 2, y: size.height / 2)
                .task(id: request) { await load(request) }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func artworkImage(_ request: Request) -> some View {
        if let payload, payload.request.id == request.id, payload.request.animated == request.animated {
            if let gif = payload.gif {
                DeckNativeImage(id: artwork.id, data: gif)
            } else if let still = payload.still {
                Image(decorative: still, scale: 1).resizable()
            } else {
                Image(systemName: "photo")
            }
        } else {
            Color.clear
        }
    }

    @MainActor
    private func load(_ request: Request) async {
        let art = artwork
        let draft = self.draft
        let image = await Task.detached(priority: .utility) {
            if request.animated {
                return Payload(request: request, gif: draft ?? DeckArtworkStore.data(for: art))
            }
            return Payload(request: request, still: DeckArtworkStore.still(for: art, draft: draft, pixels: request.pixels))
        }.value
        guard !Task.isCancelled else { return }
        payload = image
    }
}

private struct DeckNativeImage: NSViewRepresentable {
    let id: UUID
    let data: Data

    final class Coordinator {
        var loaded: UUID?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        guard context.coordinator.loaded != id else { return }
        context.coordinator.loaded = id
        view.image = NSImage(data: data)
        view.animates = true
    }

    static func dismantleNSView(_ view: NSImageView, coordinator: Coordinator) {
        view.animates = false
        view.image = nil
    }
}

struct DeckTileMark: View {
    let button: DeckButton
    let tint: Color
    let edge: CGFloat
    var draft: Data?
    var animate = true

    var body: some View {
        Group {
            switch button.mark ?? .symbol {
            case .symbol:
                Image(systemName: button.symbol)
                    .font(.system(size: edge * 0.48, weight: .semibold))
                    .foregroundStyle(tint)
            case .image:
                if let artwork = button.artwork {
                    DeckArtworkView(artwork: artwork, draft: draft, animate: animate)
                        .padding(2)
                } else {
                    Image(systemName: "photo").foregroundStyle(tint)
                }
            case .placeholder:
                Text(placeholder)
                    .font(.system(size: edge * 0.37, weight: .bold, design: .monospaced))
                    .lineLimit(1).minimumScaleFactor(0.5).foregroundStyle(tint)
            case .none:
                EmptyView()
            }
        }
        .frame(width: edge, height: edge)
        .background(tint.opacity((button.mark ?? .symbol) == .image ? 0.06 : 0.12),
                    in: RoundedRectangle(cornerRadius: 8))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityHidden(true)
    }

    private var placeholder: String {
        let custom = button.placeholder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !custom.isEmpty { return String(custom.prefix(6)) }
        let initials = button.title.split(separator: " ").prefix(3).compactMap(\.first)
        return initials.isEmpty ? "·" : String(initials).uppercased()
    }
}
