# 0020: How accessibility is checked

**Date:** 2026-12-31 · **Status:** accepted

## Context
[#20](https://github.com/anhvule/cairn/issues/20) asks for VoiceOver labels, answers that aren't read out word by word, and every screen at the largest text sizes. These had been claimed without a test.

## Decision
- `AccessibilityAuditTests` runs Apple's audit on every screen. `LargeTextTests` opens every screen at the largest accessibility size, scrolls to each control, and runs the audit's clipping and Dynamic Type checks there.
- UI tests use a memory-only store, made-up notes and a scripted model (`DebugFixtures`, debug builds only), so they never open the owner's notes. The record screen shows a silent recording instead of opening the microphone.
- `AskSession` moved into CairnCore, so a unit test can count announcements. It announces once per question: "Answer ready" and the whole answer, or the error. While the answer streams, its label is "Answer is being generated."
- The announcement and the label leave out the `[note-id: …]` markers the model is told to write, which would be read out character by character. The text on screen still shows them.
- In light mode, grey, blue and red text is darker than the system's, which is under 4.5:1 on a list background (`ReadableColors`).
- The screenshots showed faults the audit did not report: "Play", the date and the status broke mid-word, and the chosen model was cut to "MLX…odel". Those rows now stack in large text, and the pickers open a list. Ask puts the keyboard away, because it covered the answer. So look at the screenshots, not only at the test result: set `TEST_RUNNER_CAIRN_SCREENSHOTS` to a folder to save them.

## What the audit is told to ignore
Each of these was checked by hand.

| Finding | Why |
|---|---|
| Clipping and Dynamic Type at the standard size | Only a prediction there, and wrong about rows that larger text pushes off the screen. Both are checked at the largest size instead. |
| Contrast of Cancel on the record screen | Measured in a screenshot: 6.1:1. |
| Dynamic Type of Cancel on the record screen | iOS keeps navigation bar buttons one size. |
| Clipping of "Record a voice note", "Import audio" and the transcription status | They wrap under their icon. Screenshots at the largest size show every line whole. |
| One clipped text on Advanced at the largest size, with no element named | The screenshots show every text whole. |
| Size of the clear button in the search field | It is UIKit's own. |

The photo picker and the document camera are Apple's screens, in other processes, and the audit can't open them. The buttons that lead to them are checked.

## Consequences
- Everything ran in the simulator, in light mode. Dark mode was not audited. Nobody has yet listened to Cairn with VoiceOver on a phone.
- A new screen needs a case in `CairnScreen` and a test in both classes.
