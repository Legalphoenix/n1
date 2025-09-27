import Foundation

enum BatchValidationError: LocalizedError, Identifiable {
    case missingStruggleWord(sentence: String)
    case emptyBatch

    var id: String { localizedDescription }

    var errorDescription: String? {
        switch self {
        case .missingStruggleWord(let sentence):
            return "Sentence does not contain the struggle word: \(sentence)"
        case .emptyBatch:
            return "Model returned an empty batch"
        }
    }
}

struct BatchValidator {
    private let knownTokens: Set<String>
    private let normalizedStruggle: String
    let struggleWord: String

    init(knownWords: some Sequence<String>, struggleWord: String) {
        self.knownTokens = Set(knownWords.map { BatchValidator.normalize($0) })
        self.normalizedStruggle = BatchValidator.normalize(struggleWord)
        self.struggleWord = struggleWord
    }

    struct SentenceAnalysis {
        let sentence: String
        let fragments: [SentenceFragment]
        let struggleCount: Int
    }

    struct ValidationResult {
        let analyses: [SentenceAnalysis]
        let novelTokens: Set<String>
    }

    func analyze(sentences: [String]) throws -> ValidationResult {
        guard !sentences.isEmpty else {
            throw BatchValidationError.emptyBatch
        }
        var analyses: [SentenceAnalysis] = []
        var novelTokens = Set<String>()

        for sentence in sentences {
            let fragments = analyzeSentence(sentence)
            let tokens = fragments.compactMap { $0.token }

            let struggleMatches = tokens.filter { $0.role == .struggle }
            guard !struggleMatches.isEmpty else {
                throw BatchValidationError.missingStruggleWord(sentence: sentence)
            }

            tokens.filter { $0.role == .novel }.forEach { novelTokens.insert($0.normalized) }

            analyses.append(SentenceAnalysis(sentence: sentence, fragments: fragments, struggleCount: struggleMatches.count))
        }

        return ValidationResult(analyses: analyses, novelTokens: novelTokens)
    }

    private func analyzeSentence(_ sentence: String) -> [SentenceFragment] {
        var fragments: [SentenceFragment] = []
        var index = sentence.startIndex
        let wordCharacterSet = CharacterSet.letters
            .union(.decimalDigits)
            .union(CharacterSet(charactersIn: "'’"))

        while index < sentence.endIndex {
            let current = sentence[index]
            if let scalar = current.unicodeScalars.first, wordCharacterSet.contains(scalar) {
                let start = index
                var end = index
                while end < sentence.endIndex,
                      let scalar = sentence[end].unicodeScalars.first,
                      wordCharacterSet.contains(scalar) {
                    end = sentence.index(after: end)
                }
                let raw = String(sentence[start..<end])
                let normalized = normalize(raw)
                let role: SentenceTokenRole
                if normalized == normalizedStruggle {
                    role = .struggle
                } else if knownTokens.contains(normalized) {
                    role = .known
                } else {
                    role = .novel
                }
                let token = SentenceToken(raw: raw, normalized: normalized, role: role)
                fragments.append(SentenceFragment(text: raw, token: token))
                index = end
            } else {
                let start = index
                var end = index
                while end < sentence.endIndex,
                      sentence[end].unicodeScalars.first.map({ !wordCharacterSet.contains($0) }) ?? false {
                    end = sentence.index(after: end)
                }
                let raw = String(sentence[start..<end])
                fragments.append(SentenceFragment(text: raw, token: nil))
                index = end
            }
        }

        return fragments
    }

    static func normalize(_ token: String) -> String {
        token.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private func normalize(_ token: String) -> String {
        Self.normalize(token)
    }
}
