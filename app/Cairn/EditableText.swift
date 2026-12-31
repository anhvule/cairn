import SwiftUI

/// A text field that saves when the person leaves it, and only if they changed it,
/// so a value that is merely on screen is never marked as theirs.
struct EditableText: View {
    /// What the field is, for VoiceOver; the prompt only says that it is empty.
    let label: String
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
            .accessibilityLabel(label)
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
