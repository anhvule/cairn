import Foundation
import ImageIO
import Vision

/// Why text couldn't be read from an image.
public enum OCRError: Error, Equatable, Sendable {
    /// The image couldn't be opened.
    case unreadableImage
    /// Vision couldn't run on this device.
    case unavailable
}

/// On-device text recognition with Vision. The image never leaves the phone.
public enum OCR {
    /// All the text Vision sees in an image file, in reading order.
    @Sendable
    public static func onDevice(_ url: URL) async throws -> String {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw OCRError.unreadableImage }

        return try await recognize(image)
    }

    /// All the text Vision sees in an image, in reading order.
    @Sendable
    public static func onDevice(_ image: CGImage) async throws -> String {
        try await recognize(image)
    }

    private static func recognize(_ image: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}