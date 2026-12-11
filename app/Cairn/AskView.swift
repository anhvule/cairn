import CairnCore
import SwiftUI

/// Ask a question about your notes and read the answer as it arrives.
struct AskView: View {
    let engine: CairnEngine

    @State private var question = ""
    @State private var answer: Answer?
    @State private var failure: String?
    /// The question being answered. Kept here, not in `.task`, so opening a
    /// note mid-answer neither stops it nor asks again on the way back.
    @State private var asking: Task<Void, Never>?
    /// False once this screen has been closed, but not while a note is on top of it.
    @Environment(\.isPresented) private var isPresented

    private var canAsk: Bool {
        asking == nil && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        List {
            if let notice = engine.availability.notice {
                Section {
                    AvailabilityNoticeView(notice: notice)
                }
            }
            Section {
                TextField("What did I note this week?", text: $question, axis: .vertical)
                    .submitLabel(.send)
                    .onChange(of: question) {
                        // A field that grows with its text gets a newline, not a submit.
                        if question.contains("\n") {
                            question = question.replacing("\n", with: " ")
                            ask()
                        }
                    }
                    .accessibilityIdentifier("ask-field")
                Button(action: ask) {
                    if asking != nil {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Answering…")
                        }
                    } else {
                        Text("Ask")
                    }
                }
                .disabled(!canAsk || engine.availability != .available)
                .accessibilityIdentifier("ask-button")
            }
            if let failure {
                Section {
                    Text(failure)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("ask-error")
                }
            }
            if let answer {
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
            failure = nil
        }
        .onDisappear {
            if !isPresented {
                asking?.cancel()
            }
        }
    }

    private func ask() {
        guard canAsk, engine.availability == .available else { return }
        answer = nil
        failure = nil
        let asked = question
        asking = Task {
            defer { asking = nil }
            do {
                for try await soFar in engine.ask(asked) {
                    answer = soFar
                }
            } catch {
                answer = nil
                failure = ((error as? SummaryError) ?? .failed).askMessage
            }
        }
    }
}
