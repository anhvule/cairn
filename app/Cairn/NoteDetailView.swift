import CairnCore
import SwiftUI

/// One note, with a summary on request.
struct NoteDetailView: View {
    let engine: CairnEngine
    let note: Note

    /// Counts requests; each new value starts a summary, and leaving cancels it.
    @State private var request = 0
    @State private var isSummarizing = false
    @State private var summary = ""
    @State private var failure: String?

    var body: some View {
        List {
            Section {
                Text(note.text)
                    .textSelection(.enabled)
            }
            Section("Summary") {
                if !summary.isEmpty {
                    Text(summary)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("summary-text")
                }
                if let notice = engine.availability.notice {
                    AvailabilityNoticeView(notice: notice)
                } else {
                    if let failure {
                        Text(failure)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("summary-error")
                    }
                    Button {
                        isSummarizing = true
                        request += 1
                    } label: {
                        if isSummarizing {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Summarizing…")
                            }
                        } else {
                            Text(summary.isEmpty ? "Summarize" : "Summarize again")
                        }
                    }
                    .disabled(isSummarizing)
                    .accessibilityIdentifier("summarize-button")
                }
            }
        }
        .navigationTitle("Note")
        .navigationBarTitleDisplayMode(.inline)
        // A change in availability makes an earlier failure out of date.
        .onChange(of: engine.availability) {
            failure = nil
        }
        .task(id: request) {
            guard request > 0 else { return }
            await summarize()
        }
    }

    private func summarize() async {
        summary = ""
        failure = nil
        defer { isSummarizing = false }
        do {
            for try await soFar in engine.summary(of: note) {
                summary = soFar
            }
        } catch {
            summary = ""
            failure = message(for: error as? SummaryError ?? .failed)
        }
    }

    private func message(for error: SummaryError) -> String {
        switch error {
        // Shown only while there is no availability notice: the model can fail
        // this way while the system still reports it as available.
        case .unavailable: "The on-device model isn't ready yet. Try again in a moment."
        case .busy: "The model is busy. Try again in a moment."
        case .tooLong: "This note is too long to summarize."
        case .refused: "The on-device model declined to summarize this note."
        case .unsupportedLanguage: "The on-device model doesn't support this note's language yet."
        case .failed: "Couldn't summarize this note. Try again."
        }
    }
}
