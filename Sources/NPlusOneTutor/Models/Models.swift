import Foundation

enum WordStatus: String, Codable, CaseIterable, Identifiable {
    case queued
    case struggle
    case known

    var id: String { rawValue }
}

enum PracticeResult: String, Codable {
    case correct
    case wrong
}

struct BatchHistoryEntry: Codable, Identifiable {
    let id: UUID
    let timestamp: Date
    let batchID: UUID
    let results: [PracticeResult]

    init(id: UUID = UUID(), timestamp: Date = Date(), batchID: UUID, results: [PracticeResult]) {
        self.id = id
        self.timestamp = timestamp
        self.batchID = batchID
        self.results = results
    }
}

struct WordState: Codable, Identifiable {
    let id: UUID
    var term: String
    var translation: String?
    var status: WordStatus
    var correctInARow: Int
    var totalAttempts: Int
    var lastSeen: Date?
    var history: [BatchHistoryEntry]
    var importBatchID: UUID?
    var additionalForms: [String]

    init(
        id: UUID = UUID(),
        term: String,
        translation: String? = nil,
        status: WordStatus = .queued,
        correctInARow: Int = 0,
        totalAttempts: Int = 0,
        lastSeen: Date? = nil,
        history: [BatchHistoryEntry] = [],
        importBatchID: UUID? = nil,
        additionalForms: [String] = []
    ) {
        self.id = id
        self.term = term
        self.translation = translation
        self.status = status
        self.correctInARow = correctInARow
        self.totalAttempts = totalAttempts
        self.lastSeen = lastSeen
        self.history = history
        self.importBatchID = importBatchID
        self.additionalForms = additionalForms
    }

    var allSurfaceForms: [String] {
        var forms: [String] = [term]
        forms.append(contentsOf: additionalForms)
        return Array(Set(forms))
    }

    mutating func addSurfaceForm(_ form: String) {
        guard !additionalForms.contains(where: { $0.caseInsensitiveCompare(form) == .orderedSame }) else { return }
        additionalForms.append(form)
    }
}

extension WordState {
    var reviewIntervalDays: Int {
        let exponent = Double(max(correctInARow, 0))
        let days = Int(pow(1.6, exponent))
        return min(21, max(1, days))
    }

    var nextReviewDate: Date {
        let interval = TimeInterval(reviewIntervalDays * 24 * 60 * 60)
        return (lastSeen ?? Date()) + interval
    }

    var isDueForReview: Bool {
        Date() >= nextReviewDate
    }
}

struct UserConfig: Codable {
    var nSentencesPerWord: Int
    var promotionThreshold: Int
    var maxAttemptsBeforeSimplify: Int
    var recycleRatio: Double
    var languageCode: String
    var scaffoldWords: [String]

    static let `default` = UserConfig(
        nSentencesPerWord: 3,
        promotionThreshold: 3,
        maxAttemptsBeforeSimplify: 4,
        recycleRatio: 0.1,
        languageCode: "en",
        scaffoldWords: ["the", "a", "and", "is", "in", "on"]
    )
}

enum SentenceTokenRole: String, Codable {
    case struggle
    case known
    case novel
}

struct SentenceToken: Codable, Identifiable, Hashable {
    let id: UUID
    let raw: String
    let normalized: String
    let role: SentenceTokenRole

    init(id: UUID = UUID(), raw: String, normalized: String, role: SentenceTokenRole) {
        self.id = id
        self.raw = raw
        self.normalized = normalized
        self.role = role
    }
}

struct SentenceFragment: Codable, Identifiable {
    let id: UUID
    let text: String
    let token: SentenceToken?

    init(id: UUID = UUID(), text: String, token: SentenceToken? = nil) {
        self.id = id
        self.text = text
        self.token = token
    }
}

struct PracticeSentence: Identifiable, Codable {
    let id: UUID
    let text: String
    let fragments: [SentenceFragment]
    let struggleCount: Int
    let otherStruggleCount: Int

    init(id: UUID = UUID(), text: String, fragments: [SentenceFragment], struggleCount: Int, otherStruggleCount: Int) {
        self.id = id
        self.text = text
        self.fragments = fragments
        self.struggleCount = struggleCount
        self.otherStruggleCount = otherStruggleCount
    }
}

struct PracticeBatch: Identifiable, Codable {
    let id: UUID
    let struggleWord: WordState
    let sentences: [PracticeSentence]
    let simplify: Bool

    init(
        id: UUID = UUID(),
        struggleWord: WordState,
        sentences: [PracticeSentence],
        simplify: Bool
    ) {
        self.id = id
        self.struggleWord = struggleWord
        self.sentences = sentences
        self.simplify = simplify
    }
}

struct SessionState: Identifiable, Codable {
    let id: UUID
    var currentTargetID: UUID?
    var lastBatchID: UUID?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        currentTargetID: UUID? = nil,
        lastBatchID: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.currentTargetID = currentTargetID
        self.lastBatchID = lastBatchID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct PracticeFeedbackResult: Identifiable {
    let id = UUID()
    let sentence: PracticeSentence
    var result: PracticeResult?
}

struct ImportBatchRecord: Codable, Identifiable {
    let id: UUID
    var createdAt: Date
    var filename: String
    var wordCount: Int

    init(id: UUID = UUID(), createdAt: Date = Date(), filename: String, wordCount: Int) {
        self.id = id
        self.createdAt = createdAt
        self.filename = filename
        self.wordCount = wordCount
    }
}
