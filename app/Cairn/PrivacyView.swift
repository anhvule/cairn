import SwiftUI

/// What runs on the device and what stays local ([#20](https://github.com/anhvule/cairn/issues/20)).
struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(PrivacyStatement.title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text(PrivacyStatement.body)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("privacy-statement")
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum PrivacyStatement {
    static let title = "What runs on your device"

    static let body = """
        Everything Cairn does with your notes happens on this iPhone: saving them, turning speech into text, reading the text in photos, searching, adding titles, summaries and tags, and answering questions. Cairn sends your notes nowhere. It has no servers, no accounts and no analytics.

        Answers and summaries come from Apple's on-device model, or from an open model if you choose one in Advanced. Cairn doesn't use Private Cloud Compute.

        Downloading a model uses the network. It fetches files to this iPhone and sends none of your notes. That is true of an open model you download in Advanced, and of the speech and language models iOS downloads for Cairn.

        Cairn adds your notes to this iPhone's Spotlight, so you can find them from the Home Screen. If you back up this iPhone, to iCloud or to a computer, the backup includes your notes.
        """
}
