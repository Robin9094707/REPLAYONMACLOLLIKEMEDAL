import AppKit
import SwiftUI

struct DeckGridInput: NSViewRepresentable {
    let geometry: DeckGridGeometry
    let selected: DeckGridGeometry.Tile?
    let accent: NSColor
    let radius: CGFloat
    let edit: (UUID) -> Void
    let select: (UUID?) -> Void
    let place: (UUID, DeckPosition) -> Void

    func makeNSView(context: Context) -> DeckGridInputView { DeckGridInputView(frame: .zero) }

    func updateNSView(_ view: DeckGridInputView, context: Context) {
        view.configure(geometry: geometry, selected: selected, accent: accent, radius: radius)
        view.edit = edit
        view.select = select
        view.place = place
    }
}

/// The native input surface owns the pointer until mouse-up. The two outlines are
/// AppKit subviews, so tracking does not update the SwiftUI tiles or write settings.
final class DeckGridInputView: NSView {
    private struct Press {
        let tile: DeckGridGeometry.Tile
        let origin: CGPoint
        let grabbedColumn: Int
        let onHandle: Bool
        var moved = false
    }

    var edit: ((UUID) -> Void)?
    var select: ((UUID?) -> Void)?
    var place: ((UUID, DeckPosition) -> Void)?

    private var geometry: DeckGridGeometry?
    private var selected: DeckGridGeometry.Tile?
    private var press: Press?
    private let ghost = NSView()
    private let target = NSView()

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(false)
        for outline in [target, ghost] {
            outline.wantsLayer = true
            outline.isHidden = true
            addSubview(outline)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    func configure(geometry: DeckGridGeometry, selected: DeckGridGeometry.Tile?, accent: NSColor, radius: CGFloat) {
        if (self.geometry != geometry || self.selected != selected) && press != nil { clearPress() }
        self.geometry = geometry
        self.selected = selected
        target.layer?.backgroundColor = accent.withAlphaComponent(0.24).cgColor
        target.layer?.borderColor = accent.cgColor
        target.layer?.borderWidth = 2
        target.layer?.cornerRadius = radius
        ghost.layer?.backgroundColor = accent.withAlphaComponent(0.32).cgColor
        ghost.layer?.borderColor = accent.withAlphaComponent(0.82).cgColor
        ghost.layer?.borderWidth = 1
        ghost.layer?.cornerRadius = radius
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let event = NSApp?.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true { return nil }
        let local = convert(point, from: superview)
        guard bounds.contains(local), selected != nil || geometry?.tile(at: local) != nil else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        clearPress()
        guard let geometry else { return }
        let point = convert(event.locationInWindow, from: nil)
        window?.makeFirstResponder(self)
        if let selected {
            if let destination = geometry.destination(at: point, for: selected, grabbedColumn: 0) {
                select?(nil)
                if destination != selected.position { place?(selected.id, destination) }
            }
            return
        }
        guard let tile = geometry.tile(at: point) else { return }
        let column = min(tile.span - 1, max(0, Int((point.x - tile.frame.minX) / geometry.stride)))
        let onHandle = point.x >= tile.frame.maxX - 48 && point.y <= tile.frame.minY + 44
        press = Press(tile: tile, origin: point, grabbedColumn: column, onHandle: onHandle)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var press, let geometry else { return }
        var point = convert(event.locationInWindow, from: nil)
        let dx = point.x - press.origin.x
        let dy = point.y - press.origin.y
        if !press.moved {
            guard dx * dx + dy * dy >= 16 else { return }
            press.moved = true
            self.press = press
        }
        if !visibleRect.contains(point), autoscroll(with: event) {
            point = convert(event.locationInWindow, from: nil)
        }
        ghost.frame = press.tile.frame.offsetBy(dx: point.x - press.origin.x, dy: point.y - press.origin.y)
        ghost.isHidden = false
        if let destination = geometry.destination(at: point, for: press.tile, grabbedColumn: press.grabbedColumn) {
            let frame = geometry.targetFrame(for: destination, tile: press.tile)
            if target.frame != frame { target.frame = frame }
            target.isHidden = false
        } else {
            target.isHidden = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let press, let geometry else { return }
        let point = convert(event.locationInWindow, from: nil)
        clearPress()
        guard visibleRect.contains(point) else { return }
        if press.moved {
            if let destination = geometry.destination(at: point, for: press.tile, grabbedColumn: press.grabbedColumn),
               destination != press.tile.position {
                place?(press.tile.id, destination)
            }
        } else if geometry.tile(at: point)?.id == press.tile.id {
            if press.onHandle { select?(press.tile.id) } else { edit?(press.tile.id) }
        }
    }

    override func cancelOperation(_ sender: Any?) {
        clearPress()
        select?(nil)
    }

    private func clearPress() {
        press = nil
        ghost.isHidden = true
        target.isHidden = true
    }
}
