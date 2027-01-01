# Note content stays on the device

Engineering note for [#20](https://github.com/anhvule/cairn/issues/20). It has a trace of the running app in the simulator and a read of the code. **It has not been traced on an iPhone.**

## Trace of the running app (simulator)

| | |
|---|---|
| Date | 2026-12-31, 13:43 (scripted model) and 13:44 (Apple's model) |
| Ran on | iPhone 18 Pro **simulator**, iOS 27.3 (24C64), on a MacBook Pro (MacBookPro18,1, M1 Pro), macOS 26.7.1 |
| Build | Debug, Xcode 27.3 (27C47) |
| Notes | made up, in a memory-only store |
| Command | `playground/network-watch/run.sh gt-cairn-20` and `playground/network-watch/run.sh gt-cairn-20 real` |

A UI test (`CaptureSearchAskTests`) opens Cairn with a photo note and two voice notes, types a text note, searches, and asks a question. A small library loaded into the Cairn process (`playground/network-watch/netlog.c`) logs every call to `connect`, `connectx`, `sendto` or `sendmsg` with an internet address, `getaddrinfo`, and `nw_connection_start`, which `URLSession` goes through.

| Run | Network calls by Cairn | How Ask ended |
|---|---|---|
| Control: a program that fetches one web page, run before each walk | 4 each time | |
| Scripted model | **0** | answered |
| Apple's model | **0** | failed: "Couldn't answer that. Try again." |

The control shows the method does see a request. An earlier control logged nothing once because its page came from the cache; it no longer uses one, and the script stops if it logs nothing.

What this does not show:

- **Other processes.** Apple's model, Spotlight, and asset downloads run in system processes, outside Cairn. In the simulator `apsd` (push), an `assistant` process and `nsurlsessiond` had connections open during the runs. What they sent was not inspected, and nothing here ties them to Cairn. That Apple's on-device model keeps prompts on the device is Apple's statement, not something measured here.
- **A real answer.** This simulator hands model requests to the Mac's own model, which is older, and it refused them: `InferenceError::inferenceFailed::Encountered an unknown special token: com.apple.fm.language.safety_guardrail`. The request was made; no answer came back.
- **Speech to text.** The simulator reports "This device can't transcribe", so voice notes were saved but not transcribed. The microphone was not used.
- **Photo picker and document camera.** The photo note was made in code. The picker and the scanner are Apple's screens.

### Still to do on an iPhone

Instruments can't record connections in the simulator ("Recording of 'Network Connections' is not supported in the Simulator"), but it can on a phone. With the phone unlocked, start the trace, then the walk:

```bash
xcrun xctrace record --template Network --device <udid> --all-processes \
  --time-limit 180s --output build/cairn-network.trace &
TEST_RUNNER_CAIRN_REAL_MODEL=1 xcodebuild test -project app/Cairn.xcodeproj -scheme Cairn \
  -destination 'platform=iOS,id=<udid>' -derivedDataPath build/dd \
  -only-testing:CairnUITests/CaptureSearchAskTests DEVELOPMENT_TEAM=<team> -allowProvisioningUpdates
```

Then open the trace and look for connections under Cairn. The walk uses the memory-only store, so it doesn't open the owner's notes or write to the phone's Spotlight index.

## Read of the code

| Step | Where | What it uses |
|---|---|---|
| Text, audio and photo capture | `CairnEngine.capture` | SwiftData and files in the app's own folder |
| Speech to text | `Transcription.onDevice` | `SpeechAnalyzer`; iOS may download the language's speech model first |
| Text in photos | `OCR.onDevice` | Vision |
| Search | `CairnEngine.search` | an index in SwiftData, `NLContextualEmbedding`, or `CoreAIEmbedder` with a model file copied to the phone |
| Ask, summaries, enrichment | `LanguageModelSession` | Apple's on-device model, or the MLX model running inside the app; Private Cloud Compute is not used ([0003](decisions/0003-private-cloud-compute-not-built.md)) |
| Spotlight | `SpotlightIndex` | the phone's own Spotlight index, which gets each note's name, text, summary, tags and date. Deleting a note removes its item |

The only code in the app that asks for a download is `BackgroundAssetsTransport` ([0019](decisions/0019-model-weights-download.md)). It runs when somebody taps Download in Advanced. It asks iOS for four files by their fixed addresses on huggingface.co and passes nothing from a note. As with any download, the server sees the phone's network address. iOS itself makes the requests, outside Cairn, so the trace above would not show them.

Background Assets also requires an address that iOS may fetch by itself when Cairn is installed or updated. Cairn has no use for that, so the address is `https://cairn.invalid/no-manifest`. Names ending in `.invalid` never exist, so at most the phone asks its name server for it and gets no address.

Since [#16](https://github.com/anhvule/cairn/issues/16) the app also links swift-transformers for the MLX model's tokenizer, and that package brings HTTP code for downloading models. Cairn only calls its loader for a local folder (`AutoTokenizer.from(modelFolder:)`). The trace above was made before that and did not run MLX.

Notes are in Application Support and are not excluded from backup, so an iCloud or computer backup of the phone includes them.

## In the app

`PrivacyView`, from **Privacy** on the note list. It says that downloading a model fetches files and sends no notes, and it mentions Spotlight and backups.
