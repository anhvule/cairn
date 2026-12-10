import CairnCore
import SwiftUI

struct NoteListView: View {
    let engine: CairnEngine

    @Environment(\.scenePhase) private var scenePhase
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
                if let notice = engine.availability.notice {
                    Section {
                        AvailabilityNoticeView(notice: notice)
                    }
                }
                Section {
                    ForEach(engine.notes) { note in
                        NavigationLink(value: note) {
                            NoteRow(note: note)
                        }
                    }
                }
            }
            .accessibilityIdentifier("note-list")
            .navigationTitle("Cairn")
            .navigationDestination(for: Note.self) { note in
                NoteDetailView(engine: engine, note: note)
            }
        }
        // On the stack, so it keeps running while a note is open.
        .task { await engine.monitorAvailability() }
        .onChange(of: scenePhase) {
            // Coming back from Settings shouldn't wait for the next poll.
            if scenePhase == .active {
                engine.refreshAvailability()
            }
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
