import AppKit
import SwiftUI

struct ClipboardHistoryView: View {
    @ObservedObject private var history = ClipboardHistory.shared
    @ObservedObject private var suite = SuiteSettings.shared
    @State private var search = ""
    @State private var clear = false
    @State private var message = ""
    let paste: (ClipboardHistory.Entry) -> Bool

    private var filtered: [ClipboardHistory.Entry] {
        history.entries.filter {
            search.isEmpty || ($0.text ?? "Bild").localizedStandardContains(search)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Zwischenablage").font(.title2.bold())
                    Text("\(history.entries.count) Einträge · \(history.storedBytes.formattedBytes)")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Verlauf löschen", systemImage: "trash", role: .destructive) { clear = true }
                    .disabled(history.entries.isEmpty)
            }
            .padding(16)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Kopierte Inhalte durchsuchen", text: $search)
                    .textFieldStyle(.plain)
            }
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            if filtered.isEmpty {
                ContentUnavailableView(search.isEmpty ? "Verlauf ist leer" : "Keine Treffer",
                                       systemImage: "clipboard",
                                       description: Text(suite.clipboardHistory
                                        ? "Kopierte Texte und Bilder bis 10 MB erscheinen hier."
                                        : "Aktiviere den Verlauf in Einstellungen → System."))
                    .frame(maxHeight: .infinity)
            } else {
                List(filtered) { entry in
                    HStack(spacing: 12) {
                        Group {
                            if let preview = entry.preview {
                                Image(nsImage: preview).resizable().scaledToFit()
                            } else {
                                Image(systemName: entry.text == nil ? "photo" : "text.alignleft")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 48, height: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.text.map { String($0.prefix(240)) } ?? "Bild")
                                .lineLimit(2)
                            Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(Int64(entry.data.count).formattedBytes)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Kopieren", systemImage: "doc.on.doc") {
                            message = history.copy(entry) ? "Kopiert" : "Kopieren fehlgeschlagen"
                        }
                        Button("Einfügen", systemImage: "arrow.turn.down.left") {
                            if !paste(entry) { message = "Zum Einfügen zuerst eine Ziel-App öffnen und Bedienungshilfen erlauben." }
                        }
                        Button("Eintrag löschen", systemImage: "trash", role: .destructive) { history.remove(entry) }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .padding(.vertical, 3)
                }
            }
            if let status = history.error ?? (message.isEmpty ? nil : message) {
                Text(status).font(.caption).foregroundStyle(.secondary).padding(8)
            }
        }
        .onAppear { history.update() }
        .confirmationDialog("Gesamten Verlauf löschen?", isPresented: $clear) {
            Button("Gesamten Verlauf löschen", role: .destructive) { history.clear(); message = "" }
        } message: {
            Text("Die gespeicherten Einträge werden von diesem Mac entfernt.")
        }
    }
}
