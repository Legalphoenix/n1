import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    struct IdentifiableError: Identifiable {
        let id = UUID()
        let message: String
    }

    struct BackupPrompt: Identifiable {
        let id = UUID()
        let url: URL
    }

    struct Telemetry {
        var totalRequests: Int = 0
        var fallbackRequests: Int = 0
        var missingStruggleRejections: Int = 0
        var submittedBatches: Int = 0
        var flaggedTokens: Int = 0

        var rejectionRate: Double {
            guard totalRequests > 0 else { return 0 }
            return Double(fallbackRequests) / Double(totalRequests)
        }

        var missingStruggleRate: Double {
            guard totalRequests > 0 else { return 0 }
            return Double(missingStruggleRejections) / Double(totalRequests)
        }

        var averageFlaggedTokensPerBatch: Double {
            guard submittedBatches > 0 else { return 0 }
            return Double(flaggedTokens) / Double(submittedBatches)
        }
    }

    enum BatchQualityIssue: LocalizedError {
        case tooManyStruggleWordRepeats(sentence: String)
        case missingQuestion
        case missingNegative
        case missingAffirmative

        var errorDescription: String? {
            switch self {
            case .tooManyStruggleWordRepeats(let sentence):
                return "Sentence uses the struggle word more than twice: \(sentence)"
            case .missingQuestion:
                return "Batch is missing a question."
            case .missingNegative:
                return "Batch is missing a negative sentence."
            case .missingAffirmative:
                return "Batch is missing an affirmative sentence."
            }
        }
    }

    struct ImportSummary {
        let inserted: Int
        let duplicates: Int
        let total: Int
        let batch: ImportBatchRecord?
    }

    @Published var words: [WordState]
    @Published var userConfig: UserConfig
    @Published var session: SessionState?
    @Published var activeBatch: PracticeBatch?
    @Published var isGeneratingBatch = false
    @Published var practiceAllSentencesRated = false
    @Published var practiceNotice: String?
    @Published var lastGenerationDebugSummary: String?
    @Published var backupPrompt: BackupPrompt?
    @Published var telemetry = Telemetry()
    @Published var lastError: IdentifiableError?
    @Published var importBatches: [ImportBatchRecord]
    @Published var apiKey: String {
        didSet {
            if apiKey.isEmpty {
                KeychainService.remove(Self.apiKeyStorageKey)
            } else {
                KeychainService.set(apiKey, for: Self.apiKeyStorageKey)
            }
        }
    }

    private let store: WordStore
    private static let fallbackTemplatesByLanguage: [String: (standard: [String], simple: [String])] = [
        "sv": (
            [
                "Jag använder {WORD} när jag pratar med kollegor.",
                "Behöver du {WORD} idag?",
                "Vi glömmer inte {WORD} längre.",
                "Vi diskuterar {WORD} över eftermiddagsfikat.",
                "Kan du förklara {WORD} för mig?",
                "Barnen tränar på {WORD} efter skolan."
            ],
            [
                "Jag säger {WORD} nu.",
                "Du behöver {WORD} idag.",
                "Vi glömmer inte {WORD} idag.",
                "Vi använder {WORD} hemma.",
                "Han frågar om {WORD}.",
                "Alla repeterar {WORD} nu."
            ]
        )
    ]
    private let openAIServiceFactory: ((@escaping () -> String?) -> SentenceGenerating)
    private var consecutiveReviewSelections = 0

    static let apiKeyStorageKey = "OpenAI.APIKey"

    init(
        store: WordStore = .shared,
        openAIServiceFactory: ((@escaping () -> String?) -> SentenceGenerating)? = nil
    ) {
        self.store = store
        self.openAIServiceFactory = openAIServiceFactory ?? { provider in
            OpenAIService(apiKeyProvider: provider)
        }
        let stored = store.load()
        self.words = stored.words
        self.userConfig = stored.config
        self.importBatches = stored.importBatches
        self.session = nil
        self.activeBatch = nil
        self.lastGenerationDebugSummary = nil

        if let keychainValue = KeychainService.string(for: Self.apiKeyStorageKey) {
            self.apiKey = keychainValue
        } else if let legacy = UserDefaults.standard.string(forKey: Self.apiKeyStorageKey), !legacy.isEmpty {
            KeychainService.set(legacy, for: Self.apiKeyStorageKey)
            UserDefaults.standard.removeObject(forKey: Self.apiKeyStorageKey)
            self.apiKey = legacy
        } else {
            self.apiKey = ""
        }

        backfillLegacyImportIfNeeded()

        if store.lastLoadError != nil, let backupURL = store.latestBackupURL() {
            backupPrompt = BackupPrompt(url: backupURL)
        }
    }

    // MARK: - Computed helpers

    var queuedWords: [WordState] {
        words.filter { $0.status == .queued }.sorted { $0.term < $1.term }
    }

    var struggleWords: [WordState] {
        words.filter { $0.status == .struggle }.sorted { ($0.lastSeen ?? .distantPast) < ($1.lastSeen ?? .distantPast) }
    }

    var knownWords: [WordState] {
        words.filter { $0.status == .known }.sorted { ($0.lastSeen ?? .distantPast) > ($1.lastSeen ?? .distantPast) }
    }

    var dueReviewWords: [WordState] {
        words
            .filter { $0.status != .queued && $0.isDueForReview }
            .sorted { $0.nextReviewDate < $1.nextReviewDate }
    }

    var dueReviewCount: Int {
        dueReviewWords.count
    }

    var allKnownTokens: [String] {
        let tokens = knownWords.flatMap { $0.allSurfaceForms }
        return Array(Set(tokens + userConfig.scaffoldWords))
    }

    // MARK: - Word management

    func importTSV(from url: URL) async -> Result<ImportSummary, Error> {
        do {
            let content = try String(contentsOf: url)
            let lines = content.components(separatedBy: .newlines)
            var inserted = 0
            var duplicates = 0
            var updatedWords = words
            let batchID = UUID()

            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                let parts = trimmed.components(separatedBy: "\t")
                let term = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !term.isEmpty else { continue }
                let translation = parts.dropFirst().joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)

                if let index = updatedWords.firstIndex(where: { $0.term.caseInsensitiveCompare(term) == .orderedSame }) {
                    var existing = updatedWords[index]
                    if existing.translation?.isEmpty ?? true {
                        existing.translation = translation.isEmpty ? nil : translation
                        updatedWords[index] = existing
                    }
                    duplicates += 1
                } else {
                    var state = WordState(term: term, translation: translation.isEmpty ? nil : translation)
                    state.importBatchID = batchID
                    updatedWords.append(state)
                    inserted += 1
                }
            }

            words = updatedWords
            var batchRecord: ImportBatchRecord?
            if inserted > 0 {
                batchRecord = ImportBatchRecord(id: batchID, filename: url.lastPathComponent, wordCount: inserted)
                importBatches.append(batchRecord!)
            }

            persistState()

            return .success(.init(inserted: inserted, duplicates: duplicates, total: inserted + duplicates, batch: batchRecord))
        } catch {
            return .failure(error)
        }
    }

    func markWord(_ word: WordState, knows: Bool) {
        guard let index = words.firstIndex(where: { $0.id == word.id }) else { return }
        var updated = words[index]
        updated.status = knows ? .known : .struggle
        updated.correctInARow = knows ? userConfig.promotionThreshold : 0
        updated.totalAttempts = knows ? max(updated.totalAttempts, userConfig.promotionThreshold) : updated.totalAttempts
        updated.lastSeen = Date()
        words[index] = updated
        persistState()
    }

    func resetWord(_ word: WordState) {
        guard let index = words.firstIndex(where: { $0.id == word.id }) else { return }
        var updated = words[index]
        updated.status = .queued
        updated.correctInARow = 0
        updated.totalAttempts = 0
        updated.lastSeen = nil
        updated.history = []
        words[index] = updated
        persistState()
    }

    func deleteWords(at offsets: IndexSet, in status: WordStatus) {
        let filtered = words.enumerated().filter { status == .queued ? $0.element.status == .queued : status == .struggle ? $0.element.status == .struggle : $0.element.status == .known }
        let idsToRemove = offsets.compactMap { filtered[$0].element.id }
        words.removeAll { idsToRemove.contains($0.id) }
        persistState()
    }

    func deleteImport(batchID: UUID) {
        words.removeAll { $0.importBatchID == batchID }
        importBatches.removeAll { $0.id == batchID }

        if let currentID = session?.currentTargetID, !words.contains(where: { $0.id == currentID }) {
            session?.currentTargetID = nil
            activeBatch = nil
        }

        persistState()
    }

    // MARK: - Practice flow

    func startPracticeSession() {
        if session == nil {
            session = SessionState()
        }
    }

    func endPracticeSession() {
        session = nil
        activeBatch = nil
        consecutiveReviewSelections = 0
    }

    func restoreBackup() {
        guard let prompt = backupPrompt else { return }
        do {
            let restored = try store.restore(from: prompt.url)
            words = restored.words
            userConfig = restored.config
            importBatches = restored.importBatches
            persistState()
            backupPrompt = nil
        } catch {
            lastError = IdentifiableError(message: "Could not restore backup: \(error.localizedDescription)")
        }
    }

    func dismissBackupPrompt() {
        backupPrompt = nil
    }

    var canTriggerPracticePrimaryAction: Bool {
        if isGeneratingBatch { return false }
        if activeBatch != nil {
            return practiceAllSentencesRated
        }
        return true
    }

    func requestNextBatch() {
        guard !isGeneratingBatch else { return }
        if activeBatch != nil {
            practiceNotice = "Finish rating the current batch before starting a new one."
            return
        }
        practiceNotice = nil
        practiceAllSentencesRated = false

        guard !words.isEmpty else {
            lastError = IdentifiableError(message: "No words available. Please import and classify first.")
            return
        }

        startPracticeSession()

        var workingSession = session ?? SessionState()
        guard let target = selectTargetWord(for: &workingSession) else {
            lastError = IdentifiableError(message: "No target words found. Consider importing or resetting words.")
            return
        }
        session = workingSession

        let simplifyFlag = shouldSimplify(word: target)
        let struggleForms = target.allSurfaceForms
        var knownTokens = Set(allKnownTokens + struggleForms)
        knownTokens.insert(target.term)
        let otherStruggleTerms = Array(Set(otherStruggleWords(excluding: target.id)))
        let config = userConfig
        let generator = openAIServiceFactory { [weak self] in self?.apiKey }

        isGeneratingBatch = true
        telemetry.totalRequests += 1

        Task { [weak self] in
            var generationResult: OpenAIService.GenerationResult?
            do {
                let generation = try await generator.generateBatch(
                    knownWords: Array(knownTokens),
                    struggleWord: target.term,
                    struggleForms: struggleForms,
                    otherStruggleWords: otherStruggleTerms,
                    config: config,
                    simplify: simplifyFlag
                )
                generationResult = generation
                let sentences = generation.sentences

                let validator = BatchValidator(
                    knownWords: knownTokens,
                    struggleWord: target.term,
                    struggleForms: struggleForms,
                    otherStruggleWords: otherStruggleTerms,
                    languageCode: config.languageCode
                )
                let validation = try validator.analyze(sentences: sentences)
                try ensureQuality(for: validation.analyses)

                let practiceSentences = validation.analyses.map { analysis in
                    PracticeSentence(
                        text: analysis.sentence,
                        fragments: analysis.fragments,
                        struggleCount: analysis.struggleCount,
                        otherStruggleCount: analysis.otherStruggleCount
                    )
                }

                let batch = PracticeBatch(
                    struggleWord: target,
                    sentences: practiceSentences,
                    simplify: simplifyFlag
                )

                await MainActor.run {
                    self?.session?.lastBatchID = batch.id
                    self?.session?.updatedAt = Date()
                    self?.activeBatch = batch
                    self?.isGeneratingBatch = false
                    self?.practiceNotice = nil
                    self?.practiceAllSentencesRated = false
                    self?.lastGenerationDebugSummary = generation.debugSummary
                }
            } catch {
                await self?.handleGenerationFailure(
                    error: error,
                    generationResult: generationResult,
                    target: target,
                    knownTokens: knownTokens,
                    otherStruggleWords: otherStruggleTerms,
                    struggleForms: struggleForms,
                    simplify: simplifyFlag,
                    config: config
                )
            }
        }
    }

    func submitBatch(results: [PracticeResult]) {
        guard var session, let batch = activeBatch else { return }
        guard results.count == batch.sentences.count else {
            lastError = IdentifiableError(message: "Please rate every sentence before submitting.")
            return
        }

        guard let index = words.firstIndex(where: { $0.id == batch.struggleWord.id }) else { return }
        var word = words[index]
        word.totalAttempts += 1
        word.lastSeen = Date()
        word.history.append(BatchHistoryEntry(batchID: batch.id, results: results))

        if results.contains(.wrong) {
            word.correctInARow = 0
            word.status = .struggle
        } else {
            word.correctInARow += 1
            if word.correctInARow >= userConfig.promotionThreshold {
                word.status = .known
            } else {
                word.status = .struggle
            }
        }

        words[index] = word
        activeBatch = nil
        session.currentTargetID = nil
        self.session = session
        practiceAllSentencesRated = false
        practiceNotice = nil
        persistState()
        telemetry.submittedBatches += 1

        maybeRecycleKnownWord()

        requestNextBatch()
    }

    func registerUnknownToken(_ token: SentenceToken) {
        let normalized = BatchValidator.normalize(token.raw)

        if let index = words.firstIndex(where: { wordMatchesNormalized($0, normalized: normalized) }) {
            var word = words[index]
            let wasStruggle = word.status == .struggle
            word.status = .struggle
            word.correctInARow = 0
            word.addSurfaceForm(token.raw)
            word.lastSeen = nil
            words[index] = word
            if !wasStruggle {
                session?.currentTargetID = nil
            }
        } else {
            var newWord = WordState(term: token.raw, translation: nil, status: .struggle)
            newWord.addSurfaceForm(token.raw)
            words.append(newWord)
            session?.currentTargetID = nil
        }

        persistState()
        telemetry.flaggedTokens += 1
    }

    func isTokenAlreadyStruggle(_ token: SentenceToken) -> Bool {
        let normalized = BatchValidator.normalize(token.raw)
        return words.contains { wordMatchesNormalized($0, normalized: normalized) && $0.status == .struggle }
    }

    func suggestedParentWord(for token: SentenceToken) -> WordState? {
        let normalized = BatchValidator.normalize(token.raw)
        return words.first { wordMatchesNormalized($0, normalized: normalized) }
    }

    // MARK: - Helpers

    private func selectTargetWord(for session: inout SessionState) -> WordState? {
        if let currentID = session.currentTargetID,
           let current = words.first(where: { $0.id == currentID }) {
            return current
        }

        let dueWords = dueReviewWords
        if dueWords.isEmpty {
            consecutiveReviewSelections = 0
        }

        let struggles = struggleWords
        let hasNonReviewCandidate = !struggles.isEmpty || words.contains { $0.status == .queued }

        if let dueWord = dueWords.first,
           shouldServeReview(hasNonReviewCandidate: hasNonReviewCandidate) {
            consecutiveReviewSelections += 1
            session.currentTargetID = dueWord.id
            return dueWord
        }

        consecutiveReviewSelections = 0

        if let existingStruggle = struggles.first {
            session.currentTargetID = existingStruggle.id
            return existingStruggle
        }

        if let nextQueuedIndex = words.firstIndex(where: { $0.status == .queued }) {
            var word = words[nextQueuedIndex]
            word.status = .struggle
            words[nextQueuedIndex] = word
            persistState()
            session.currentTargetID = word.id
            return word
        }

        if let randomKnown = knownWords.first {
            session.currentTargetID = randomKnown.id
            return randomKnown
        }

        return words.first
    }

    private func shouldServeReview(hasNonReviewCandidate: Bool) -> Bool {
        if !hasNonReviewCandidate {
            return true
        }
        return consecutiveReviewSelections < 2
    }

    private func shouldSimplify(word: WordState) -> Bool {
        guard word.totalAttempts > 0 else { return false }
        return word.totalAttempts % max(userConfig.maxAttemptsBeforeSimplify, 1) == 0
    }

    private func maybeRecycleKnownWord() {
        guard Double.random(in: 0...1) <= userConfig.recycleRatio else { return }
        guard let recycleCandidateIndex = knownWords.indices.randomElement() else { return }
        let candidate = knownWords[recycleCandidateIndex]
        guard let index = words.firstIndex(where: { $0.id == candidate.id }) else { return }
        var word = words[index]
        word.status = .struggle
        word.correctInARow = 0
        words[index] = word
        persistState()
    }

    private func handleGenerationFailure(
        error: Error,
        generationResult: OpenAIService.GenerationResult?,
        target: WordState,
        knownTokens: Set<String>,
        otherStruggleWords: [String],
        struggleForms: [String],
        simplify: Bool,
        config: UserConfig
    ) async {
        if case OpenAIService.ServiceError.missingAPIKey = error {
            await MainActor.run {
                self.isGeneratingBatch = false
                self.practiceNotice = "Add your OpenAI API key in Settings to generate new sentences."
                self.lastError = IdentifiableError(message: error.localizedDescription)
            }
            return
        }

        await MainActor.run {
            self.telemetry.fallbackRequests += 1
            if let validationError = error as? BatchValidationError, case .missingStruggleWord = validationError {
                self.telemetry.missingStruggleRejections += 1
            }
            self.isGeneratingBatch = false
        }

        let fallbackSentences = fallbackSentences(for: target.term, count: config.nSentencesPerWord, simplify: simplify, languageCode: config.languageCode)
        let validator = BatchValidator(
            knownWords: knownTokens,
            struggleWord: target.term,
            struggleForms: struggleForms,
            otherStruggleWords: otherStruggleWords,
            languageCode: config.languageCode
        )

        do {
            let validation = try validator.analyze(sentences: fallbackSentences)
            let practiceSentences = validation.analyses.map { analysis in
                PracticeSentence(
                    text: analysis.sentence,
                    fragments: analysis.fragments,
                    struggleCount: analysis.struggleCount,
                    otherStruggleCount: analysis.otherStruggleCount
                )
            }

            let batch = PracticeBatch(
                struggleWord: target,
                sentences: practiceSentences,
                simplify: simplify
            )

            let debugSummary = [
                "Fallback batch used because generation failed with: \(error.localizedDescription)",
                generationResult?.debugSummary
            ]
            .compactMap { $0 }
            .joined(separator: "\n\n")

            await MainActor.run {
                self.session?.lastBatchID = batch.id
                self.session?.updatedAt = Date()
                self.activeBatch = batch
            self.practiceNotice = "We couldn't generate a new batch from the model, so you're seeing a fallback batch."
                self.practiceAllSentencesRated = false
                self.lastGenerationDebugSummary = debugSummary.isEmpty ? generationResult?.debugSummary : debugSummary
            }
        } catch {
            await MainActor.run {
                var message = error.localizedDescription
                if let debug = generationResult?.debugSummary {
                    message += "\n\n" + debug
                }
                self.lastError = IdentifiableError(message: message)
                self.practiceNotice = "We couldn't build a fallback batch. Please try again."
            }
        }
    }

    private func fallbackSentences(for word: String, count: Int, simplify: Bool, languageCode: String) -> [String] {
        let canonical = languageCode.split(separator: "-").first.map(String.init) ?? languageCode
        let templates = Self.fallbackTemplatesByLanguage[canonical.lowercased()] ?? (
            [
                "I use {WORD} when I talk with colleagues.",
                "Do you need {WORD} today?",
                "We won't forget {WORD} anymore.",
                "We discuss {WORD} during the afternoon break.",
                "Can you explain {WORD} to me?",
                "The kids practice {WORD} after school."
            ],
            [
                "I say {WORD} now.",
                "You need {WORD} today.",
                "We don't forget {WORD} today.",
                "We use {WORD} at home.",
                "He asks about {WORD}.",
                "Everyone repeats {WORD} now."
            ]
        )

        let pool = simplify ? templates.simple : templates.standard
        guard !pool.isEmpty else { return ["I use \(word) today."] }
        let clampedCount = max(1, count)
        return (0..<clampedCount).map { index in
            let template = pool[index % pool.count]
            return template.replacingOccurrences(of: "{WORD}", with: word)
        }
    }

    private func ensureQuality(for analyses: [BatchValidator.SentenceAnalysis]) throws {
        if let overuse = analyses.first(where: { $0.struggleCount > 2 }) {
            throw BatchQualityIssue.tooManyStruggleWordRepeats(sentence: overuse.sentence)
        }

        let questionCount = analyses.filter { isQuestion(sentence: $0.sentence) }.count
        let negativeCount = analyses.filter { isNegative(sentence: $0.sentence) }.count
        let affirmativeCount = analyses.filter { !isQuestion(sentence: $0.sentence) && !isNegative(sentence: $0.sentence) }.count

        if questionCount == 0 { throw BatchQualityIssue.missingQuestion }
        if negativeCount == 0 { throw BatchQualityIssue.missingNegative }
        if affirmativeCount == 0 { throw BatchQualityIssue.missingAffirmative }
    }

    private func isQuestion(sentence: String) -> Bool {
        sentence.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }

    private func isNegative(sentence: String) -> Bool {
        let negativeTokens: Set<String> = ["inte", "inget", "ingen", "inga", "aldrig", "ingenting", "utan"]
        let lowercased = sentence.lowercased()
        let components = lowercased.components(separatedBy: CharacterSet.alphanumerics.inverted)
        return components.contains { negativeTokens.contains($0) }
    }

    func updateConfig(_ changes: (inout UserConfig) -> Void) {
        changes(&userConfig)
        persistState()
    }

    private func otherStruggleWords(excluding wordID: UUID?) -> [String] {
        let forms = words
            .filter { $0.status == .struggle && $0.id != wordID }
            .flatMap { $0.allSurfaceForms }
        return Array(Set(forms)).sorted().prefix(48).map { String($0) }
    }

    private func wordMatchesNormalized(_ word: WordState, normalized: String) -> Bool {
        let primary = BatchValidator.normalize(word.term)
        if primary == normalized { return true }
        return word.additionalForms.contains { BatchValidator.normalize($0) == normalized }
    }

    private func persistState() {
        store.save(words: words, config: userConfig, importBatches: importBatches)
    }

    private func backfillLegacyImportIfNeeded() {
        let wordsNeedBatch = words.contains { $0.importBatchID == nil }
        guard wordsNeedBatch else { return }

        let legacyID = UUID()
        var assignedCount = 0
        for index in words.indices {
            if words[index].importBatchID == nil {
                words[index].importBatchID = legacyID
                assignedCount += 1
            }
        }

        let record = ImportBatchRecord(id: legacyID, filename: "Legacy import", wordCount: assignedCount)
        importBatches.append(record)

        persistState()
    }
}
