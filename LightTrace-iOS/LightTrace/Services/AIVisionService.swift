import Foundation

/// 云端视觉分析客户端。
///
/// 支持的协议是 OpenAI 兼容的 `POST /chat/completions`：Qwen（DashScope compatible-mode）
/// 与 DeepSeek 都实现了它，因此这里只保留一份请求构造逻辑，差异通过 `AIProvider` 与
/// `AIModelOption` 注入。仅在用户主动点击分析时上传压缩副本（长边 1024 像素）。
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
        model: AIModelOption,
        language: AppLanguage = .current
    ) async throws -> Analysis {
        guard model.supportsVision else { throw AIError.modelWithoutVision(provider: provider.displayName, model: model.displayName) }

        let compressed = await Task.detached(priority: .userInitiated) {
            ImageProcessor.prepareForStorage(
                data: imageData,
                maxDimension: 1_024,
                compressionQuality: 0.72
            )
        }.value
        guard let compressed else { throw AIError.invalidImage }

        let dataURL = "data:image/jpeg;base64,\(compressed.base64EncodedString())"
        let body = ChatRequest(
            model: model.id,
            messages: [
                .init(role: "user", content: [
                    .image(url: dataURL, detail: imageDetail(for: provider)),
                    .text(analysisPrompt(language: language))
                ])
            ],
            bodyOptions: BodyOptions(provider: provider)
        )

        var request = configuredRequest(provider: provider, apiKey: apiKey)
        request.httpBody = try JSONEncoder().encode(body)
        let contentData = try await responseContent(for: request, provider: provider)
        let result = try decodeJSON(AnalysisPayload.self, from: contentData, provider: provider)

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
        provider: AIProvider,
        model: AIModelOption
    ) async throws -> String {
        let prompt = """
        Translate the following factual photo description into \(language.modelOutputName).
        Preserve every visible fact. Do not add a title, location, identity, opinion, Markdown, or explanation.
        Return only JSON: {"description":"translated text"}

        Source:
        \(description)
        """
        let body = ChatRequest(
            model: model.id,
            messages: [.init(role: "user", content: [.text(prompt)])],
            bodyOptions: BodyOptions(provider: provider)
        )
        var request = configuredRequest(provider: provider, apiKey: apiKey)
        request.timeoutInterval = 30
        request.httpBody = try JSONEncoder().encode(body)
        let contentData = try await responseContent(for: request, provider: provider)
        let payload = try decodeJSON(TranslationPayload.self, from: contentData, provider: provider)
        let translated = payload.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !translated.isEmpty else { throw AIError.invalidResponse(provider: provider.displayName) }
        return translated
    }

    /// 只验证 Key 是否可用：发一条极短的文本请求，不涉及图片、不产生可观费用。
    static func verifyKey(apiKey: String, provider: AIProvider, model: AIModelOption) async throws {
        let body = PingRequest(model: model.id, messages: [.init(role: "user", content: "ping")])
        var request = configuredRequest(provider: provider, apiKey: apiKey)
        request.timeoutInterval = 20
        request.httpBody = try JSONEncoder().encode(body)
        _ = try await responseContent(for: request, provider: provider, expectJSONBody: false)
    }

    // MARK: - 请求构造

    /// DeepSeek 支持 `detail` 字段控制缩放；Qwen 侧不传，保持兼容。
    private static func imageDetail(for provider: AIProvider) -> String? {
        provider.kind == .deepseek ? "high" : nil
    }

    private static func configuredRequest(provider: AIProvider, apiKey: String) -> URLRequest {
        var request = URLRequest(url: provider.baseURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private static func responseContent(
        for request: URLRequest,
        provider: AIProvider,
        expectJSONBody: Bool = true
    ) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AIError.network(provider: provider.displayName, message: error.localizedDescription)
        }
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
        // 验证 Key 时不解析模型输出，只看 HTTP 是否成功。
        guard expectJSONBody else { return data }
        guard let chatResponse = try? JSONDecoder().decode(ChatResponse.self, from: data),
              let content = chatResponse.choices.first?.message.content,
              let contentData = content.data(using: .utf8) else {
            throw AIError.invalidResponse(provider: provider.displayName)
        }
        return contentData
    }

    /// 模型有时会把 JSON 包在 ```json 代码块里，这里做一次容错。
    private static func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data, provider: AIProvider) throws -> T {
        if let value = try? JSONDecoder().decode(type, from: data) { return value }
        if var text = String(data: data, encoding: .utf8) {
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("```") {
                text = text.replacingOccurrences(of: "```json", with: "")
                    .replacingOccurrences(of: "```", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let cleaned = text.data(using: .utf8), let value = try? JSONDecoder().decode(type, from: cleaned) {
                return value
            }
        }
        throw AIError.invalidResponse(provider: provider.displayName)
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

/// 服务商之间的差异只体现在这几个开关上：都要求 JSON 输出，都关闭思考模式以降低延迟与费用。
private struct BodyOptions {
    let thinking: Thinking?
    let enableThinking: Bool?

    init(provider: AIProvider) {
        switch provider.kind {
        case .qwen:
            // DashScope compatible-mode 用 enable_thinking 关闭思考。
            self.thinking = nil
            self.enableThinking = false
        case .deepseek:
            // DeepSeek 官方文档：{"thinking": {"type": "enabled/disabled"}}，默认开启。
            self.thinking = .init(type: "disabled")
            self.enableThinking = nil
        }
    }

    struct Thinking: Encodable { let type: String }
}

private struct ChatRequest: Encodable {
    let model: String
    let messages: [Message]
    let bodyOptions: BodyOptions

    enum CodingKeys: String, CodingKey {
        case model, messages
        case responseFormat = "response_format"
        case thinking
        case enableThinking = "enable_thinking"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(messages, forKey: .messages)
        try container.encode(ResponseFormat(type: "json_object"), forKey: .responseFormat)
        try container.encodeIfPresent(bodyOptions.thinking, forKey: .thinking)
        try container.encodeIfPresent(bodyOptions.enableThinking, forKey: .enableThinking)
    }

    struct Message: Encodable {
        let role: String
        let content: [Content]
    }

    struct Content: Encodable {
        let type: String
        var text: String?
        var imageURL: ImageURL?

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

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(type, forKey: .type)
            try container.encodeIfPresent(text, forKey: .text)
            try container.encodeIfPresent(imageURL, forKey: .imageURL)
        }
    }

    struct ImageURL: Encodable {
        let url: String
        let detail: String?

        enum CodingKeys: String, CodingKey { case url, detail }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(url, forKey: .url)
            try container.encodeIfPresent(detail, forKey: .detail)
        }
    }

    struct ResponseFormat: Encodable { let type: String }
}

// MARK: - 响应体

private struct PingRequest: Encodable {
    let model: String
    let messages: [Message]
    let maxTokens = 8

    enum CodingKeys: String, CodingKey {
        case model, messages
        case maxTokens = "max_tokens"
    }

    struct Message: Encodable {
        let role: String
        let content: String
    }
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

// MARK: - 错误

enum AIError: LocalizedError {
    case invalidImage
    case invalidResponse(provider: String)
    case modelWithoutVision(provider: String, model: String)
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
        case .modelWithoutVision(let provider, let model):
            L10n.format("%@ 的 %@ 不支持图片输入，请在设置里换一个支持图片的模型。", provider, model)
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
