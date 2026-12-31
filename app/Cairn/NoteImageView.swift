import SwiftUI

/// Shows a photo note's original image.
struct NoteImageView: View {
    let url: URL

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .accessibilityLabel("Original photo")
                    .accessibilityIdentifier("note-image")
            } else {
                ProgressView()
            }
        }
        .task(id: url) {
            image = UIImage(contentsOfFile: url.path())
        }
    }
}