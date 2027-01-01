# 0019 Downloading the open models

Status: accepted, 2026-12-31. Checked in the simulator. **Not checked on an iPhone.**

## Decision

- **Files:** Qwen3 1.7B in 4-bit and 8-bit, from the public `mlx-community` repositories on Hugging Face. Cairn hosts nothing and bundles nothing. `model-weights-catalog.json` lists four files for each model, with an address pinned to one commit, the size and the SHA-256. Sizes and hashes were computed from downloaded copies.
- **Background Assets, in parts of 32 MB, three at a time.** iOS does the downloading, so it goes on when Cairn is in the background or closed. A finished part goes to whichever is running: the app, or the `WeightsDownloader` extension. Without the extension iOS deletes it.
- **A shared inbox.** Both put the file in a folder in the app group. That folder is also the record that somebody wants the model, so a relaunch finds its place from the disk and from iOS's list of downloads. Cancel removes the folder first, so nothing that arrives later is kept.
- **Checked before it counts.** When all files are there, Cairn compares size and SHA-256, then renames the folder into `Documents/models`. A model is installed whole or not at all. The extension doesn't check: it has little time, and Cairn has to be opened to use the model anyway. So a download that ends in the background is installed when Cairn is next opened.
- **Memory** shown is the size of the weights plus 650 MB, the same sum that decides whether MLX may load them ([0016](0016-mlx-backend.md)). A model above 45% of the device's RAM can't be downloaded or used, and the row says why.
- **Space:** a download needs its size plus 500 MB free. A disk that fills up midway is named as the reason.
- **After a broken connection** only the parts under way start again, at most 96 MB. Background Assets can't resume a failed foreground download, which is what Cairn starts while it is open, but Hugging Face serves any stretch of a file. iOS would open all 31 parts at once and lose some of each, so `queue.json` in the inbox lists the parts nobody has started, and Cairn or the extension starts the next one when a part arrives.
- **Trying again:** Cairn tries a broken part up to five times, then stops with the reason, and Download goes on from there. Without any internet connection ("not connected") it stops at once. Opening Cairn goes on with a download that broke off while it was closed. "Discard this download" removes what had arrived.
- **While Cairn is closed** iOS resumes a broken background download by itself, in the middle of a part. In the simulator it went on when the server came back after 40 s, without Cairn being opened.
- **When iOS starts nothing in the background** (Low Power Mode, or Background App Refresh off), iOS cancels the parts under way a few seconds after Cairn leaves the screen, and refuses new ones. They go back in the queue, and the download goes on when Cairn is opened. Until then Cairn doesn't ask again: iOS would refuse, and could suspend Cairn while it holds the queue's lock. So each time Cairn is left, up to 96 MB start over; one download of the whole file would be cancelled too, and start over completely. The text beside the button says that Cairn has to stay open then. Checked in the simulator with Background App Refresh off (see below). Low Power Mode wasn't: the simulator has none.
- **Parts that iOS keeps:** with Background App Refresh off and Cairn closed, iOS doesn't start the extension. It keeps the finished parts and hands them over with the next part that arrives after Cairn is opened. So Cairn fetches parts that were started but aren't here last, and only if they still haven't come.
- **The queue has a lock** (`flock` on a file in the inbox), because the app and the extension both change it. It is held only while the file is read and written. `BADownloadManager`'s exclusive control was not used: it covers every call to the manager and answers later, and the extension has to start the next part before its callback returns.
- **Joining:** when all parts are there, each is added to the file and deleted, so this needs room for one part more. It can be interrupted anywhere. The SHA-256 is that of the whole file.
- **Deleting** shows how much was freed. Deleting the model in use goes back to Apple's model.
- **Mobile data** is allowed. The text beside the button says so.

## What Background Assets needs in the app

Found by trying, on the iOS 27.3 simulator:

- `BADownloadManager.shared` ends the app unless the Info.plist has `BAInitialDownloadRestrictions` with at least one domain, and `BAManifestURL`. `BAMaxInstallSize`, which Apple's documentation calls required, was not needed. Whether App Store review wants it was not checked.
- iOS may fetch `BAManifestURL` by itself on install and update. Cairn has nothing to put there, so it is `https://cairn.invalid/no-manifest`, a name that can't exist. Downloads work with it.
- The app and the extension both need the app group `group.dev.anhvule.cairn`. Without it, Download shows a message and does nothing else.
- iOS refuses a second download with the same name. That happens when Cairn is deleted midway and installed again, because iOS keeps downloading. Cairn takes the running one.
- `CAIRN_ID_SUFFIX` in the project gives a second copy of the app its own bundle ids. Setting `PRODUCT_BUNDLE_IDENTIFIER` for all targets no longer works, because the extension's must start with the app's.

## Checked in the simulator

iPhone 18 Pro **simulator**, iOS 27.3 (24C64), on a MacBook Pro (MacBookPro18,1, M1 Pro), macOS 26.7.1, Xcode 27.3 (27C47), Debug, 2026-12-31. The real 4-bit model, 979.5 MB. The speed is the Mac's connection, not a phone's.

