import XCTest
@testable import NPlusOneTutor

final class BatchValidatorTests: XCTestCase {
    func testAnalyzeAllowsNovelTokens() throws {
        let validator = BatchValidator(
            knownWords: ["dog", "runs", "fast"],
            struggleWord: "cat"
        )

        let result = try validator.analyze(sentences: [
            "The cat runs quickly",
            "Does the cat like tuna?"
        ])

        XCTAssertEqual(result.analyses.count, 2)
        XCTAssertTrue(result.novelTokens.contains(BatchValidator.normalize("quickly")))
        XCTAssertEqual(result.analyses[0].fragments.compactMap { $0.token?.role }.filter { $0 == .struggle }.count, 1)
    }

    func testAnalyzeThrowsWhenMissingStruggleWord() {
        let validator = BatchValidator(knownWords: ["dog"], struggleWord: "cat")

        XCTAssertThrowsError(try validator.analyze(sentences: ["the dog plays"])) { error in
            guard case BatchValidationError.missingStruggleWord = error else {
                return XCTFail("Expected missing struggle word error")
            }
        }
    }

    func testAnalyzeSupportsDiacritics() throws {
        let validator = BatchValidator(
            knownWords: ["jag", "måste", "alltså", "vad", "ska", "göra"],
            struggleWord: "förstå"
        )

        let result = try validator.analyze(sentences: ["Jag måste förstå, alltså vad ska jag göra?"])
        XCTAssertEqual(result.analyses.count, 1)
    }

    func testAnalyzeAllowsMultipleStruggleMentions() throws {
        let validator = BatchValidator(knownWords: ["dog"], struggleWord: "cat")

        let result = try validator.analyze(sentences: ["cat cat dog"])
        XCTAssertEqual(result.analyses.first?.struggleCount, 2)
    }
}
