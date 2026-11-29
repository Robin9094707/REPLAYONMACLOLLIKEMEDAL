import AppKit
import SwiftUI

struct DeckPalette {
    let theme: DeckTheme

    var isLight: Bool { theme == .paper }
    var radius: CGFloat { theme == .blocks ? 6 : 15 }
    var design: Font.Design { theme == .blocks ? .monospaced : .default }

    var background: Color {
        switch theme {
        case .studio: return Color(rgb: 0x121821)
        case .graphite: return Color(rgb: 0x20201e)
        case .paper: return Color(rgb: 0xf3efe7)
        case .blocks: return Color(rgb: 0x18271f)
        }
    }

    var surface: Color {
        switch theme {
        case .studio: return Color(rgb: 0x222b38)
        case .graphite: return Color(rgb: 0x302f2c)
        case .paper: return Color(rgb: 0xfffdf7)
        case .blocks: return Color(rgb: 0x37443a)
        }
    }

    var ink: Color {
        switch theme {
        case .studio: return Color(rgb: 0xf3f5f9)
        case .graphite: return Color(rgb: 0xeeeae1)
        case .paper: return Color(rgb: 0x252820)
        case .blocks: return Color(rgb: 0xf6edda)
        }
    }

    var accent: Color {
        switch theme {
        case .studio: return Color(rgb: 0x8eb8e8)
        case .graphite: return Color(rgb: 0xe1ad73)
        case .paper: return Color(rgb: 0x315e63)
        case .blocks: return Color(rgb: 0xb3d484)
        }
    }

    var line: Color { ink.opacity(isLight ? 0.17 : 0.16) }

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

struct DeckBackdrop: View {
    let palette: DeckPalette

    var body: some View {
        ZStack(alignment: .bottom) {
            palette.background
            if palette.theme == .blocks {
                BlockLandscape()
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
                context.fill(path, with: .color(color))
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

    var body: some View {
        HStack(spacing: 8) {
            ForEach(DeckTheme.allCases) { theme in
                let palette = DeckPalette(theme: theme)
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
        RoundedRectangle(cornerRadius: palette.theme == .blocks ? 2 : 4)
            .fill(palette.surface)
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

    var body: some View {
        if let data = draft ?? DeckArtworkStore.data(for: artwork) {
            if fill {
                GeometryReader { geometry in
                    let aspect = max(0.01, min(artwork.aspect, 100))
                    let height = max(geometry.size.height, geometry.size.width / aspect)
                    native(data).frame(width: height * aspect, height: height)
                        .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
                }
                .clipped()
            } else {
                native(data)
            }
        } else {
            Image(systemName: "photo").accessibilityHidden(true)
        }
    }

    private func native(_ data: Data) -> some View {
        DeckNativeImage(id: artwork.id, data: data, animate: animate && !reduceMotion)
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct DeckNativeImage: NSViewRepresentable {
    let id: UUID
    let data: Data
    let animate: Bool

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
        if view.animates != animate { view.animates = animate }
        guard context.coordinator.loaded != id else { return }
        context.coordinator.loaded = id
        view.image = NSImage(data: data)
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
