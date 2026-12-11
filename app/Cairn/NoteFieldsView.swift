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
        Section("Title") {
            EditableText(prompt: "No title", value: note.title ?? "", identifier: "title-field") { title in
                save { try engine.setTitle(title, of: note.id) }
            }
        }
        Section("Summary") {
            EditableText(prompt: "No summary", value: note.summary ?? "", identifier: "summary-field") { summary in
                save { try engine.setSummary(summary, of: note.id) }
            }
        }
        Section("Tags") {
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
            EnrichmentStatusView(status: note.enrichment)
            if note.enrichment != .pending, engine.availability == .available {
                Button("Enrich again") {
                    save { try engine.retryEnrichment(of: note.id) }
                }
                .accessibilityIdentifier("enrich-button")
            }
            if let saveError {
                Text(saveError)
                    .font(.footnote)
                    .foregroundStyle(.red)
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

/// A text field that saves when the person leaves it, and only if they changed it,
/// so a value that is merely on screen is never marked as theirs.
private struct EditableText: View {
    let prompt: String
    let value: String
    let identifier: String
    let save: (String) -> Void

    @State private var draft = ""
    /// What `draft` started from.
    @State private var base = ""
    @FocusState private var isFocused: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TextField(prompt, text: $draft, axis: .vertical)
            .focused($isFocused)
            .accessibilityIdentifier(identifier)
            .toolbar {
                if isFocused {
                    ToolbarItem(placement: .keyboard) {
                        Button("Done") { isFocused = false }
                    }
                }
            }
            .onAppear {
                draft = value
                base = value
            }
            .onChange(of: value) {
                // Don't pull the text from under someone who has started typing.
                if !isFocused, draft == base {
                    draft = value
                    base = value
                }
            }
            .onChange(of: isFocused) {
                if !isFocused { commit() }
            }
            // Text the keyboard was still composing arrives after focus has left.
            .onChange(of: draft) {
                if !isFocused { commit() }
            }
            .onDisappear(perform: commit)
            // Leaving the app doesn't move focus, and the app may not come back.
            .onChange(of: scenePhase) {
                if scenePhase != .active { commit() }
            }
    }

    private func commit() {
        if draft != base {
            base = draft
            save(draft)
        } else if draft != value {
            draft = value
            base = value
        }
    }
}
