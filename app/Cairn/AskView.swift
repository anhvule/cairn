import CairnCore
import SwiftUI

/// Ask a question about your notes and read the answer as it arrives.
struct AskView: View {
    let engine: CairnEngine

    @Bindable var session: AskSession

    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var isTyping: Bool

    /// A prompt stays on one line, so large text gets one that fits.
    private var prompt: String {
        textSize.isAccessibilitySize ? "Your question" : "What did I note this week?"
    }

    var body: some View {
        List {
            if let notice = engine.availability.notice {
                Section {
                    AvailabilityNoticeView(notice: notice)
                }
            }
            Section {
                TextField(prompt, text: $session.question, axis: .vertical)
                    .focused($isTyping)
                    .submitLabel(.send)
                    .onChange(of: session.question) {
                        // A field that grows with its text gets a newline, not a submit.
                        if session.question.contains("\n") {
                            session.question = session.question.replacing("\n", with: " ")
                            ask()
                        }
                    }
                    .accessibilityLabel("Question about your notes")
                    .accessibilityIdentifier("ask-field")
                Button(action: ask) {
                    if session.isAnswering {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Answering…")
                        }
                    } else {
                        Text("Ask")
                    }
                }
                .disabled(!session.canAsk || engine.availability != .available)
                .accessibilityLabel(session.isAnswering ? "Answering" : "Ask")
                .accessibilityIdentifier("ask-button")
            }
            if let failure = session.failure {
                Section {
                    Text(failure)
                        .foregroundStyle(Color.readableError)
                        .accessibilityIdentifier("ask-error")
                }
            }
            if let answer = session.answer {
                Section(readable: "Answer") {
                    Text(answer.text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            session.isAnswering ? "Answer is being generated." : answer.spokenText)
                        .accessibilityIdentifier("answer-text")
                }
                if !answer.citations.isEmpty {
                    Section {
                        ForEach(Array(answer.citations.enumerated()), id: \.offset) { _, citation in
                            let note = engine.notes.first { $0.id == citation.noteID }
                            NavigationLink(value: note ?? Note(
                                id: citation.noteID, text: citation.passage, createdAt: .distantPast)) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(note?.name ?? "Note")
                                        .font(.headline)
                                    Text(citation.passage)
                                        .font(.subheadline)
                                        .foregroundStyle(Color.readableSecondary)
                                        .lineLimit(2)
                                }
                            }
                            .accessibilityLabel("Cited note, \(note?.name ?? "Note")")
                            .accessibilityIdentifier("answer-citation")
                        }
                    } header: {
                        Text("Cited notes")
                            .foregroundStyle(Color.readableSecondary)
                    } footer: {
                        if answer.omittedCount > 0 {
                            Text("^[\(answer.omittedCount) more matching passage](inflect: true) didn't fit.")
                                .foregroundStyle(Color.readableSecondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Ask")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New conversation", systemImage: "arrow.counterclockwise") {
                    session.reset()
                }
                .accessibilityLabel("New conversation")
                .accessibilityIdentifier("ask-new-conversation")
            }
        }
        // A change in availability makes an earlier failure out of date.
        .onChange(of: engine.availability) {
            session.failure = nil
        }
    }

    private func ask() {
        // The keyboard would cover the answer, all of it in large text.
        isTyping = false
        session.ask(engine)
    }
}
