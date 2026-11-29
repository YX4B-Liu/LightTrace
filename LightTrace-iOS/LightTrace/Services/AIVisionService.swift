import Foundation

/// Qwen 与 DeepSeek 共用请求和错误处理。照片分析发送最长边 1024 像素的压缩副本。
enum AIVisionService {
    struct Analysis: Sendable {
        let title: String
        let category: PhotoCategory
        let tags: [String]
        let description: String
        let rating: Int
    }

    static func analyze(
        imageData: Data,
        apiKey: String,
        provider: AIProvider,
        language: AppLanguage = .current
    ) async throws -> Analysis {
        try Task.checkCancellation()
        let dataURL = await Task.detached(priority: .userInitiated) {
            ImageProcessor.prepareForStorage(data: imageData, maxDimension: 1_024, compressionQuality: 0.72)
                .map { "data:image/jpeg;base64,\($0.base64EncodedString())" }
        }.value
        try Task.checkCancellation()
        guard let dataURL else { throw AIError.invalidImage }

        let result: AnalysisPayload = try await completion(
            [.image(url: dataURL, detail: provider == .deepseek ? "high" : nil),
             .text(analysisPrompt(language: language))],
            provider: provider, apiKey: apiKey, timeout: 60
        )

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
        apiKey: String,
        provider: AIProvider
    ) async throws -> String {
        let prompt = """
        Translate the following factual photo description into \(language.modelOutputName).
        Preserve every visible fact. Do not add a title, location, identity, opinion, Markdown, or explanation.
        Return only JSON: {"description":"translated text"}

        Source:
        \(description)
        """
        let payload: TranslationPayload = try await completion(
            [.text(prompt)], provider: provider, apiKey: apiKey, timeout: 30
        )
        let translated = payload.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !translated.isEmpty else { throw AIError.invalidResponse(provider: provider.displayName) }
        return translated
    }

    /// 只验证 Key 是否可用：发一条极短的文本请求，不涉及图片、不产生可观费用。
    static func verifyKey(apiKey: String, provider: AIProvider) async throws {
        let body = PingRequest(model: provider.modelID, messages: [.init(content: "ping")])
        _ = try await send(body, provider: provider, apiKey: apiKey, timeout: 20)
    }

    // MARK: - 请求构造

    private static func completion<T: Decodable>(
        _ parts: [ChatRequest.Content], provider: AIProvider, apiKey: String, timeout: TimeInterval
    ) async throws -> T {
        let body = ChatRequest(provider: provider, parts: parts)
        let data = try await send(body, provider: provider, apiKey: apiKey, timeout: timeout)
        guard let response = try? JSONDecoder().decode(ChatResponse.self, from: data),
              let content = response.choices.first?.message.content else {
            throw AIError.invalidResponse(provider: provider.displayName)
        }
        return try decodeJSON(content, provider: provider)
    }

