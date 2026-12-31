import CairnCore
import SwiftUI

/// Why a voice note has no transcript yet, or never will.
struct TranscriptionStatusView: View {
    let status: TranscriptionStatus

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(status == .failed ? Color.readableError : Color.readableSecondary)
            .accessibilityIdentifier("transcription-status")
    }

    private var title: String {
        switch status {
        case .pending: "Waiting to be transcribed"
        case .done: "No transcript"
        case .noSpeech: "No speech found"
        case .unsupportedLanguage: "Your iPhone's language can't be transcribed yet"
        case .unavailable: "This device can't transcribe"
        case .failed: "Transcription failed"
        }
    }

    private var symbol: String {
        switch status {
        case .pending: "clock"
        case .done: "text.badge.xmark"
        case .noSpeech: "speaker.slash"
        case .unsupportedLanguage, .unavailable, .failed: "exclamationmark.triangle"
        }
    }
}

extension TranscriptionStatus {
    /// Whether trying again could turn out differently.
    var canRetry: Bool {
        self == .failed || self == .noSpeech || self == .unsupportedLanguage
    }
}
