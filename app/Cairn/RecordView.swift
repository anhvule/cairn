import CairnCore
import SwiftUI

/// Records a voice note, showing the words as they are heard. Anything but
/// Cancel keeps the recording.
struct RecordView: View {
    let engine: CairnEngine
    let saved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var recording: LiveRecording?
    @State private var failure: String?
    @State private var isConfirmingCancel = false
    /// True once the recording has been saved or thrown away.
    @State private var isFinished = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let failure {
                        Text(failure)
                            .foregroundStyle(Color.readableError)
                            .accessibilityIdentifier("record-error")
                    }
                    if let recording {
                        words(of: recording)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .navigationTitle(isFinished ? "Recording saved" : "Recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isFinished || recording == nil ? "Close" : "Cancel") {
                        if isFinished || recording == nil {
                            dismiss()
                        } else {
                            isConfirmingCancel = true
                        }
                    }
                    .accessibilityIdentifier("cancel-recording")
                    .confirmationDialog("Discard this recording?", isPresented: $isConfirmingCancel) {
                        Button("Discard", role: .destructive, action: discard)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if recording != nil, !isFinished {
                    Button("Stop and save", systemImage: "stop.circle.fill", action: save)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityLabel("Stop and save recording")
                        .accessibilityIdentifier("stop-button")
                        .padding()
                }
            }
        }
        .interactiveDismissDisabled()
        .task { await start() }
        // Auto-Lock would end a long note part way through.
        .onChange(of: recording != nil && !isFinished) { _, isRecording in
            UIApplication.shared.isIdleTimerDisabled = isRecording
        }
        // A call or a pulled headset ends the recording; keep what there is.
        .onChange(of: recording?.isInterrupted) {
            if recording?.isInterrupted == true { save() }
        }
        // Recording can't go on in the background.
        .onChange(of: scenePhase) {
            if scenePhase == .background { save() }
        }
        .onDisappear {
            save()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    @ViewBuilder
    private func words(of recording: LiveRecording) -> some View {
        if let reason = recording.transcriptionFailure {
            Text(reason == .unsupportedLanguage
                ? "Live words aren't available in your iPhone's language. The audio is still being recorded."
                : "Live words aren't available right now. The audio is still being recorded.")
                .foregroundStyle(Color.readableSecondary)
                .accessibilityIdentifier("live-unavailable")
        }
        if !recording.transcript.isEmpty || recording.transcriptionFailure == nil {
            Text(recording.transcript.isEmpty ? "Listening…" : recording.transcript)
                .font(.title3)
                .foregroundStyle(recording.transcript.isEmpty ? Color.readableSecondary : Color.primary)
                .accessibilityIdentifier("live-transcript")
        }
    }

    private func start() async {
        do {
            #if DEBUG
            let started = DebugFixtures.usesMemoryStore
                ? try LiveRecording.silent(heard: "Made-up words, as if someone were speaking.")
                : try await LiveRecording.start()
            #else
            let started = try await LiveRecording.start()
            #endif
            // The sheet may have been closed while the person was being asked.
            guard !Task.isCancelled, !isFinished else { return started.cancel() }
            recording = started
        } catch RecordingError.microphoneDenied {
            failure = "Cairn can't use the microphone. Turn it on in Settings, under Apps, Cairn."
        } catch {
            failure = "Couldn't start recording: \(error.localizedDescription)"
        }
    }

    private func save() {
        guard let recording, !isFinished else { return }
        var isPartial = false
        do {
            try recording.stop()
        } catch {
            isPartial = true
        }
        do {
            try engine.capture(audio: recording.url)
        } catch {
            // The file stays, so Stop and save can be tried again.
            failure = "Couldn't save this recording: \(error.localizedDescription)"
            return
        }
        recording.discardFile()
        isFinished = true
        saved()
        if isPartial {
            failure = "Part of this recording couldn't be written. The rest is saved."
        } else {
            dismiss()
        }
    }

    private func discard() {
        isFinished = true
        recording?.cancel()
        dismiss()
    }
}
