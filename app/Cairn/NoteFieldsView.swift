import CairnCore
import SwiftUI

/// A note's title, summary and tags, all editable. What the person changes is
/// theirs from then on.
struct NoteFieldsView: View {
    let engine: CairnEngine
    let note: Note

    @State private var newTag = ""
    @State private var saveError: String?

    var body: some View {
        Section(readable: "Title") {
            EditableText(label: "Title", prompt: "No title", value: note.title ?? "", identifier: "title-field") { title in
                save { try engine.setTitle(title, of: note.id) }
            }
        }
        Section(readable: "Summary") {
            EditableText(label: "Summary", prompt: "No summary", value: note.summary ?? "", identifier: "summary-field") { summary in
                save { try engine.setSummary(summary, of: note.id) }
            }
        }
        Section(readable: "Tags") {
            ForEach(note.tags, id: \.self) { tag in
                Text(tag)
            }
            .onDelete { offsets in
                var tags = note.tags
                tags.remove(atOffsets: offsets)
                save { try engine.setTags(tags, of: note.id) }
            }
            TextField("Add a tag", text: $newTag)
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .onSubmit(addTag)
                .accessibilityIdentifier("tag-field")
        }
        Section {
            if !note.text.isEmpty {
                EnrichmentStatusView(status: note.enrichment)
            }
            if !note.text.isEmpty, note.enrichment != .pending, engine.availability == .available {
                Button("Enrich again") {
                    save { try engine.retryEnrichment(of: note.id) }
                }
                .accessibilityIdentifier("enrich-button")
            }
            if let saveError {
                Text(saveError)
                    .font(.footnote)
                    .foregroundStyle(Color.readableError)
            }
        }
    }

    private func addTag() {
        guard !newTag.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        save { try engine.setTags(note.tags + [newTag], of: note.id) }
        newTag = ""
    }

    private func save(_ change: () throws -> Void) {
        do {
            try change()
            saveError = nil
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
    }
}