# Agent Playbook

This document captures the operating plan for future development work on NPlusOneTutor. It summarises the product vision, guiding principles, and detailed backlog that agents must follow when making changes.

## Product Vision

**Identity:** “Your calm, native-feeling Swedish sentence coach”

- **Primary Persona – Sofia (A1→B1 adult learner):** Busy professional in Sweden, 15–25 minutes per day, values streaks, clarity, and personalised vocabulary.
- **Secondary Persona – Erik (returning learner):** Has baseline vocabulary, wants to resurface forgotten words, cares about review dates and quick control.

### Longitudinal Experience

- **Week 1:** Import words, daily “Review → Practice” loop. Finite queue with “Due now / Up next”. Sentences are crisp, left-to-right, struggle tokens tappable. Ends with win and guidance for tomorrow.
- **Weeks 2–4:** Generator trusted for natural Swedish including the target struggle word. Variety (affirmative/question/negative) without stiffness. Spaced repetition intervals expand with simple upcoming calendar.
- **Months 2–3:** Habit loop remains: review due words, focus on a single struggle word, see progress metrics such as streaks, promotions, likely tomorrow reviews. Flow resilient against API hiccups. Data stored locally in `Application Support/NPlusOneTutor/appstate.json`.
- **Ongoing:** Mac-native polish with keyboard shortcuts, predictable menus, single “Next batch” entry point. Practice screen is truth: clean, left-to-right, intuitive.

### Experience Principles

1. **One focus at a time.** Single visible target word with clear progress gates.
2. **Native Swedish first.** Generator emphasises fluency; validator enforces correctness and highlights novelty.
3. **Micro-clarity.** Left-to-right chips, attached punctuation, one CTA.
4. **Predictable progress.** Daily summaries and SRS-backed forecasts.
5. **Fast recovery.** Friendly errors and retries; no blocked sessions.

## Upgrade Themes

- Practice screen UX improvements.
- Sentence quality and reliability.
- Chip rendering and token semantics.
- SRS guidance and session structure.
- Persistence, safety, and robustness.
- Telemetry, diagnostics, and automated tests.

## Backlog (Epics & Stories)

Each story references existing modules: `OpenAIService`, `BatchValidator`, `Models`, `WordStore`, `AppViewModel`, and the SwiftUI views.

### Epic A — Practice Screen Clarity & Flow

1. **A1. Single primary CTA and flow guardrails**
   - One “Next batch” button, disabled until every sentence is rated (I understood / Need review).
   - Menu command (⌘R) triggers same action when enabled. Inline notice blocks duplicate batch generation.
2. **A2. Left-to-right sentence rendering**
   - Chips render in reading order with punctuation attached to preceding tokens.
3. **A3. Two-step rating that feels snappy**
   - Cards transition Read → Ready to rate → Result pill, with keyboard Esc back to read.
4. **A4. Daily header (“Due now / Up next / Streak”)**
   - Header shows Attempts today, Streak, Next review date, Due now count, upcoming 3 targets, overdue badges.
5. **A5. Translation reveal control**
   - Toggle reveals only the target word’s translation; session-persistent state.

### Epic B — Sentence Generation Quality & Resilience

1. **B1. Prompt refinements for naturalness and variety**
   - Enhance `OpenAIService.systemPrompt()` with topic seeds and Swedish examples while retaining struggle word enforcement and simplify mode.
2. **B2. Stricter output parsing with friendly fallback**
   - Auto-retry once on malformed responses; fallback to local template sentences if retries fail. Surface failures via banner and log request/response JSON in `GenerationResult.debugSummary`.
3. **B3. Controlled “other struggle words” use**
   - Allow up to one extra struggle word per sentence; display soft warning when exceeded instead of rejecting batch.
4. **B4. Batch quality heuristics before display**
   - Ensure inclusion of struggle word, limit to ≤2 uses, enforce batch-level variety (affirmative/question/negative).

