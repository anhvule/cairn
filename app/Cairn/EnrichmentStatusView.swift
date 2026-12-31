import CairnCore
import SwiftUI

/// Where a note is in Enrichment, in one line.
struct EnrichmentStatusView: View {
    let status: EnrichmentStatus

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption)
            .foregroundStyle(status == .failed ? Color.readableError : Color.readableSecondary)
            .accessibilityIdentifier("enrichment-status")
    }

    private var title: String {
        switch status {
        case .pending: "Enrichment pending"
        case .done: "Enriched"
        case .failed: "Enrichment failed"
        }
    }

    private var symbol: String {
        switch status {
        case .pending: "clock"
        case .done: "checkmark.circle"
        case .failed: "exclamationmark.triangle"
        }
    }
}