| Time | What happened |
|---|---|
| 20:40:20 | Cairn removed midway through an earlier download |
| 20:40:54 | installed again, Download tapped; iOS refuses the second download, Cairn follows the running one |
| 20:40:58 | cancelled |
| 20:41:02 | downloading again, 8%; Cairn closed |
| 20:41:12 | opened again, 45%; then put in the background |
| 20:41:37 | iOS finishes the last file |
| 20:43:16 | Cairn in front again: checked, installed and in use |

In another run at 20:37 Cairn was back after 30 seconds. The download was still going and finished at 20:39:09. That model was then deleted: "Deleting the model freed 979.5 MB."

At 20:12:38, with Cairn closed, the extension received the weights and kept them (its log: `model.safetensors finished, kept: true`).

With the real files put back in the inbox by hand, launching Cairn installed them without opening Advanced. With one byte of the weights changed, it deleted them instead.

Unit tests cover wrong content, too little space before and during a download, failure, cancel at each stage, relaunch, and files that arrive or get lost while Cairn is closed. A UI test goes through download, cancel, use and delete with made-up models.

**A broken connection**, 2027-01-01, same simulator: a server on the Mac with the real files at 40 MB/s, cut off twice.

| Sent | What happened |
|---|---|
| 222 MB | every connection cut, Cairn open; three parts tried again after 3 s |
| 416 MB | Cairn closed; the extension starts the next parts |
| 608 MB | every connection cut and the server gone for 5 s, Cairn still closed |
| 610 MB | Cairn opened again; the download goes on (it also does without that, see above) |
| 1,001 MB | installed, with the right SHA-256 |

So 22 MB of 979.5 were sent twice. Before this change, each cut started the 968 MB file again. How soon iOS starts the extension's downloads on an iPhone is not known.

**Background App Refresh off for Cairn**, 2027-01-01, same simulator, the server at 16 MB/s. The setting was written with `defaults` (`com.apple.mt`, `KeepAppsUpToDateAppList`); the log of `backgroundassets.user` confirms that iOS obeyed it.

| Time | Sent | What happened |
|---|---|---|
| 15:43:20 | 97 MB | Cairn left for another app |
| 15:43:26 | | iOS: "does NOT allow BG activity, canceling all active downloads"; three parts cancelled |
| 15:43:46 | 184 MB | Cairn in front again; it goes on without a tap |
| 15:43:55 | 281 MB | Cairn closed; iOS finishes three parts and keeps them, and starts nothing |
| 15:44:07 | 376 MB | Cairn opened; it goes on, and the three parts are handed over |
| 15:44:58 | 1,056 MB | installed, with the right SHA-256 |

Only the three cancelled parts were fetched twice.

Repeated after Cairn stopped asking in the background (17:50:56 to 17:52:33): the same three cancellations, no tap needed, 1,047 MB sent, the right SHA-256.

**Ask on the downloaded model** was run outside the app, because stock MLX can't start in a simulator ([0016](0016-mlx-backend.md)). The files Cairn had installed were copied out, widened to `float32` and run with the patched MLX in `playground/mlx-simulator-cpu`, Release, on the Mac's CPU. Two of the sample questions (`CAIRN_EVAL_CASES=1-2`), 20:45 to 21:07: both got full marks for the answer and the citation. The second answer also had a raw note id in its text. Apple's contextual embedder couldn't be loaded in that run, so it says nothing about search. The app itself has not answered with a downloaded model; that needs an iPhone.

## Signing for an iPhone

Not settled. A build for a generic iPhone with the owner's team stopped before the app group was looked at, because Xcode on this Mac has no Apple account:

```
error: No Accounts: Add a new account in Accounts settings. (in target 'WeightsDownloader' from project 'Cairn')
error: No profiles for 'dev.anhvule.Cairn.WeightsDownloader' were found: Xcode couldn't find any iOS App Development provisioning profiles matching 'dev.anhvule.Cairn.WeightsDownloader'.
```

The same two errors appear for `Cairn`. If the team can't sign the app group, the fallback is a background `URLSession`, which needs neither the group nor the extension.

## Still to do on an iPhone

Sign in to Xcode (Settings, Accounts), unlock the phone, and use Wi-Fi. This installs Cairn over the existing copy and keeps its notes; the test itself uses a memory-only store. If the 4-bit model is already installed, the test leaves it alone and stops.

```sh
TEST_RUNNER_CAIRN_REAL_DOWNLOAD=1 TEST_RUNNER_CAIRN_KEEP_MODEL=1 xcodebuild test \
  -project app/Cairn.xcodeproj -scheme Cairn -destination 'platform=iOS,id=<phone id>' \
  -derivedDataPath build/dd DEVELOPMENT_TEAM=<team id> -allowProvisioningUpdates \
  -only-testing:CairnUITests/ModelWeightsUITests/testRealDownload
```

Then ask a question with the backend set to MLX, and delete the model in Advanced. Leave out `TEST_RUNNER_CAIRN_KEEP_MODEL=1` to have the test delete it.

## Related

- [#19](https://github.com/anhvule/cairn/issues/19), [#16](https://github.com/anhvule/cairn/issues/16)
- [Note content stays on the device](../privacy-on-device.md)
