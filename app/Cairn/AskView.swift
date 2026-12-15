import CairnCore
import SwiftUI

/// Ask a question about your notes and read the answer as it arrives.
struct AskView: View {
    let engine: CairnEngine

    @Bindable var session: AskSession

    var body: some View {
        List {
            if let notice = engine.availability.notice {
                Section {
                    AvailabilityNoticeView(notice: notice)
                }
            }
            Section {
                TextField("What did I note this week?", text: $session.question, axis: .vertical)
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
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("ask-error")
                }
            }
            if let answer = session.answer {
                Section("Answer") {
                    Text(answer.text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            session.isAnswering ? "Answer is being generated." : answer.text)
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
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .accessibilityLabel("Cited note, \(note?.name ?? "Note")")
                            .accessibilityIdentifier("answer-citation")
                        }
                    } header: {
                        Text("Cited notes")
                    } footer: {
                        if answer.omittedCount > 0 {
                            Text("^[\(answer.omittedCount) more matching passage](inflect: true) didn't fit.")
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
        .onChange(of: session.isAnswering) { wasAnswering, isAnswering in
            guard wasAnswering, !isAnswering, let text = session.answer?.text, !text.isEmpty else { return }
            AccessibilityNotification.Announcement("Answer ready. \(text)").post()
        }
        // A change in availability makes an earlier failure out of date.
        .onChange(of: engine.availability) {
            session.failure = nil
        }
    }

    private func ask() {
        session.ask(engine)
    }
}
