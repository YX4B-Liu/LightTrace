import Foundation

/// 云端视觉服务商目录。
///
/// 设计约束（来自项目交接文档）：
/// - 界面只认这一份目录，不把 URL / 模型 ID 散落在视图里；
/// - 只保留真正支持图片输入的模型，不写猜测出来的模型名；
/// - 所有服务商都走 OpenAI 兼容的 `chat/completions` 协议，差异集中在 baseURL、
///   模型 ID 和"思考模式"开关的字段名上。
enum AIProviderKind: String, CaseIterable, Identifiable, Sendable {
    case qwen
    case deepseek

    var id: String { rawValue }

    /// 品牌名不翻译，避免中英切换时出现两种叫法。
    var displayName: String {
        switch self {
        case .qwen: "阿里云百炼 Qwen"
        case .deepseek: "DeepSeek"
        }
    }
}

/// 一个具体的模型。`supportsVision` 决定它能不能用来分析照片。
struct AIModelOption: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let supportsVision: Bool
    /// 说明文案的本地化 key，展示时再翻译。
    let detailKey: String
}

struct AIProvider: Identifiable, Hashable, Sendable {
    let kind: AIProviderKind
    /// 完整的 chat/completions 地址，避免各处再拼路径。
    let baseURL: URL
    let models: [AIModelOption]
    /// 控制台页面：用户去这里申请或查看 Key。
    let consoleURL: URL
    /// Keychain 里区分服务商的 service 名与 account。
    let keychainService: String
    /// 5.3 起 Qwen 就用这个 account 名，保留它可让老 Key 继续生效。
    let keychainAccount: String
    /// 界面上怎么称呼这个 Key。
    let keyName: String

    var id: String { kind.rawValue }
    var displayName: String { kind.displayName }
    var defaultModel: AIModelOption { models[0] }
    var visionModels: [AIModelOption] { models.filter(\.supportsVision) }

    func model(id: String) -> AIModelOption? { models.first { $0.id == id } }
}

enum AIProviderCatalog {
    /// Qwen 沿用 5.3 起的 DashScope compatible-mode 地址与模型，现有 Key 可继续使用。
    static let qwen = AIProvider(
        kind: .qwen,
        baseURL: URL(string: "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")!,
        models: [
            AIModelOption(
                id: "qwen3.6-flash",
                displayName: "Qwen3.6 Flash",
                supportsVision: true,
                detailKey: "支持图片理解，响应较快、按量计费。"
            )
        ],
        consoleURL: URL(string: "https://bailian.console.aliyun.com/cn-beijing?tab=model#/model-market")!,
        keychainService: "com.lighttrace.qwen-cloud",
        keychainAccount: "dashscope-api-key",
        keyName: "DashScope API Key"
    )

    /// DeepSeek：按官方文档（2026-10），当前只有 `deepseek-flash`（V4.1-Flash-1017）支持图像理解；
    /// `deepseek-v4-pro` 明确不支持图片输入，仅可用于文本翻译。
    static let deepseek = AIProvider(
        kind: .deepseek,
        baseURL: URL(string: "https://api.deepseek.com/chat/completions")!,
        models: [
            AIModelOption(
                id: "deepseek-flash",
                displayName: "DeepSeek V4.1 Flash",
                supportsVision: true,
                detailKey: "支持图片理解（V4.1-Flash-1017），一张图最多计 1024 tokens。"
            ),
            AIModelOption(
                id: "deepseek-v4-pro",
                displayName: "DeepSeek V4 Pro",
                supportsVision: false,
                detailKey: "不支持图片输入，只能用于 AI 简介的文本翻译。"
            )
        ],
        consoleURL: URL(string: "https://platform.deepseek.com/api_keys")!,
        keychainService: "com.lighttrace.deepseek-cloud",
        keychainAccount: "deepseek-api-key",
        keyName: "DeepSeek API Key"
    )

    static let all: [AIProvider] = [qwen, deepseek]

    static func provider(kind: AIProviderKind) -> AIProvider {
        all.first { $0.kind == kind } ?? qwen
    }
}

/// 用户当前选择的「服务商 + 模型」。只存 UserDefaults 里的两个字符串，
/// 密钥依旧只在 Keychain（见 `KeychainStore`）。
enum AIConfiguration {
    private static let providerKey = "lighttrace.ai.provider"
    private static let modelKey = "lighttrace.ai.model"

    /// 默认 DeepSeek：v5.6 起不再让用户选模型，直接用它当前支持图片的型号。
    static var provider: AIProvider {
        let stored = UserDefaults.standard.string(forKey: providerKey) ?? ""
        return AIProviderCatalog.all.first { $0.kind.rawValue == stored } ?? AIProviderCatalog.deepseek
    }

    /// 界面上不再提供模型选择：这里始终解析成"当前服务商里第一个能看图的模型"。
    /// 这样即使旧版本存过 `deepseek-v4-pro`（不支持图片），也不会卡住分析功能。
    static var model: AIModelOption {
        let stored = UserDefaults.standard.string(forKey: modelKey) ?? ""
        if let candidate = provider.model(id: stored), candidate.supportsVision { return candidate }
        let resolved = provider.visionModels.first ?? provider.defaultModel
        // 旧版本可能存过不支持图片的模型（如 deepseek-v4-pro），顺手纠正，
        // 避免任何地方再读到那个值。
        if resolved.id != stored {
            UserDefaults.standard.set(resolved.id, forKey: modelKey)
        }
        return resolved
    }

    static var supportsVision: Bool { model.supportsVision }

    static func select(provider newProvider: AIProvider) {
        UserDefaults.standard.set(newProvider.kind.rawValue, forKey: providerKey)
        // 切换服务商后，模型跟随该服务商唯一的视觉模型。
        let visionModel = newProvider.visionModels.first ?? newProvider.defaultModel
        UserDefaults.standard.set(visionModel.id, forKey: modelKey)
    }

    /// 启动时落一次默认值：新装用户默认 DeepSeek 的视觉模型，旧用户非视觉模型会被纠正。
    static func prepareDefaults() {
        if UserDefaults.standard.string(forKey: providerKey) == nil {
            UserDefaults.standard.set(AIProviderCatalog.deepseek.kind.rawValue, forKey: providerKey)
        }
        _ = model
    }

    /// 当前服务商是否已配置可用的密钥。
    static var hasAPIKey: Bool {
        KeychainStore.hasAPIKey(for: provider)
    }
}
