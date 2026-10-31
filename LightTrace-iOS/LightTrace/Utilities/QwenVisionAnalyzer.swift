import Foundation

/// Qwen Cloud 视觉分析客户端。仅在用户主动点击分析时上传压缩副本。
enum QwenVisionAnalyzer {
    struct Analysis: Sendable {
        let title: String
        let category: PhotoCategory
        let tags: [String]
        let description: String
        let rating: Int
    }

    private static let endpoint = URL(
        string: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
    )!

    static func analyze(
        imageData: Data,
        apiKey: String,
        language: AppLanguage = .current
    ) async throws -> Analysis {
        let compressed = await Task.detached(priority: .userInitiated) {
            ImageProcessor.prepareForStorage(
                data: imageData,
                maxDimension: 1_024,
                compressionQuality: 0.72
            )
        }.value
        guard let compressed else { throw QwenError.invalidImage }

        let dataURL = "data:image/jpeg;base64,\(compressed.base64EncodedString())"
        let body = ChatRequest(
            model: "qwen3.6-flash",
            messages: [
                .init(role: "user", content: [
                    .image(url: dataURL),
                    .text(analysisPrompt(language: language))
                ])
            ],
            responseFormat: .init(type: "json_object"),
            enableThinking: false
        )

        var request = configuredRequest(apiKey: apiKey)
        request.httpBody = try JSONEncoder().encode(body)
        let responseData = try await responseData(for: request)
        let result = try JSONDecoder().decode(AnalysisPayload.self, from: responseData)
        return Analysis(
            title: result.title.trimmingCharacters(in: .whitespacesAndNewlines),
            category: PhotoCategory(apiValue: result.category) ?? .other,
            tags: TagRules.unique(result.tags),
            description: result.description.trimmingCharacters(in: .whitespacesAndNewlines),
            rating: PhotoWork.validatedRating(result.rating ?? 0)
        )
    }

    /// 设备语言改变时只翻译 AI 简介，不改变用户标题、地点、故事、标签或分类。
    static func translateDescription(
        _ description: String,
        to language: AppLanguage,
        apiKey: String
    ) async throws -> String {
        let prompt = """
        Translate the following factual photo description into \(language.qwenName).
        Preserve every visible fact. Do not add a title, location, identity, opinion, Markdown, or explanation.
        Return only JSON: {"description":"translated text"}

        Source:
        \(description)
        """
        let body = ChatRequest(
            model: "qwen3.6-flash",
            messages: [.init(role: "user", content: [.text(prompt)])],
            responseFormat: .init(type: "json_object"),
            enableThinking: false
        )
        var request = configuredRequest(apiKey: apiKey)
        request.timeoutInterval = 30
        request.httpBody = try JSONEncoder().encode(body)
        let responseData = try await responseData(for: request)
        let payload = try JSONDecoder().decode(TranslationPayload.self, from: responseData)
        let translated = payload.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !translated.isEmpty else { throw QwenError.invalidResponse }
        return translated
    }

    private static func configuredRequest(apiKey: String) -> URLRequest {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private static func responseData(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw QwenError.invalidResponse
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            let apiError = try? JSONDecoder().decode(APIErrorResponse.self, from: data)
            throw QwenError.httpStatus(httpResponse.statusCode, apiError?.error.message)
        }
        let chatResponse = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = chatResponse.choices.first?.message.content,
              let contentData = content.data(using: .utf8) else {
            throw QwenError.invalidResponse
        }
        return contentData
    }

    private static func analysisPrompt(language: AppLanguage) -> String {
        """
        You are a careful photography catalog assistant. Analyze only what is visibly supported by the image.
        Return exactly one JSON object with no Markdown or commentary.

        Required fields:
        - title: a distinctive, natural photography title in \(language.qwenName). Name the main visible subject or visual relationship; avoid generic titles such as "Photo", "Moment", "Light and Shadow", or "Beautiful Scenery". Use 2–8 Chinese characters for Chinese, or 2–6 words for English.
        - category: exactly one stable code: landscape, city, campus, plant, architecture, travel, other.
          landscape = broad natural scenery, mountains, water, coast, sky, forest;
          city = urban street life or cityscape;
          campus = clearly identifiable school grounds, classroom, sports field, or student setting;
          plant = a flower, leaf, tree, or plant is the clear main subject;
          architecture = a building, bridge, monument, or designed structure is the clear main subject;
          travel = transport, luggage, journey activity, or a travel landmark when no more specific category fits;
          other = portraits, animals, food, objects, screenshots, or uncertain content.
        - tags: 3–6 concise tags in \(language.qwenName), based only on visible objects, environment, color, light, and composition.
        - description: a factual 30–100 Chinese-character or 25–80 English-word description in \(language.qwenName). Do not invent location, time of day, weather, event, or identity unless visually certain. Do not evaluate quality.
        - rating: integer 1–5 based on composition, focus, exposure, light, subject clarity, and technical finish. Use the full scale: 5 exceptional/portfolio-leading (~5%), 4 strong (~15%), 3 competent (~40%), 2 clear problems (~30%), 1 severe failure (~10%).

        Before answering, distinguish the main subject from background elements and choose the category and title from the main subject.
        """
    }
}

private struct ChatRequest: Encodable {
    let model: String
    let messages: [Message]
    let responseFormat: ResponseFormat
    let enableThinking: Bool

    enum CodingKeys: String, CodingKey {
        case model, messages
        case responseFormat = "response_format"
        case enableThinking = "enable_thinking"
    }

    struct Message: Encodable {
        let role: String
        let content: [Content]
    }

    struct Content: Encodable {
        let type: String
        let text: String?
        let imageURL: ImageURL?

        enum CodingKeys: String, CodingKey {
            case type, text
            case imageURL = "image_url"
        }

        static func text(_ text: String) -> Self {
            .init(type: "text", text: text, imageURL: nil)
        }

        static func image(url: String) -> Self {
            .init(type: "image_url", text: nil, imageURL: .init(url: url))
        }
    }

    struct ImageURL: Encodable { let url: String }
    struct ResponseFormat: Encodable { let type: String }
}

private struct ChatResponse: Decodable {
    let choices: [Choice]
    struct Choice: Decodable { let message: Message }
    struct Message: Decodable { let content: String }
}

private struct AnalysisPayload: Decodable {
    let title: String
    let category: String
    let tags: [String]
    let description: String
    let rating: Int?
}

private struct TranslationPayload: Decodable {
    let description: String
}

private struct APIErrorResponse: Decodable {
    let error: APIError
    struct APIError: Decodable { let message: String }
}

private enum QwenError: LocalizedError {
    case invalidImage
    case invalidResponse
    case httpStatus(Int, String?)

    var errorDescription: String? {
        switch self {
        case .invalidImage: L10n.text("无法处理这张照片。")
        case .invalidResponse: L10n.text("Qwen 返回了无法识别的内容。")
        case .httpStatus(let status, let message):
            message ?? L10n.format("Qwen 请求失败（HTTP %d）。", status)
        }
    }
}
