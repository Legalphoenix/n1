import Foundation
import NaturalLanguage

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
    private let struggleForms: Set<String>
    private let otherStruggleTokens: Set<String>
    private let languageCode: String?
    let struggleWord: String

    init(
        knownWords: some Sequence<String>,
        struggleWord: String,
        struggleForms: some Sequence<String> = [],
        otherStruggleWords: some Sequence<String> = [],
        languageCode: String? = nil
    ) {
        let normalizedStruggle = BatchValidator.normalize(struggleWord)
        self.knownTokens = Set(knownWords.map { BatchValidator.normalize($0) })
        var forms = Set(struggleForms.map { BatchValidator.normalize($0) })
        forms.insert(normalizedStruggle)
        self.struggleForms = forms
        self.otherStruggleTokens = Set(otherStruggleWords.map { BatchValidator.normalize($0) })
        self.struggleWord = struggleWord
        self.languageCode = languageCode
    }

    struct SentenceAnalysis {
        let sentence: String
        let fragments: [SentenceFragment]
        let struggleCount: Int
        let otherStruggleCount: Int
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

            let otherCount = tokens.filter { otherStruggleTokens.contains($0.normalized) }.count
            analyses.append(SentenceAnalysis(sentence: sentence, fragments: fragments, struggleCount: struggleMatches.count, otherStruggleCount: otherCount))
        }

        return ValidationResult(analyses: analyses, novelTokens: novelTokens)
    }

    private func analyzeSentence(_ sentence: String) -> [SentenceFragment] {
        let ranges = tokenRanges(in: sentence)
        guard !ranges.isEmpty else { return [] }

        var fragments: [SentenceFragment] = []
        var cursor = sentence.startIndex

        for range in ranges {
            if cursor < range.lowerBound {
                let filler = String(sentence[cursor..<range.lowerBound])
                fragments.append(SentenceFragment(text: filler, token: nil))
            }

            let raw = String(sentence[range])
            let normalized = normalize(raw)
            let role: SentenceTokenRole
            if struggleForms.contains(normalized) {
                role = .struggle
            } else if knownTokens.contains(normalized) {
                role = .known
            } else {
                role = .novel
            }
            let token = SentenceToken(raw: raw, normalized: normalized, role: role)
            fragments.append(SentenceFragment(text: raw, token: token))
            cursor = range.upperBound
        }

        if cursor < sentence.endIndex {
            let trailing = String(sentence[cursor..<sentence.endIndex])
            fragments.append(SentenceFragment(text: trailing, token: nil))
        }

        return mergePunctuationFragments(fragments)
    }

    static func normalize(_ token: String) -> String {
        token.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
    }

    private func normalize(_ token: String) -> String {
        Self.normalize(token)
    }

    private func mergePunctuationFragments(_ fragments: [SentenceFragment]) -> [SentenceFragment] {
        guard !fragments.isEmpty else { return fragments }
        var merged: [SentenceFragment] = []
        let whitespaceSet = CharacterSet.whitespacesAndNewlines
        for fragment in fragments {
            if fragment.token != nil {
                merged.append(fragment)
            } else if fragment.text.trimmingCharacters(in: whitespaceSet).isEmpty {
                merged.append(fragment)
            } else if let last = merged.popLast() {
                let combinedText = last.text + fragment.text
                let updated = SentenceFragment(id: last.id, text: combinedText, token: last.token)
                merged.append(updated)
            } else {
                merged.append(fragment)
            }
        }
        return merged
    }

    private func tokenRanges(in sentence: String) -> [Range<String.Index>] {
        guard let code = languageCode, !code.isEmpty else {
            return legacyTokenRanges(in: sentence)
        }

        let language = NLLanguage(rawValue: code)

        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = sentence
        tokenizer.setLanguage(language)

        var ranges: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: sentence.startIndex..<sentence.endIndex) { range, _ in
            if !range.isEmpty {
                ranges.append(range)
            }
            return true
        }

        if ranges.isEmpty {
            return legacyTokenRanges(in: sentence)
        }
        return ranges
    }

    private func legacyTokenRanges(in sentence: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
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
                ranges.append(start..<end)
                index = end
            } else {
                index = sentence.index(after: index)
            }
        }
        return ranges
    }
}
