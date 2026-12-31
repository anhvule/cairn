import FoundationModels

// Stand-ins for CairnCore features. They take `any LanguageModel`,
// which is the injection point the app would use.

@Generable
public struct NoteLabels {
    public var title: String
    public var tags: [String]
}

public func label(_ note: String, using model: any LanguageModel) async throws -> NoteLabels {
    let session = LanguageModelSession(model: model)
    return try await session.respond(to: note, generating: NoteLabels.self).content
}

/// Calls `onSnapshot` with the text so far. The same text can arrive more than once.
public func summarize(
    _ note: String,
    using model: any LanguageModel,
    onSnapshot: (String) async -> Void
) async throws {
    let session = LanguageModelSession(model: model)
    for try await snapshot in session.streamResponse(to: note) {
        await onSnapshot(snapshot.content)
    }
}
