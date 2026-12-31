import CairnCore
import Foundation
import FoundationModels
import os

/// A language model that replays a script instead of running inference
/// (decision 0004). A `LanguageModelSession` can't tell it apart from a real one.
struct ScriptedModel: LanguageModel {
    enum Reply: Sendable {
        /// Sent to the session one fragment at a time.
        case text([String])
        case failure(any Error)
        /// Looks notes up with these arguments (JSON), then answers with
        /// whatever the tool returned, so a test sees the results arrive.
        case lookUp(String)
        /// Like `lookUp`, with several calls in one turn.
        case lookUpTogether([String])
        /// Looks notes up, then runs `OCRTool`, then answers.
        case lookUpThenOCR(lookup: String, ocr: String, answer: String)
        /// Runs `OCRTool`, then answers (Ask v1 retrieval already packed notes).
        case ocrThenText(ocr: String, answer: String)
        /// Answers without looking anything up.
        case guess(String)
        /// Throws context overflow once, then answers.
        case overflowThenText(String)
        /// Calls this tool with arguments (JSON) made from the prompt, then
        /// answers with whatever the tool returned.
        case call(tool: String, arguments: @Sendable (String) -> String)
        /// One string per session request, in order.
        case sequentialText([String])
    }

    let reply: Reply
    let overflowAttempts = OverflowAttempts()
    let sequentialRequests = RequestCounter()
    /// Runs before each text fragment is sent, so a test can pace the stream.
    let beforeFragment: @Sendable () async -> Void

    /// Answers Enrichment's requests, which `reply` doesn't: its structured
    /// request and the plain part summaries of a long note.
    let enrichment: (@Sendable (Request) async throws -> String)?
    /// The Enrichment sent when there is no `enrichment`.
    var plainEnrichment = enrichmentJSON()

    /// Sent after a `.text` reply, as a real model reports its token counts.
    /// `nil` leaves the framework with only the fragments it saw.
    var usage: (inputTokens: Int, reasoningTokens: Int)?

    struct Request: Sendable {
        let prompt: String
        /// True when the reply must be the Enrichment as JSON.
        let isStructured: Bool
    }

    init(_ reply: Reply, beforeFragment: @escaping @Sendable () async -> Void = {}) {
        self.reply = reply
        self.beforeFragment = beforeFragment
        self.enrichment = nil
    }

    /// A model for Enrichment tests: every request goes to `enrichment`.
    init(enrichment: @escaping @Sendable (Request) async throws -> String) {
        self.reply = .text([])
        self.beforeFragment = {}
        self.enrichment = enrichment
    }

    var capabilities: LanguageModelCapabilities { .init([.guidedGeneration, .toolCalling]) }
    var executorConfiguration: Executor.Configuration { .init() }

    struct Executor: LanguageModelExecutor {
        // Empty on purpose: the script travels on the model, which `respond` receives.
        struct Configuration: Hashable, Sendable {}

        init(configuration: Configuration) {}

