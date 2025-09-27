import XCTest
@testable import NPlusOneTutor

final class PracticeFlowTests: XCTestCase {
    func testPracticePipelineGeneratesAndSavesBatch() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let storeURL = tempDir.appendingPathComponent("appstate.json")
        let store = WordStore(fileURL: storeURL)

        var word = WordState(term: "mål", translation: "goal", status: .struggle)
        word.history = []
        store.save(words: [word], config: .default, importBatches: [])

        let generator = MockSentenceGenerator(sentences: [
            "Jag använder mål varje dag.",
            "Behöver du mål idag?",
            "Vi glömmer inte mål längre."
        ])

        let viewModel = AppViewModel(
            store: store,
            openAIServiceFactory: { _ in generator }
        )

        viewModel.apiKey = "test"
        viewModel.requestNextBatch()

        try await Task.sleep(nanoseconds: 300_000_000)

        guard let batch = viewModel.activeBatch else {
            return XCTFail("Expected an active batch")
        }

        XCTAssertEqual(batch.sentences.count, 3)

        let results = Array(repeating: PracticeResult.correct, count: batch.sentences.count)
        viewModel.submitBatch(results: results)

        try await Task.sleep(nanoseconds: 300_000_000)

        let savedState = store.load()
        XCTAssertEqual(savedState.words.first?.totalAttempts, 1)
        XCTAssertGreaterThanOrEqual(generator.callCount, 1)
    }
}

private final class MockSentenceGenerator: SentenceGenerating {
    private let sentences: [String]
    private(set) var callCount = 0

    init(sentences: [String]) {
        self.sentences = sentences
    }

    func generateBatch(
        knownWords: [String],
        struggleWord: String,
        struggleForms: [String],
        otherStruggleWords: [String],
        config: UserConfig,
        simplify: Bool
    ) async throws -> OpenAIService.GenerationResult {
        callCount += 1
        return OpenAIService.GenerationResult(
            sentences: sentences,
            requestJSON: "{}",
            responseJSON: "{}"
        )
    }
}
