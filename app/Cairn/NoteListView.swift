import CairnCore
import SwiftUI

struct NoteListView: View {
    let engine: CairnEngine

    @State private var draft = ""
    @State private var captureError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("New note", text: $draft)
                        .submitLabel(.done)
                        .onSubmit(capture)
                        .accessibilityIdentifier("capture-field")
                    if let captureError {
                        Text(captureError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    ForEach(engine.notes) { note in
                        NoteRow(note: note)
                    }
                }
            }
            .accessibilityIdentifier("note-list")
            .navigationTitle("Cairn")
        }
    }

    private func capture() {
        do {
            try engine.capture(text: draft)
            draft = ""
            captureError = nil
        } catch CaptureError.emptyText {
            captureError = nil
        } catch {
            captureError = "Couldn't save this note: \(error.localizedDescription)"
        }
    }
}

private struct NoteRow: View {
    let note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.text)
            Text(note.createdAt, format: .dateTime.day().month().hour().minute())
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("note-row")
    }
}

#Preview {
    NoteListView(engine: try! CairnEngine(storage: .inMemory))
}
