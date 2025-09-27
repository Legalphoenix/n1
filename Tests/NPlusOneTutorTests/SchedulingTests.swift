import Foundation
import XCTest
@testable import NPlusOneTutor

final class SchedulingTests: XCTestCase {
    func testReviewIntervalCappedAtTwentyOneDays() {
        var word = WordState(term: "övning", status: .known, correctInARow: 12)
        XCTAssertLessThanOrEqual(word.reviewIntervalDays, 21)
    }

    func testReviewStruggleBlendFollowsTwoToOneRhythm() async throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("scheduling-\(UUID().uuidString).json")
        let store = WordStore(fileURL: tempURL)
        let generator = DynamicMockGenerator()

        let viewModel = await MainActor.run { () -> AppViewModel in
            AppViewModel(store: store, openAIServiceFactory: { _ in generator })
        }

        let now = Date()
        let dueA = WordState(
            term: "rapporten",
            translation: "report",
            status: .known,
            correctInARow: 3,
            totalAttempts: 5,
            lastSeen: now.addingTimeInterval(-7 * 24 * 60 * 60)
        )
        let dueB = WordState(
            term: "planen",
            translation: "plan",
            status: .known,
            correctInARow: 2,
            totalAttempts: 4,
            lastSeen: now.addingTimeInterval(-4 * 24 * 60 * 60)
        )
        let struggle = WordState(
            term: "diskutera",
            translation: "discuss",
            status: .struggle,
            correctInARow: 0,
            totalAttempts: 0,
            lastSeen: now
        )
        let queued = WordState(term: "fika", translation: "coffee break", status: .queued)

        await MainActor.run {
            viewModel.words = [dueA, dueB, struggle, queued]
            viewModel.userConfig.nSentencesPerWord = 3
            viewModel.userConfig.recycleRatio = 0
        }

        await viewModel.requestNextBatch()
        let firstBatch = try await waitForBatch(on: viewModel)
        XCTAssertEqual(firstBatch.struggleWord.term, dueA.term)

        await viewModel.submitBatch(results: Array(repeating: .correct, count: firstBatch.sentences.count))
        let secondBatch = try await waitForBatch(on: viewModel)
        XCTAssertEqual(secondBatch.struggleWord.term, dueB.term)

        await viewModel.submitBatch(results: Array(repeating: .correct, count: secondBatch.sentences.count))
        let thirdBatch = try await waitForBatch(on: viewModel)
        XCTAssertEqual(thirdBatch.struggleWord.term, struggle.term)
    }

    private func waitForBatch(on viewModel: AppViewModel, timeout: TimeInterval = 3) async throws -> PracticeBatch {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let batch = await MainActor.run(body: { viewModel.activeBatch }) {
                return batch
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Timed out waiting for batch generation")
        throw WaitError.timedOut
    }

    private enum WaitError: Error {
        case timedOut
    }
}

private final class DynamicMockGenerator: SentenceGenerating {
    func generateBatch(
        knownWords: [String],
        struggleWord: String,
        struggleForms: [String],
        otherStruggleWords: [String],
        config: UserConfig,
        simplify: Bool
    ) async throws -> OpenAIService.GenerationResult {
        let sentences = [
            "\(struggleWord) används varje dag.",
            "Använder du \(struggleWord) nu?",
            "Vi använder inte \(struggleWord) i dag."
        ]

        return OpenAIService.GenerationResult(
            sentences: sentences,
            requestJSON: "{}",
            responseJSON: "{}"
        )
    }
}
