import Foundation

/// 每家服务商对应设置页中的固定视觉模型。
enum AIProvider: String, CaseIterable, Identifiable, Sendable {
    case qwen
    case deepseek

    var id: String { rawValue }
    var displayName: String { self == .qwen ? "阿里云百炼 Qwen" : "DeepSeek" }

    var baseURL: URL {
        switch self {
        case .qwen: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")!
        case .deepseek: URL(string: "https://api.deepseek.com/chat/completions")!
        }
    }

    var modelID: String { self == .qwen ? "qwen3.6-flash" : "deepseek-flash" }
    var modelName: String { self == .qwen ? "Qwen3.6 Flash" : "DeepSeek V4.1 Flash" }

    var modelDetailKey: String {
        switch self {
        case .qwen: "支持图片理解，响应较快、按量计费。"
        case .deepseek: "支持图片理解（V4.1-Flash-1017），一张图最多计 1024 tokens。"
        }
    }

    var consoleURL: URL {
        switch self {
        case .qwen: URL(string: "https://bailian.console.aliyun.com/cn-beijing?tab=model#/model-market")!
        case .deepseek: URL(string: "https://platform.deepseek.com/api_keys")!
        }
    }

    // 保留既有 service/account，原先保存的 API Key 可继续使用。
    var keychainService: String { self == .qwen ? "com.lighttrace.qwen-cloud" : "com.lighttrace.deepseek-cloud" }
    var keychainAccount: String { self == .qwen ? "dashscope-api-key" : "deepseek-api-key" }
    var keyName: String { self == .qwen ? "DashScope API Key" : "DeepSeek API Key" }
}

enum AIConfiguration {
    private static let providerKey = "lighttrace.ai.provider"
    private static let modelKey = "lighttrace.ai.model"

    static var provider: AIProvider {
        UserDefaults.standard.string(forKey: providerKey).flatMap(AIProvider.init(rawValue:)) ?? .deepseek
    }

    static func select(provider: AIProvider) {
        UserDefaults.standard.set(provider.rawValue, forKey: providerKey)
        UserDefaults.standard.set(provider.modelID, forKey: modelKey)
    }

    /// 校正旧版模型偏好，供旧版本或既有设置继续读取。
    static func prepareDefaults() {
        let current = provider
        let defaults = UserDefaults.standard
        if defaults.string(forKey: providerKey) != current.rawValue ||
            defaults.string(forKey: modelKey) != current.modelID {
            select(provider: current)
        }
    }
}
