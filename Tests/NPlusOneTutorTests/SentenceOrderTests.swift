import XCTest
@testable import NPlusOneTutor

final class SentenceOrderTests: XCTestCase {
    func testFragmentsReconstructOriginalSentence() throws {
        let validator = BatchValidator(
            knownWords: ["jag", "dricker", "tack"],
            struggleWord: "kaffe",
            struggleForms: ["kaffe"]
        )

        let sentence = "Jag dricker kaffe, tack."
        let result = try validator.analyze(sentences: [sentence])
        let reconstructed = result.analyses.first?.fragments.map { $0.text }.joined()

        XCTAssertEqual(reconstructed, sentence)
    }
}
