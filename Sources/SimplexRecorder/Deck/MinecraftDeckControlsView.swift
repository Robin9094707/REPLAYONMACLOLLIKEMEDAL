import AppKit
import Carbon.HIToolbox
import SwiftUI

struct MinecraftDeckControlFields: View {
    @Binding var controls: MinecraftDeckControls

    var body: some View {
        MinecraftKeyPicker(title: "Chat öffnen", key: $controls.chatKey)
        MinecraftKeyPicker(title: "Befehl senden", key: $controls.submitKey)
        duration("Nach Öffnen des Chats warten", value: $controls.chatDelay, choices: MinecraftDeckControls.chatDelays)
        duration("Pause zwischen Befehlen", value: $controls.interval, choices: MinecraftDeckControls.intervals)
    }

    private func duration(_ title: String, value: Binding<Double>, choices: [Double]) -> some View {
        let selected = value.wrappedValue
        let options = choices.contains(selected) || !selected.isFinite ? choices : (choices + [selected]).sorted()
        return Picker(title, selection: value) {
            ForEach(options, id: \.self) { option in
                Text("\(option, format: .number.precision(.fractionLength(0...2))) s").tag(option)
            }
        }
    }
}

private struct MinecraftKeyPicker: View {
    let title: String
    @Binding var key: MinecraftDeckKey
    @State private var recording = false

    var body: some View {
        LabeledContent(title) {
            Menu {
                Button("Taste aufnehmen …", systemImage: "keyboard") { recording = true }
                Divider()
                ForEach(["e", "t", "return", "enter", "tab", "slash"], id: \.self) { name in
                    option(name)
                }
                Menu("Buchstaben und Zahlen") {
                    ForEach(Array(MinecraftDeckKey.namedKeys.prefix(36)), id: \.self) { name in option(name) }
                }
                Menu("Weitere Tasten") {
                    ForEach(Array(MinecraftDeckKey.namedKeys.dropFirst(36)), id: \.self) { name in option(name) }
                }
            } label: {
                Text(key.title).lineLimit(1)
            }
            .accessibilityLabel(title)
            .accessibilityValue(key.title)
            .popover(isPresented: $recording, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Taste drücken").font(.headline)
                    Text("Drück die gewünschte Taste auf deiner Tastatur. Escape bricht ab.")
                        .foregroundStyle(.secondary)
                    Button("Abbrechen", role: .cancel) { recording = false }
                }
                .padding(16)
                .frame(width: 280, alignment: .leading)
                .background {
                    MinecraftKeyCapture { recorded in
                        if let recorded { key = recorded }
                        recording = false
                    }
                    .accessibilityHidden(true)
                }
            }
        }
    }

    private func option(_ name: String) -> some View {
        let candidate = MinecraftDeckKey(name: name)
        return Button(candidate.title) { key = candidate }
    }
}

private struct MinecraftKeyCapture: NSViewRepresentable {
    let finish: (MinecraftDeckKey?) -> Void

    func makeNSView(context: Context) -> CaptureView { CaptureView(frame: .zero) }
    func updateNSView(_ view: CaptureView, context: Context) { view.finish = finish }

    final class CaptureView: NSView {
        var finish: ((MinecraftDeckKey?) -> Void)?
        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            Task { @MainActor [weak self] in
                guard let self else { return }
                window?.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            guard !event.isARepeat else { return }
            if event.keyCode == UInt16(kVK_Escape) {
                finish?(nil)
                return
            }
            let named = InputInjector.keyCodes.first { $0.value == Int(event.keyCode) }?.key
            let display = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines)
            let printable = display.flatMap { value in
                value.count == 1 && value.unicodeScalars.allSatisfy {
                    !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .privateUse
                } ? value : nil
            }
            let label = printable ?? named ?? "Taste \(event.keyCode)"
            let key = MinecraftDeckKey(name: label, code: event.keyCode)
            if key.valid { finish?(key) }
        }

        override func cancelOperation(_ sender: Any?) { finish?(nil) }
    }
}
