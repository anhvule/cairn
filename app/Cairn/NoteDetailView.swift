import CairnCore
import SwiftUI

/// One note: its text, its Enrichment, and a live summary on request.
struct NoteDetailView: View {
    let engine: CairnEngine
    /// The note as it was opened; `note` follows later changes.
    let opened: Note

    private var note: Note {
        engine.notes.first { $0.id == opened.id } ?? opened
    }

    /// Counts requests; each new value starts a summary, and leaving cancels it.
    @State private var request = 0
    @State private var isSummarizing = false
    @State private var summary = ""
    @State private var failure: String?
    @State private var saveError: String?
    /// Held here, not in its row, which scrolls away.
    @State private var playback = Playback()

    var body: some View {
        List {
            if let audio = note.audioURL {
                Section("Recording") {
                    AudioPlayerView(playback: playback, url: audio)
                }
                transcript
            } else {
                Section {
                    Text(note.text)
                        .textSelection(.enabled)
                }
            }
            NoteFieldsView(engine: engine, note: note)
            if !note.text.isEmpty {
                liveSummary
            }
        }
        .navigationTitle(note.title ?? (note.audioURL == nil ? "Note" : "Voice note"))
        .navigationBarTitleDisplayMode(.inline)
        // A change in availability makes an earlier failure out of date.
        .onChange(of: engine.availability) {
            failure = nil
        }
        // A summary of words that have since been corrected is out of date.
        .onChange(of: note.text) {
            // Zero also cancels a summary of the old words that is still arriving.
            request = 0
            isSummarizing = false
            summary = ""
            failure = nil
        }
        .task(id: request) {
            guard request > 0 else { return }
            await summarize()
        }
        .onDisappear { playback.pause() }
    }

    private var transcript: some View {
        Section("Transcript") {
            if let status = note.transcription, status != .done {
                TranscriptionStatusView(status: status)
            }
            EditableText(
                prompt: note.transcription == .pending ? "Or type it yourself" : "No transcript",
                value: note.text,
                identifier: "transcript-field"
            ) { text in
                save { try engine.setText(text, of: note.id) }
            }
            if note.transcription?.canRetry == true, !note.isTextEdited {
                Button("Transcribe again") {
                    save { try engine.retryTranscription(of: note.id) }
                }
                .accessibilityIdentifier("transcribe-button")
            }
            if let saveError {
                Text(saveError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }

    private var liveSummary: some View {
        Section("Live summary") {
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

    private func save(_ change: () throws -> Void) {
        do {
            try change()
            saveError = nil
        } catch {
            saveError = "Couldn't save: \(error.localizedDescription)"
        }
    }

    private func summarize() async {
        summary = ""
        failure = nil
        defer { isSummarizing = false }
        do {
            for try await soFar in engine.summary(of: note) {
                guard !Task.isCancelled else { return }
                summary = soFar
            }
        } catch {
            guard !Task.isCancelled else { return }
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
