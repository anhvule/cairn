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
        Cairn keeps your notes on this iPhone or iPad. Capture, search, and Ask use on-device storage and Apple's on-device intelligence (and optional open models you install yourself). Your note text, photos, audio, and search index are not sent to Cairn's servers because Cairn has no servers for your content.

        Voice transcription and photo text recognition run with system on-device APIs. Ask packs passages from your notes into the on-device language model; optional OCR during Ask reads image files already saved in the app sandbox.

        Apple may process some requests through Apple Intelligence according to your system settings. Cairn does not add a separate cloud upload for your note content. Features that would send note text off the device would require an explicit choice in the app, not silent fallback.
        """
}