    private static func send(
        _ body: some Encodable, provider: AIProvider, apiKey: String, timeout: TimeInterval
    ) async throws -> Data {
        var request = URLRequest(url: provider.baseURL)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            try Task.checkCancellation()
            throw AIError.network(provider: provider.displayName, message: error.localizedDescription)
        }
        try Task.checkCancellation()
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIError.invalidResponse(provider: provider.displayName)
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            let apiError = try? JSONDecoder().decode(APIErrorResponse.self, from: data)
            // 401 是最常见的"Key 填错/被撤销"，直接告诉用户去改 Key，而不是抛一串原始英文。
            switch httpResponse.statusCode {
            case 401, 403:
                throw AIError.invalidKey(provider: provider.displayName, detail: apiError?.error.message)
            case 402:
                throw AIError.insufficientBalance(provider: provider.displayName)
            case 429:
                throw AIError.rateLimited(provider: provider.displayName)
            default:
                throw AIError.httpStatus(provider: provider.displayName, status: httpResponse.statusCode, message: apiError?.error.message)
            }
        }
        return data
    }

    /// 模型有时会把 JSON 包在 ```json 代码块里，这里做一次容错。
    private static func decodeJSON<T: Decodable>(_ content: String, provider: AIProvider) throws -> T {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```"), text.hasSuffix("```"), text.count >= 6 {
            text = String(text.dropFirst(3).dropLast(3))
            if text.lowercased().hasPrefix("json") { text = String(text.dropFirst(4)) }
        }
        guard let value = try? JSONDecoder().decode(T.self, from: Data(text.utf8)) else {
            throw AIError.invalidResponse(provider: provider.displayName)
        }
        return value
    }

    private static func analysisPrompt(language: AppLanguage) -> String {
        """
        You are a careful photography catalog assistant. Analyze only what is visibly supported by the image.
        Return exactly one JSON object with no Markdown or commentary.

        Required fields:
        - title: a distinctive, natural photography title in \(language.modelOutputName). Name the main visible subject or visual relationship; avoid generic titles such as "Photo", "Moment", "Light and Shadow", or "Beautiful Scenery". Use 2–8 Chinese characters for Chinese, or 2–6 words for English.
        - category: exactly one stable code: landscape, city, campus, plant, architecture, travel, other.
          landscape = broad natural scenery, mountains, water, coast, sky, forest;
          city = urban street life or cityscape;
          campus = clearly identifiable school grounds, classroom, sports field, or student setting;
          plant = a flower, leaf, tree, or plant is the clear main subject;
          architecture = a building, bridge, monument, or designed structure is the clear main subject;
          travel = transport, luggage, journey activity, or a travel landmark when no more specific category fits;
          other = portraits, animals, food, objects, screenshots, or uncertain content.
        - tags: 3–6 concise tags in \(language.modelOutputName), based only on visible objects, environment, color, light, and composition.
        - description: a factual 30–100 Chinese-character or 25–80 English-word description in \(language.modelOutputName). Do not invent location, time of day, weather, event, or identity unless visually certain. Do not evaluate quality.
        - rating: integer 1–5 based on composition, focus, exposure, light, subject clarity, and technical finish. Use the full scale: 5 exceptional/portfolio-leading (~5%), 4 strong (~15%), 3 competent (~40%), 2 clear problems (~30%), 1 severe failure (~10%).

        Before answering, distinguish the main subject from background elements and choose the category and title from the main subject.
        """
    }
}

// MARK: - 请求体

private struct ChatRequest: Encodable {
    let model: String
    let messages: [Message<[Content]>]
    let responseFormat = ResponseFormat(type: "json_object")
    let thinking: Thinking?
    let enableThinking: Bool?

    init(provider: AIProvider, parts: [Content]) {
        model = provider.modelID
        messages = [.init(content: parts)]
        thinking = provider == .deepseek ? Thinking(type: "disabled") : nil
        enableThinking = provider == .qwen ? false : nil
    }

    enum CodingKeys: String, CodingKey {
        case model, messages
        case responseFormat = "response_format"
        case thinking
        case enableThinking = "enable_thinking"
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

        static func image(url: String, detail: String?) -> Self {
            .init(type: "image_url", text: nil, imageURL: .init(url: url, detail: detail))
        }

    }

    struct ImageURL: Encodable {
        let url: String
        let detail: String?

    }

    struct ResponseFormat: Encodable { let type: String }
    struct Thinking: Encodable { let type: String }
}

private struct Message<Content: Encodable>: Encodable {
    let role = "user"
    let content: Content
}

private struct PingRequest: Encodable {
    let model: String
    let messages: [Message<String>]
    let maxTokens = 8

    enum CodingKeys: String, CodingKey {
        case model, messages
        case maxTokens = "max_tokens"
    }

}

// MARK: - 响应体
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

// MARK: - 错误

enum AIError: LocalizedError {
    case invalidImage
    case invalidResponse(provider: String)
    case invalidKey(provider: String, detail: String?)
    case insufficientBalance(provider: String)
    case rateLimited(provider: String)
    case httpStatus(provider: String, status: Int, message: String?)
    case network(provider: String, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidImage:
            L10n.text("无法处理这张照片。")
        case .invalidResponse(let provider):
            L10n.format("%@ 返回了无法识别的内容。", provider)
        case .invalidKey(let provider, let detail):
            if let detail, !detail.isEmpty {
                L10n.format("%@ 的 API Key 无效或已撤销，请到设置页重新填写。\n（%@）", provider, detail)
            } else {
                L10n.format("%@ 的 API Key 无效或已撤销，请到设置页重新填写。", provider)
            }
        case .insufficientBalance(let provider):
            L10n.format("%@ 账户余额不足，请先充值后再试。", provider)
        case .rateLimited(let provider):
            L10n.format("%@ 请求过于频繁，请稍后再试。", provider)
        case .httpStatus(let provider, let status, let message):
            message ?? L10n.format("%@ 请求失败（HTTP %d）。", provider, status)
        case .network(let provider, let message):
            L10n.format("无法连接 %@：%@", provider, message)
        }
    }
}