### Epic C — Tokenisation & Chip Rendering Polish

1. **C1. Merge punctuation fragments**
   - Add `BatchValidator.postprocessFragments()` to merge punctuation with prior tokens.
2. **C2. Visual roles**
   - Struggle/known/novel colours consistent; tooltips for long tokens.
3. **C3. Tap-to-flag exact forms**
   - Tapping novel tokens prompts adding surface forms via `WordState.addSurfaceForm` or creating new struggle entries.

### Epic D — SRS Guidance & Session Structure

1. **D1. Daily “Review then Practice” gate**
   - On entering Practice, process due reviews first; automatically start new batch after.
2. **D2. Overdue warnings & forecast**
   - Overdue chips plus forecast of words likely due tomorrow (~36h).
3. **D3. Streak updates & demotion/promotion**
   - Reflect promotion threshold (default 3) with UI explanation for status changes.

### Epic E — Persistence, Safety, and Robustness

1. **E1. Autosave on material change**
   - Save after batch completion, rating, and imports/classification edits.
2. **E2. Corruption-safe load & backups**
   - Create timestamped backups; prompt to restore when load fails.
3. **E3. Import batch record surfacing**
   - Display `ImportBatchRecord` summaries and filters in Classify/Stats views.

### Epic F — Error Handling & Retries

1. **F1. Clear, non-blocking errors**
   - Use banners for API issues, provide retry paths through existing `ServiceError` cases.
2. **F2. Diagnostics panel**
   - Settings → Diagnostics shows last generation’s `debugSummary`.

### Epic G — Motivating Stats

1. **G1. Today & last 7 days**
   - Show promotions, new struggles, average attempts per batch, etc., derived from `BatchHistoryEntry`.
2. **G2. Word health**
   - List words by `nextReviewDate` with badges for overdue/healthy.

### Epic H — Tests, Instrumentation, and Build Health

1. **H1. Validator coverage**
   - Unit tests for struggle enforcement, punctuation merging, novel token extraction.
2. **H2. Practice loop integration tests**
   - Simulate end-to-end batch flow ensuring `WordStore.save` and stats update.
3. **H3. Lightweight telemetry**
   - Track local counts: batch rejection %, missing struggle rate, average flagged tokens.

## Implementation Notes

- Expand prompts in `OpenAIService.systemPrompt()`, maintain strict JSON, reuse existing retry rules, and add local fallback sentences.
- Extend `BatchValidator` to postprocess fragments, track extra struggle counts, and enforce sentence variety.
- Preserve SRS progression formula `max(1, Int(pow(1.8, Double(streak))))`; reuse `isDueForReview` for headers and gating.
- Continue persistence to `Application Support/NPlusOneTutor/appstate.json`; add rolling backups and save triggers after material actions.
- Maintain Mac-native interactions, consolidating all batch generation through the single Practice CTA and ⌘R shortcut.

## Release Slices (Suggested order)

1. **Foundation:** A1, A2, C1, F1.
2. **Sentence Quality:** B1, B2, B4.
3. **Guided Flow:** A4, D1, D2, D3.
4. **Chip Actions:** C2, C3.
5. **Persistence & Stats:** E1, E2, G1, G2.
6. **Tests & Telemetry:** H1–H3.

## Definition of Done

- Practice UI: single CTA, Due/Next header, LTR sentences, card flow Read→Rate→Result.
- Validation: every sentence contains the struggle word, includes affirmative/question/negative mix, soft warning on extra struggles.
- Resilience: two failed generations trigger local fallback; session remains completable.
- SRS: promotions/demotions update streaks and `nextReviewDate` per thresholds.
- Persistence: autosave on material change, rolling backups, visible restore path.
- Testing: new validator tests and practice integration test passing.

## Open Questions

- Allow morphological variants of struggle word when surface form recorded?
- Optional topic seed picker per batch for additional variety?

