# NPlusOneTutor

A macOS SwiftUI app that helps you practice vocabulary with an N+1 (i+1) scaffolding approach. Import your own TSV lists, quickly classify what you already know, and use OpenAI to generate tightly constrained example sentences that expose only one struggle word at a time.

## Features
- Drag-and-drop TSV importer (`target<TAB>translation`) with duplicate handling.
- Import history lets you purge entire batches when needed.
- Rapid yes/no classification to move words into Known vs Struggle buckets.
- Practice loop that selects the next struggle word, calls OpenAI for fresh contexts, and promotes words after consecutive successes.
- Inline word discovery: tap an unfamiliar token in a sentence to add it to your struggle list on the spot.
- Spaced repetition cues (streak, attempts, next review) keep you aligned with long-term retention.
- Simplify mode that automatically triggers after repeated misses to keep difficulty manageable.
- Lightweight recycling of known words to catch regressions.
- Local persistence of all progress and settings.

## Requirements
- macOS 13+
- Xcode 15 or later (open `Package.swift` to build the SwiftUI app)
- An OpenAI API key with access to `gpt-5-2025-08-07` (or adjust the model in `OpenAIService`)

## Running
1. Open `Package.swift` in Xcode. Xcode will treat the Swift Package as a project.
2. Select the `NPlusOneTutor` scheme and run.
3. Paste your OpenAI API key in **Settings → OpenAI**.
4. Import your vocabulary TSV via the **Upload** tab and classify any unknowns.
5. Head to **Practice** to start generating batches.

If the first OpenAI call fails, check that the API key is correct and that your known word list (including scaffold words) covers the necessary function words.

## Architecture Highlights
- `AppViewModel` orchestrates data flow, persistence, and session logic.
- `WordStore` writes all state into `~/Library/Application Support/NPlusOneTutor/appstate.json`.
- `OpenAIService` builds deterministic prompts and parses JSON results.
- `BatchValidator` enforces the i+1 constraint before the UI sees the sentences.

## Testing
`BatchValidatorTests` covers the validation rules. Run via `swift test` or the test navigator in Xcode.

## Sample Data
A small TSV lives in `Resources/sample_vocabulary.tsv` for quick smoke testing.

## Roadmap Ideas
- Keychain storage for the API key.
- Enhanced stats with spaced repetition scheduling for known words.
- Multi-language UI localization and right-to-left layout improvements.
