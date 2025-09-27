import XCTest
@testable import NPlusOneTutor

final class TokenizerMultilangTests: XCTestCase {
    func testChineseSentenceProducesMultipleTokens() throws {
        let validator = BatchValidator(
            knownWords: ["我", "喜欢", "喝"],
            struggleWord: "咖啡",
            struggleForms: ["咖啡"],
            otherStruggleWords: [],
            languageCode: "zh"
        )

        let sentence = "我喜欢喝咖啡。"
        let result = try validator.analyze(sentences: [sentence])
        let tokenCount = result.analyses[0].fragments.compactMap { $0.token }.count

        XCTAssertGreaterThan(tokenCount, 1)
        XCTAssertEqual(result.analyses[0].struggleCount, 1)
    }
}
