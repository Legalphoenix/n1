import Foundation

struct OpenAIService {
    enum ServiceError: LocalizedError {
        case missingAPIKey
        case invalidResponse(String)

        var errorDescription: String? {
            switch self {
            case .missingAPIKey:
                return "OpenAI API key is not set."
            case .invalidResponse(let detail):
                return "Received an invalid response from OpenAI.\n\n\(detail)"
            }
        }
    }

    var apiKeyProvider: () -> String?
    var model: String = "gpt-5-2025-08-07"
    var timeout: TimeInterval = 60

    struct Payload: Codable {
        struct Content: Codable {
            var type: String
            var text: String
        }

        struct InputItem: Codable {
            var role: String
            var content: [Content]
        }

        var model: String
        var input: [InputItem]
    }

    struct ResponseEnvelope: Codable {
        struct OutputItem: Codable {
            struct Segment: Codable {
                var type: String
                var text: String?
            }

            var type: String
            var role: String?
            var content: [Segment]?
        }

        var output: [OutputItem]
    }

    struct SentencesContainer: Codable {
        let sentences: [String]
    }

    struct GenerationResult {
        let sentences: [String]
        let requestJSON: String
        let responseJSON: String

        var debugSummary: String {
            "Request JSON:\n\(requestJSON)\n\nResponse JSON:\n\(responseJSON)"
        }
    }

    func generateBatch(
        knownWords: [String],
        struggleWord: String,
        otherStruggleWords: [String],
        config: UserConfig,
        simplify: Bool
    ) async throws -> GenerationResult {
        guard let apiKey = apiKeyProvider(), !apiKey.isEmpty else {
            throw ServiceError.missingAPIKey
        }

        let prompt = Self.systemPrompt(simplify: simplify)
        let userPayload: [String: Any] = [
            "known_words": knownWords,
            "struggle_word": struggleWord,
            "other_struggle_words": otherStruggleWords,
            "N": config.nSentencesPerWord,
            "simplify": simplify
        ]
        let userContent = try JSONSerialization.data(withJSONObject: userPayload, options: [.sortedKeys])
        guard let userString = String(data: userContent, encoding: .utf8) else {
            throw ServiceError.invalidResponse("Unable to encode user payload")
        }

        let payload = Payload(
            model: model,
            input: [
                Payload.InputItem(
                    role: "developer",
                    content: [Payload.Content(type: "input_text", text: prompt)]
                ),
                Payload.InputItem(
                    role: "user",
                    content: [Payload.Content(type: "input_text", text: userString)]
                )
            ]
        )

        let requestData = try JSONEncoder().encode(payload)
        let requestString = String(data: requestData, encoding: .utf8) ?? "<non-utf8>"

        let maxAttempts = 2
        var attempt = 0
        var lastError: Error?

        while attempt < maxAttempts {
            attempt += 1
            do {
                return try await sendRequest(
                    apiKey: apiKey,
                    requestData: requestData,
                    requestString: requestString
                )
            } catch {
                lastError = error
                if shouldRetry(after: error), attempt < maxAttempts {
                    continue
                }
                if let urlError = error as? URLError, urlError.code == .timedOut {
                    let truncatedPayload = String(requestString.prefix(2_000))
                    throw ServiceError.invalidResponse("Request timed out after \(attempt) attempt(s). Payload preview: \(truncatedPayload)")
                }
                throw error
            }
        }

        throw lastError ?? ServiceError.invalidResponse("Unknown error")
    }

    private static func systemPrompt(simplify: Bool) -> String {
        var lines: [String] = [
            "You generate Swedish practice sentences for vocabulary learning.",
            "Rules:",
            "1) Include the exact \"struggle_word\" string in every sentence. One occurrence is ideal; avoid repeating it unless grammar absolutely requires it.",
            "2) Aim for natural-sounding sentences. Use words from \"known_words\" whenever they fit, but feel free to add everyday vocabulary or short phrases that are not listed if they make the sentence flow.",
            "3) Words listed in \"other_struggle_words\" are review items. Use them only sparingly (at most one extra per sentence) and only if they keep the sentence fluent.",
            "4) Generate exactly {N} natural sentences (8–12 tokens each) that sound like authentic Swedish. Vary subjects and contexts.",
            "5) Provide variety: include at least one affirmative, one question, and one negative sentence across the batch.",
            "6) Default to present tense unless context demands otherwise.",
            "7) Output strict JSON: {\"sentences\": [ ... ]}. Strings only, no additional commentary.",
            "8) No numbering, markdown, or emoji—just plain text sentences.",
            "9) If you cannot comply, respond with {\"sentences\": []}."
        ]
        if simplify {
            lines.append(contentsOf: [
                "When simplify=true:",
                "- Limit to ≤ 8 words.",
                "- Present tense only.",
                "- Prefer subject + verb + object patterns.",
                "- Use scaffold nouns from known_words frequently."
            ])
        }
        return lines.joined(separator: "\n")
    }

    private func sendRequest(apiKey: String, requestData: Data, requestString: String) async throws -> GenerationResult {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/responses")!)
        request.httpMethod = "POST"
        request.httpBody = requestData
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = timeout

        let (data, response) = try await URLSession.shared.data(for: request)
        let responseString = String(data: data, encoding: .utf8) ?? "<non-utf8>"
        guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            throw ServiceError.invalidResponse("Status \((response as? HTTPURLResponse)?.statusCode ?? -1): \(body)")
        }

        let decoder = JSONDecoder()
        let envelope = try decoder.decode(ResponseEnvelope.self, from: data)
        guard let message = envelope.output.first(where: { $0.type == "message" }),
              let textSegment = message.content?.compactMap({ $0.text }).joined(),
              !textSegment.isEmpty,
              let sentencesData = textSegment.data(using: .utf8) else {
            let raw = String(data: data, encoding: .utf8) ?? "<non-utf8>"
            throw ServiceError.invalidResponse("Missing text segment. Raw response: \(raw)")
        }

        do {
            let container = try decoder.decode(SentencesContainer.self, from: sentencesData)
            return GenerationResult(
                sentences: container.sentences,
                requestJSON: requestString,
                responseJSON: responseString
            )
        } catch {
            let raw = String(data: sentencesData, encoding: .utf8) ?? "<non-utf8>"
            throw ServiceError.invalidResponse("Could not decode JSON: \(error.localizedDescription)\nPayload: \(raw)")
        }
    }

    private func shouldRetry(after error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        switch urlError.code {
        case .timedOut, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .notConnectedToInternet:
            return true
        default:
            return false
        }
    }
}
