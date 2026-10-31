import SwiftUI

/// 集中管理语言和 Qwen API Key，避免在添加作品流程中混入全局设置。
struct SettingsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(AppLanguage.preferenceKey) private var languagePreference = AppLanguagePreference.system.rawValue
    @State private var apiKeyInput = ""
    @State private var hasStoredAPIKey = false
    @State private var statusMessage: String?

    private let qwenConsoleURL = URL(
        string: "https://bailian.console.aliyun.com/cn-beijing?tab=model#/model-market"
    )!

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // iPad 横屏时系统导航标题会贴在窗口最左侧，与居中的表单分离。
                // 将标题放回内容栏，横竖屏切换时始终与表单左边缘对齐。
                if usesCenteredIPadHeader {
                    Text("设置")
                        .font(.largeTitle.bold())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: 720)
                        .padding(.top, 24)
                        .padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                }

                settingsForm
            }
            .frame(maxWidth: .infinity)
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(usesCenteredIPadHeader ? "" : L10n.text("设置"))
            .navigationBarTitleDisplayMode(.large)
            .task { refreshKeyStatus() }
        }
    }

    private var settingsForm: some View {
        Form {
                Section("应用语言") {
                    Picker("应用语言", selection: $languagePreference) {
                        ForEach(AppLanguagePreference.allCases) { option in
                            Text(option.localizedName).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()

                    Text("选择“跟随系统”时，中文系统使用中文，其他系统使用英语。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Qwen API Key") {
                    SecureField(
                        L10n.text(hasStoredAPIKey ? "输入新 Key 以更新" : "输入 Qwen API Key"),
                        text: $apiKeyInput
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .privacySensitive()

                    Button(
                        L10n.text(hasStoredAPIKey ? "更新 API Key" : "保存到 Keychain"),
                        action: saveAPIKey
                    )
                    .disabled(apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if hasStoredAPIKey {
                        Label("API Key 已安全保存在本机 Keychain", systemImage: "checkmark.shield.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    if let statusMessage {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("如何添加 Qwen API Key") {
                    Text("1. 打开阿里云百炼模型市场并登录。")
                    Text("2. 创建或复制 DashScope API Key。")
                    Text("3. 返回此页面粘贴，然后点击“保存到 Keychain”。")

                    Link(destination: qwenConsoleURL) {
                        Label("打开 Qwen API Key 页面", systemImage: "arrow.up.right.square")
                    }

                    Text("密钥只保存在这台设备的 Keychain 中，不会写入作品数据库。分析照片时，压缩副本会发送到 Qwen Cloud。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("关于") {
                    LabeledContent("版本", value: versionText)
                }
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
    }

    /// 只改变 iPad 的宽屏排版；iPhone 与 Mac Catalyst 保持原有导航样式。
    private var usesCenteredIPadHeader: Bool {
        #if targetEnvironment(macCatalyst)
        false
        #else
        UIDevice.current.userInterfaceIdiom == .pad && horizontalSizeClass == .regular
        #endif
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "5.5"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "13"
        return "\(version) (\(build))"
    }

    private func refreshKeyStatus() {
        hasStoredAPIKey = KeychainStore.hasAPIKey
    }

    private func saveAPIKey() {
        do {
            try KeychainStore.saveAPIKey(apiKeyInput)
            apiKeyInput = ""
            hasStoredAPIKey = true
            statusMessage = L10n.text("API Key 已更新。")
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
