import XCTest
@testable import NPlusOneTutor

final class MorphologyTests: XCTestCase {
    func testValidatorAcceptsInflectedSurfaceForm() throws {
        let word = WordState(term: "kaffe", additionalForms: ["kaffet"])
        let validator = BatchValidator(
            knownWords: ["vi", "älskar", "på", "morgonen"],
            struggleWord: word.term,
            struggleForms: word.allSurfaceForms
        )

        let sentence = "Vi älskar kaffet på morgonen."
        let result = try validator.analyze(sentences: [sentence])
        XCTAssertEqual(result.analyses.first?.struggleCount, 1)
    }
}
