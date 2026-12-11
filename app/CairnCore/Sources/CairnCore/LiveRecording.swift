import AVFAudio
import Foundation
import Observation
import Speech

/// Why a recording couldn't start or be kept.
public enum RecordingError: Error, Equatable, Sendable {
    case microphoneDenied
    case noMicrophone
    /// The audio couldn't be written to the file.
    case writeFailed
}

/// One voice recording: audio goes to a file while the words appear in
/// `transcript`. The file is what gets captured; the live words are only for
/// watching, so recording carries on when they can't be produced.
@MainActor
@Observable
public final class LiveRecording {
    /// What has been heard so far.
    public private(set) var transcript = ""
    /// Why there are no live words, if there aren't going to be any.
    public private(set) var transcriptionFailure: TranscriptionError?
    /// True once the system has stopped the microphone, for example for a call.
    public private(set) var isInterrupted = false

    /// The audio, complete after `stop()`.
    @ObservationIgnored public let url: URL

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let tape: Tape
    @ObservationIgnored private let audio: AsyncStream<AVReadOnlyAudioPCMBuffer>
    @ObservationIgnored private var transcribing: Task<Void, Never>?
    @ObservationIgnored private var watching: [Task<Void, Never>] = []
    @ObservationIgnored private var isRunning = true

    /// Asks for the microphone if needed and starts recording.
    public static func start(
        locale: Locale = Transcription.preferredLocale
    ) async throws -> LiveRecording {
        guard await AVAudioApplication.requestRecordPermission() else {
            throw RecordingError.microphoneDenied
        }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        let recording = try LiveRecording()
        recording.transcribe(in: locale)
        return recording
    }

    private init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "Recording-\(UUID().uuidString).m4a")
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw RecordingError.noMicrophone
        }
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
            ],
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )
        tape = Tape(file)
        let (audio, continuation) = AsyncStream.makeStream(of: AVReadOnlyAudioPCMBuffer.self)
        self.audio = audio
        try Self.tap(input, format: format, tape: tape, into: continuation)
        engine.prepare()
        try engine.start()
        watch()
    }

    /// Ends the recording and finishes the file at `url`.
    public func stop() throws {
        end()
        guard !tape.hasFailed else { throw RecordingError.writeFailed }
    }

    /// Ends the recording and deletes the file.
    public func cancel() {
        end()
        discardFile()
    }

    /// Deletes the file, once it has been captured.
    public func discardFile() {
        try? FileManager.default.removeItem(at: url)
    }

    private func end() {
        guard isRunning else { return }
        isRunning = false
        watching.forEach { $0.cancel() }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        tape.close()
        transcribing?.cancel()
        try? AVAudioSession.sharedInstance()
            .setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The tap runs on an audio thread, so it must not be isolated to the main actor.
    private nonisolated static func tap(
        _ input: AVAudioInputNode,
        format: AVAudioFormat,
        tape: Tape,
        into continuation: AsyncStream<AVReadOnlyAudioPCMBuffer>.Continuation
    ) throws {
        try input.installAudioTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            tape.write(buffer)
            continuation.yield(buffer)
        }
    }

    private func watch() {
        let interruptions = NotificationCenter.default
            .notifications(named: AVAudioSession.interruptionNotification)
            .map { _ in () }
        // A new input, such as headphones being unplugged, stops the engine.
        let changes = NotificationCenter.default
            .notifications(named: .AVAudioEngineConfigurationChange, object: engine)
            .map { _ in () }
        watching = [
            Task { [weak self] in
                for await _ in interruptions { self?.isInterrupted = true }
            },
            Task { [weak self] in
                for await _ in changes { self?.isInterrupted = true }
            },
        ]
    }

    private func transcribe(in locale: Locale) {
        let audio = audio
        transcribing = Task { [weak self] in
            do {
                // Audio recorded while the model gets ready waits in the stream.
                let transcriber = try await Transcription.transcriber(
                    for: locale, preset: .progressiveTranscription)
                let converter = try await AnalyzerInputConverter
                    .converter(compatibleWith: [transcriber])
                let analyzer = SpeechAnalyzer(modules: [transcriber])
                let (inputs, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
                try await analyzer.start(inputSequence: inputs)
                let reading = Task { [weak self] in
                    var settled = ""
                    for try await result in transcriber.results {
                        let words = String(result.text.characters)
                        if result.isFinal {
                            settled += words
                            self?.transcript = settled
                        } else {
                            self?.transcript = settled + words
                        }
                    }
                }
                defer {
                    reading.cancel()
                    continuation.finish()
                    Task { await analyzer.cancelAndFinishNow() }
                }
                for await buffer in audio {
                    let samples = AVAudioPCMBuffer(copying: buffer)
                    for input in try converter.convert(samples, at: nil) {
                        continuation.yield(input)
                    }
                }
            } catch is CancellationError {
            } catch {
                self?.transcriptionFailure = error as? TranscriptionError ?? .unavailable
            }
        }
    }
}

/// The file being recorded, written from the audio thread and closed from the main one.
private final class Tape: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var failed = false

    init(_ file: AVAudioFile) {
        self.file = file
    }

    var hasFailed: Bool {
        lock.withLock { failed }
    }

    func write(_ buffer: AVReadOnlyAudioPCMBuffer) {
        lock.withLock {
            do {
                try file?.write(from: buffer)
            } catch {
                failed = true
            }
        }
    }

    func close() {
        lock.withLock {
            file?.close()
            file = nil
        }
    }
}
