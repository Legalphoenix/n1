# N+1 Language Tutor – Architecture Overview

## Goals
- Provide a macOS SwiftUI app for personal vocabulary practice using an N+1 (i+1) scaffolding approach.
- Support TSV bulk import (`target\ttranslation`) and fast known/unknown classification.
- Generate practice batches with OpenAI, respecting known vs struggle word constraints.
- Persist user progress locally; keep configuration controllable inside the UI.

## Layers
1. **Presentation (SwiftUI)**
   - `ContentView` hosts a tab-based shell: Upload & Review, Classify, Practice, Settings, and Stats.
   - `ClassificationView` displays queued words with Yes/No knowledge buttons.
   - `PracticeView` orchestrates batch requests, shows struggle word, collects per-sentence verdicts, and updates state.
   - `StatsView` surfaces per-word attempts, streaks, and list counts.

2. **State Management**
   - `AppViewModel` (`ObservableObject`) keeps the canonical list of `WordState` objects, active session, and user configuration.
   - `SessionController` encapsulates practice-session lifecycle (target selection, promotion/demotion, recycling).

3. **Persistence**
   - `WordStore` encodes/decodes all `WordState` records and `UserConfig` into JSON stored under `Application Support/NPlusOneTutor/data.json`.
   - Lightweight migration ensures missing fields receive defaults.

4. **Services**
   - `OpenAIService` wraps HTTPS calls to OpenAI’s Responses API. It accepts the struggle word, known words, and user config to build prompts.
   - `BatchValidator` checks returned sentences obey constraints (contains struggle word, uses allowed tokens, valid JSON) before exposing them to the UI.

## Key Data Structures
- `WordStatus: queued | struggle | known`
- `WordState`: captures translation, counters, timestamps, and history of results.
- `PracticeBatch`: identified by `UUID`, holds generated sentences, simplify flag, and meta.
- `SessionState`: tracks current target, active batch, and flags for simplify / recycle.

## Flow Summary
1. **Upload**: user imports TSV → `WordStore` normalises entries, avoiding duplicates.
2. **Classification**: `ClassificationView` pops from `queued`, marks `known` immediately, or keeps as `queued`.
3. **Practice**: Once session starts, `SessionController` selects next target (prioritising `struggle`, otherwise `queued` → `struggle`).
4. **Generation**: `OpenAIService` builds deterministic prompt incorporating simplify hints and fallback scaffolding words; loops on validator failures.
5. **Evaluation**: User marks each sentence. Controller updates counters, handles promotion to `known` or resets streaks.
6. **Recycling**: Configurable ratio triggers known-word spot checks; demote on failure.

## Extensibility Notes
- Additional LLM providers can implement the `LanguageModelClient` protocol.
- Stats tab can evolve into SRS scheduling without touching UI strongly thanks to `SessionController` abstraction.
- Localization strings are kept in `Localizable.strings` for future multi-language support.

