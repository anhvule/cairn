import CairnCore
import SwiftUI

/// Why a photo note has no extracted text yet, or never will.
struct OCRStatusView: View {
    let status: OCRStatus

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(status == .failed ? Color.readableError : Color.readableSecondary)
            .accessibilityIdentifier("ocr-status")
    }

    private var title: String {
        switch status {
        case .pending: "Reading text from the image"
        case .done: "No text found"
        case .noText: "No text found"
        case .failed: "Couldn't read the image"
        }
    }

    private var symbol: String {
        switch status {
        case .pending: "clock"
        case .done, .noText: "text.badge.xmark"
        case .failed: "exclamationmark.triangle"
        }
    }
}

extension OCRStatus {
    var canRetry: Bool {
        self == .failed || self == .noText
    }
}