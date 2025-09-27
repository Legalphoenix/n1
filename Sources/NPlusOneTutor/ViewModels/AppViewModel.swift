import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    struct IdentifiableError: Identifiable {
        let id = UUID()
        let message: String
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
    @Published var lastError: IdentifiableError?
    @Published var importBatches: [ImportBatchRecord]
    @Published var apiKey: String {
        didSet {
            UserDefaults.standard.set(apiKey, forKey: Self.apiKeyDefaultsKey)
        }
    }

    private let store: WordStore

    static let apiKeyDefaultsKey = "OpenAI.APIKey"

    init(store: WordStore = .shared) {
        self.store = store
        let stored = store.load()
        self.words = stored.words
        self.userConfig = stored.config
        self.importBatches = stored.importBatches
        self.session = nil
        self.activeBatch = nil
        self.apiKey = UserDefaults.standard.string(forKey: Self.apiKeyDefaultsKey) ?? ""

        backfillLegacyImportIfNeeded()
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
    }

    func requestNextBatch() {
        guard !isGeneratingBatch else { return }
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
        var knownTokens = Set(allKnownTokens + target.allSurfaceForms)
        knownTokens.insert(target.term)
        let otherStruggleTerms = Array(Set(otherStruggleWords(excluding: target.id)))
        let config = userConfig
        let openAI = OpenAIService(apiKeyProvider: { [weak self] in self?.apiKey })

        isGeneratingBatch = true

        Task { [weak self] in
            var generationResult: OpenAIService.GenerationResult?
            do {
                let generation = try await openAI.generateBatch(
                    knownWords: Array(knownTokens),
                    struggleWord: target.term,
                    otherStruggleWords: otherStruggleTerms,
                    config: config,
                    simplify: simplifyFlag
                )
                generationResult = generation
                let sentences = generation.sentences

                let validator = BatchValidator(
                    knownWords: knownTokens,
                    struggleWord: target.term
                )
                let validation = try validator.analyze(sentences: sentences)

                let practiceSentences = validation.analyses.map { analysis in
                    PracticeSentence(text: analysis.sentence, fragments: analysis.fragments, struggleCount: analysis.struggleCount)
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
                }
            } catch {
                await MainActor.run {
                    self?.isGeneratingBatch = false
                    var message = error.localizedDescription
                    if let debug = generationResult?.debugSummary {
                        message += "\n\n" + debug
                    }
                    self?.lastError = IdentifiableError(message: message)
                }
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
        persistState()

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
    }

    func isTokenAlreadyStruggle(_ token: SentenceToken) -> Bool {
        let normalized = BatchValidator.normalize(token.raw)
        return words.contains { wordMatchesNormalized($0, normalized: normalized) && $0.status == .struggle }
    }

    // MARK: - Helpers

    private func selectTargetWord(for session: inout SessionState) -> WordState? {
        if let currentID = session.currentTargetID, let current = words.first(where: { $0.id == currentID }) {
            return current
        }

        if let existingStruggle = struggleWords.first {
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
