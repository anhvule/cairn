import AVFAudio
import Foundation
import Speech

/// Why speech couldn't be turned into text.
public enum TranscriptionError: Error, Equatable, Sendable {
    /// This device has no on-device transcriber.
    case unavailable
    /// The transcriber doesn't know the language.
    case unsupportedLanguage
    /// The language's model isn't on the phone yet and couldn't be downloaded.
    /// Worth trying again later.
    case notReady
}

/// On-device transcription with `SpeechAnalyzer`. The audio never leaves the
/// phone; only a language's model is downloaded, once.
public enum Transcription {
    /// The language the phone is set to first. There is no fallback to another
    /// one, which would write down confident nonsense.
    public static var preferredLocale: Locale {
        Locale.preferredLanguages.first.map(Locale.init(identifier:)) ?? .current
    }

    /// Everything said in an audio file.
    @Sendable
    public static func onDevice(_ url: URL) async throws -> String {
        try await onDevice(url, locale: preferredLocale)
    }

    public static func onDevice(_ url: URL, locale: Locale) async throws -> String {
        let transcriber = try await transcriber(for: locale, preset: .transcription)
        let file = try AVAudioFile(forReading: url)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        async let text = transcriber.results.reduce(into: "") { text, result in
            text += String(result.text.characters)
        }
        do {
            if let end = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: end)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            throw error
        }
        return try await text
    }

    /// Transcribes audio as it arrives, reporting everything heard so far each
    /// time that changes. The latest words may still be revised.
    ///
    /// Returns when `audio` ends, with the words settled.
    static func live(
        _ audio: AsyncStream<AVReadOnlyAudioPCMBuffer>,
        locale: Locale,
        heard: @escaping @MainActor (String) -> Void
    ) async throws {
        // Audio that arrives while the model gets ready waits in the stream.
        let transcriber = try await transcriber(for: locale, preset: .progressiveTranscription)
        let converter = try await AnalyzerInputConverter.converter(compatibleWith: [transcriber])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (inputs, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        async let reading: Void = {
            var settled = ""
            for try await result in transcriber.results {
                let words = String(result.text.characters)
                if result.isFinal {
                    settled += words
                    await heard(settled)
                } else {
                    await heard(settled + words)
                }
            }
        }()
        do {
            try await analyzer.start(inputSequence: inputs)
            for await buffer in audio {
                for input in try converter.convert(AVAudioPCMBuffer(copying: buffer), at: nil) {
                    continuation.yield(input)
                }
            }
            try Task.checkCancellation()
            for input in try converter.flush() {
                continuation.yield(input)
            }
            continuation.finish()
            try await analyzer.finalizeAndFinishThroughEndOfInput()
        } catch {
            continuation.finish()
            await analyzer.cancelAndFinishNow()
            throw error
        }
        try await reading
    }

    /// A transcriber for `locale` with its model installed.
    static func transcriber(
        for locale: Locale,
        preset: SpeechTranscriber.Preset
    ) async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable else { throw TranscriptionError.unavailable }
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw TranscriptionError.unsupportedLanguage
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: preset)
        let status = await AssetInventory.status(forModules: [transcriber])
        guard status != .unsupported else { throw TranscriptionError.unsupportedLanguage }
        if status != .installed {
            do {
                try await AssetInventory.assetInstallationRequest(supporting: [transcriber])?
                    .downloadAndInstall()
            } catch {
                // Offline, a model the phone already has still works.
                let installed = await SpeechTranscriber.installedLocales
                guard installed.contains(where: { $0.identifier == supported.identifier }) else {
                    throw TranscriptionError.notReady
                }
            }
        }
        return transcriber
    }
}
