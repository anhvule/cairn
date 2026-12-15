import Foundation
import FoundationModels

/// The Vision-backed OCR tool Ask gives the model for photo notes.
struct NoteOCRTool: Tool {
    let notes: [Note]
    let recognize: CairnEngine.Recognizer

    /// Matches Apple's system tool name so prompts and tests align with the spec.
    let name = "OCRTool"
    let description = """
        Reads the text in a photo note's image on the device. Use this when the \
        question is about what is visible in the picture, not only the stored words.
        """

    @Generable
    struct Arguments {
        @Guide(description: "The title of the photo note to read, as given in lookUpNotes.")
        var noteTitle: String
    }

    func call(arguments: Arguments) async throws -> String {
        let wanted = arguments.noteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let note = notes.first(where: { $0.name == wanted || $0.title == wanted }),
              let image = note.imageURL
        else {
            return "No photo note with that title."
        }
        let text = try await recognize(image).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "No text was found in the image." : text
    }
}