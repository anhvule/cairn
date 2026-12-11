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
                        .accessibilityIdentifier("answer-text")
                }
                if !answer.notes.isEmpty {
                    Section {
                        ForEach(answer.notes) { note in
                            NavigationLink(value: engine.notes.first { $0.id == note.id } ?? note) {
                                Text(engine.notes.first { $0.id == note.id }?.name ?? note.name)
                            }
                            .accessibilityIdentifier("answer-note")
                        }
                    } header: {
                        Text("Notes Cairn read for this answer")
                    } footer: {
                        if answer.omittedCount > 0 {
                            Text("^[\(answer.omittedCount) more matching note](inflect: true) didn't fit.")
                        }
                    }
                }
            }
        }
        .navigationTitle("Ask")
        .navigationBarTitleDisplayMode(.inline)
        // A change in availability makes an earlier failure out of date.
        .onChange(of: engine.availability) {
            session.failure = nil
        }
    }

    private func ask() {
        session.ask(engine)
    }
}
