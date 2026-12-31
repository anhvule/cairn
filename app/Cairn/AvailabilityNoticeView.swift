import CairnCore
import SwiftUI

/// Explains why AI features are off.
struct AvailabilityNoticeView: View {
    let notice: AvailabilityNotice

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if notice.isInProgress {
                    ProgressView()
                }
                Text(notice.title)
                    .font(.headline)
            }
            Text(notice.message)
                .font(.subheadline)
                .foregroundStyle(Color.readableSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("availability-notice")
    }
}
