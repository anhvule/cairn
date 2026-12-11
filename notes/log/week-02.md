# Week 02: enrichment quality evals

**Dates:** 2026-12-11 → _ · **Hours:** _

> Draft written by the agent that built the evals (issue #6). Write "Learned" in your own words (PLAN.md).

## Built
- 20 sample notes with expected titles and tags, scored with the Evaluations framework ([decision 0006](../decisions/0006-enrichment-evals.md)).
- One round of prompt tuning: the note now comes before the existing tags, and the instructions ask for the note's own subject first.

## Learned (in my own words)
- 

## Numbers (measured on the 15 Pro Max)
iOS 27.3, system model, context size 8192, five runs of the 20 notes for each prompt, 2026-12-11. Averages from 0 to 1.

| What | Before | After | How measured |
|---|---|---|---|
| Notes with no unrelated existing tag | 0.13 | 0.94 | `NoStrayTag`, over the notes that were offered existing tags |
| Tags that belong to the note | 0.57 | 0.97 | `TagPrecision` |
| Expected topics covered by a tag | 0.69 | 0.78 | `TagRecall` |
| Existing tags reused as written | 1.00 | 1.00 | `TagReuse` |
| Title mentions the expected words | 0.93 | **0.84** | `TitleWords`: this got worse |
| Title of eight words or fewer | 1.00 | 1.00 | `TitleLength` |
| Notes filed at all | 1.00 | 1.00 | `Produced` |

### Notable failures
Before:
- Existing tags were copied onto unrelated notes. A grocery list got `budget` and `hiring`; a Vietnamese note about children's gifts got `hiring` and `infra`.

After:
- The grocery list is titled "Ingredients for meal preparation" (once in Spanish, "Lista de ingredientes") and still gets `budget` in some runs.
- A pho recipe gets `groceries`, and the offsite note gets `budget` beside `company offsite`.
- The Vietnamese meeting note gets an English title. This happened with both prompts.
- Most notes now get one tag, so a second topic is often missing (dentist, passport, gift).
- The one-on-one title leaves out who it was with.

### What was tried on the phone
Three runs each, before the Vietnamese meeting case was corrected (it accepted an English title), so compare these with each other only.

| Change | Topics covered | Tags that belong | No unrelated tag | Reuse |
|---|---|---|---|---|
| Old prompt (five runs) | 0.71 | 0.57 | 0.16 | 1.00 |
| **Note first, subject before reuse (kept)** | 0.72 | 0.92 | 0.90 | 1.00 |
| Existing tags as a spelling guide | 0.78 | 0.77 | 0.71 | 0.56 |
| Rule on the `tags` guide | 0.50 | 0.42 | 0.00 | 1.00 |
| Summary generated before tags | 0.68 | 0.60 | 0.69 | 0.56 |
| Summary first, and note first | 0.48 | 0.63 | 0.98 | 0.15 |
| Kept change, plus "usually two tags" | 0.68 | 0.61 | 0.29 | 1.00 |

## Numbers (iOS 27.2 simulator, not the phone)
The simulator runs a different model (context size 4096), and the change did **not** clearly help there: no unrelated tag 0.33 (three runs) → 0.41 (one run), topics covered 0.80 → 0.65. Tune against the phone.

## Confused me / open questions
- Asking for two tags brought the copying back. Does the small model fill the second slot from the list?
- The prompt was tuned and scored on the same 20 notes. Do the gains hold on real notes?

## Cut or deferred
- The summary is not scored.
- Screen recording.

## Demo
_Not recorded yet._
