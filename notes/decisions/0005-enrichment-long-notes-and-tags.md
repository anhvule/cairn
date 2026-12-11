# 0005: How Enrichment handles long notes and near-duplicate tags

**Date:** 2026-12-11 · **Status:** accepted

## Context
Enrichment ([#5](https://github.com/anhvule/cairn/issues/5)) must work for a note longer than the context window without cutting its summary short, and must not create "budget" next to "budgets".

## Options
For long notes: trim the note to fit; refuse it; or summarize it in parts and enrich from the parts.
For tags: rely on the prompt alone; or also match the model's suggestions against existing tags in code.

## Decision
- **Long notes are summarized in parts.** The text gets half the context window. A larger note is split at paragraph, line, sentence or word boundaries, each part is summarized, and the title, tags and summary come from those summaries.
- **No partial results.** If the model reports an overflow, the part size is halved and the note starts again. Below 8 tokens, after four rounds of summarizing summaries, or when a round does not shorten the text, the note is marked failed.
- **Tags are matched twice.** The prompt offers existing tags (most used first, up to a sixteenth of the window), and code then maps a suggestion that differs only by case, spacing, hyphens or an English plural to the existing tag. Accents count, because they change the word in languages such as Vietnamese.

## Consequences
- A long note costs several model calls, and a title made from summaries can miss a detail.
- Plural matching is a rule of thumb for English. It can merge two different words that look like singular and plural.
- The week-2 evals ([#6](https://github.com/anhvule/cairn/issues/6)) are where the quality of both gets measured.
