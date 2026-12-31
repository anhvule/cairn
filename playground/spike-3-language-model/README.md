# Spike: fake language model and context size (issue #3)

Throwaway code. Nothing here is imported by the app.

## 1. A test fake can conform to `LanguageModel`

`ScriptedModel` replays a script, and `LanguageModelSession` treats it like any other model.

Inject it as `any LanguageModel`:

```swift
func label(_ note: String, using model: any LanguageModel) async throws -> NoteLabels {
    let session = LanguageModelSession(model: model)
    return try await session.respond(to: note, generating: NoteLabels.self).content
}

// App
try await label(note, using: SystemLanguageModel.default)
// Test
try await label(note, using: ScriptedModel(.json(#"{"title": "Infra budget", "tags": []}"#)))
```

What a conformance needs:

- `capabilities` (`.guidedGeneration` for `@Generable` results), `executorConfiguration` and an `Executor`.
- The executor's `respond` sends `.response(action: .appendText(…))` events, or throws.
- A structured result is the same event carrying JSON text.

Seen on the iOS 27.2 simulator:

- Snapshots lag the executor by a couple of fragments, and repeat. A two-fragment reply produced no partial snapshot, and sometimes none arrives until more fragments do. Don't assert exact snapshot sequences, and don't pause the fake until a snapshot arrives: that can hang.
- A thrown `LanguageModelError` reaches the caller with the same case.
- The protocol has **no** availability, `contextSize` or `tokenCount(for:)`. See [decision 0004](../../notes/decisions/0004-testing-the-language-model.md).

Run the tests (from this folder):

```sh
xcodebuild test -scheme FakeModelSpike-Package -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

## 2. Context size on the 15 Pro Max: 8192

Measured 2026-12-10 on iOS 27.3:

```
availability: available
contextSize: 8192
tokenCount, 1 sentence (67 chars): 17
tokenCount, 10 sentences (679 chars): 161
tokenCount, NoteLabels schema: 69
```

To run it again, open `ContextProbe/ContextProbe.xcodeproj`, pick your team under Signing & Capabilities, select the phone and Run.

For reference only, the iOS 27.2 **simulator** on the M1 Pro (not the phone) reported:

```
availability: available
contextSize: 4096
tokenCount, 1 sentence (67 chars): 17
tokenCount, 10 sentences (679 chars): 161
tokenCount, NoteLabels schema: 75
```
