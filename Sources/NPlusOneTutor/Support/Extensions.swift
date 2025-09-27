import Foundation

extension Array where Element: Identifiable {
    mutating func updateOrAppend(_ element: Element) {
        if let index = firstIndex(where: { $0.id == element.id }) {
            self[index] = element
        } else {
            append(element)
        }
    }
}

extension Sequence where Element == WordState {
    func dictionaryByID() -> [UUID: WordState] {
        Dictionary(uniqueKeysWithValues: map { ($0.id, $0) })
    }
}

extension Collection where Element == WordState {
    func lookup(term: String) -> WordState? {
        let normalized = term.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return first { $0.term.lowercased() == normalized }
    }
}

extension WordState {
    var displayTitle: String {
        if let translation {
            return "\(term) – \(translation)"
        }
        return term
    }
}

extension Notification.Name {
    static let practicePrimaryActionRequested = Notification.Name("PracticePrimaryActionRequested")
}