        func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: ScriptedModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            let isStructured = request.schema != nil
            if model.enrichment != nil || isStructured {
                let text = try await model.enrichment?(
                    Request(prompt: Self.lastPrompt(in: request), isStructured: isStructured)
                ) ?? model.plainEnrichment
                await channel.send(.response(action: .appendText(text, tokenCount: 1)))
                return
            }
            switch model.reply {
            case .text(let fragments):
                for fragment in fragments {
                    await model.beforeFragment()
                    try Task.checkCancellation()
                    await channel.send(.response(action: .appendText(fragment, tokenCount: 1)))
                }
                if let usage = model.usage {
                    await channel.send(.response(action: .updateUsage(
                        input: .init(totalTokenCount: usage.inputTokens, cachedTokenCount: 0),
                        output: .init(
                            totalTokenCount: fragments.count + usage.reasoningTokens,
                            reasoningTokenCount: usage.reasoningTokens))))
                }
            case .failure(let error):
                throw error
            case .guess(let text):
                await channel.send(.response(action: .appendText(text, tokenCount: 1)))
            case .lookUpTogether(let calls):
                if let output = Self.toolOutput(in: request) {
                    await channel.send(.response(action: .appendText("From the notes: \(output)", tokenCount: 1)))
                } else {
                    for (index, arguments) in calls.enumerated() {
                        await channel.send(.toolCalls(entryID: "calls", action: .toolCall(
                            id: "call-\(index)", name: "lookUpNotes",
                            action: .appendArguments(arguments, tokenCount: 1))))
                    }
                }
            case .lookUp(let arguments):
                if let output = Self.toolOutput(in: request) {
                    await channel.send(.response(action: .appendText("From the notes: \(output)", tokenCount: 1)))
                } else {
                    await channel.send(.toolCalls(action: .toolCall(
                        id: "call-1", name: "lookUpNotes",
                        action: .appendArguments(arguments, tokenCount: 1))))
                }
            case .call(let tool, let arguments):
                if let output = Self.toolOutput(in: request) {
                    await channel.send(.response(action: .appendText("From the tool: \(output)", tokenCount: 1)))
                } else {
                    await channel.send(.toolCalls(action: .toolCall(
                        id: "call-1", name: tool,
                        action: .appendArguments(arguments(Self.lastPrompt(in: request)), tokenCount: 1))))
                }
            case .overflowThenText(let text):
                if model.overflowAttempts.bump() == 1 {
                    throw Failure.contextOverflow.error
                }
                await channel.send(.response(action: .appendText(text, tokenCount: 1)))
            case .sequentialText(let texts):
                let index = model.sequentialRequests.bump() - 1
                let text = texts[min(index, texts.count - 1)]
                await channel.send(.response(action: .appendText(text, tokenCount: 1)))
            case .lookUpThenOCR(let lookup, let ocr, let answer):
                let outputs = Self.toolOutputs(in: request)
                if outputs.isEmpty {
                    await channel.send(.toolCalls(action: .toolCall(
                        id: "call-1", name: "lookUpNotes",
                        action: .appendArguments(lookup, tokenCount: 1))))
                } else if outputs.count == 1 {
                    await channel.send(.toolCalls(action: .toolCall(
                        id: "call-ocr", name: "OCRTool",
                        action: .appendArguments(ocr, tokenCount: 1))))
                } else {
                    await channel.send(.response(action: .appendText(answer, tokenCount: 1)))
                }
            case .ocrThenText(let ocr, let answer):
                let outputs = Self.toolOutputs(in: request)
                if outputs.isEmpty {
                    await channel.send(.toolCalls(action: .toolCall(
                        id: "call-ocr", name: "OCRTool",
                        action: .appendArguments(ocr, tokenCount: 1))))
                } else {
                    await channel.send(.response(action: .appendText(answer, tokenCount: 1)))
                }
            }
        }

        private static func toolOutput(in request: LanguageModelExecutorGenerationRequest) -> String? {
            toolOutputs(in: request).last
        }

        private static func toolOutputs(in request: LanguageModelExecutorGenerationRequest) -> [String] {
            request.transcript.compactMap { entry in
                guard case .toolOutput(let output) = entry else { return nil }
                return output.segments.compactMap { segment in
                    if case .text(let text) = segment { text.content } else { nil }
                }.joined()
            }
        }

        private static func lastPrompt(in request: LanguageModelExecutorGenerationRequest) -> String {
            for entry in request.transcript.reversed() {
                if case .prompt(let prompt) = entry {
                    return prompt.segments.compactMap { segment in
                        if case .text(let text) = segment { text.content } else { nil }
                    }.joined()
                }
            }
            return ""
        }
    }
}

/// A structured reply, as the model would send it.
final class RequestCounter: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: 0)
    func bump() -> Int {
        lock.withLock { state in
            state += 1
            return state
        }
    }
}

final class OverflowAttempts: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: 0)
    func bump() -> Int {
        lock.withLock { state in
            state += 1
            return state
        }
    }
}

func enrichmentJSON(title: String = "A title", tags: [String] = [], summary: String = "A summary.") -> String {
    let data = try! JSONSerialization.data(withJSONObject: ["title": title, "tags": tags, "summary": summary])
    return String(decoding: data, as: UTF8.self)
}

/// A context budget that counts words, so a test can force trimming with small numbers.
extension ContextBudget {
    static func words(_ contextSize: Int) -> ContextBudget {
        ContextBudget(contextSize: contextSize) { $0.split(whereSeparator: \.isWhitespace).count }
    }
}

enum Failure: Sendable {
    case rateLimited, timeout, concurrentRequests, contextOverflow, guardrail, refusal, unsupportedLanguage, assetsGone, unknown

    var error: any Error {
        switch self {
        case .rateLimited:
            LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "scripted"))
        case .timeout:
            LanguageModelError.timeout(.init(debugDescription: "scripted"))
        case .concurrentRequests:
            LanguageModelSession.Error.concurrentRequests
        case .contextOverflow:
            LanguageModelError.contextSizeExceeded(
                .init(contextSize: 4096, tokenCount: 5000, debugDescription: "scripted"))
        case .guardrail:
            LanguageModelError.guardrailViolation(.init(debugDescription: "scripted"))
        case .refusal:
            LanguageModelError.refusal(
                .init(explanation: "scripted", debugDescription: "scripted"))
        case .unsupportedLanguage:
            LanguageModelError.unsupportedLanguageOrLocale(
                .init(languageCode: "tlh", debugDescription: "scripted"))
        case .assetsGone:
            SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "scripted"))
        case .unknown:
            URLError(.unknown)
        }
    }
}
