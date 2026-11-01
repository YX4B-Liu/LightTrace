import SwiftUI

/// 集中管理语言、云端 AI 服务商与 Apple Watch 同步，避免这些全局设置混进作品流程。
struct SettingsView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @AppStorage(AppLanguage.preferenceKey) private var languagePreference = AppLanguagePreference.system.rawValue
    @AppStorage(WatchPortfolioSync.autoSyncDefaultsKey) private var autoSyncEnabled = true

    @ObservedObject private var watchSync = WatchPortfolioSync.shared

    @State private var providerKind: AIProviderKind = AIConfiguration.provider.kind
    @State private var apiKeyInput = ""
    @State private var hasStoredAPIKey = false
    @State private var statusMessage: String?
    @State private var isVerifyingKey = false
    @State private var keyVerification: KeyVerification = .idle

    private enum KeyVerification: Equatable {
        case idle, verifying, valid, invalid(String)
    }

    private var provider: AIProvider { AIProviderCatalog.provider(kind: providerKind) }
    /// 模型不再让用户挑：始终用当前服务商里能看图的那个。
    private var model: AIModelOption { provider.visionModels.first ?? provider.defaultModel }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // iPad 横屏时系统导航标题会贴在窗口最左侧，与居中的表单分离。
                // 将标题放回内容栏，横竖屏切换时始终与表单左边缘对齐。
                if usesCenteredIPadHeader {
                    Text(L10n.text("设置"))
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
            languageSection
            // 同步按钮放在靠前的位置：作品变化后用户第一反应是来设置里点一下。
            watchSection
            aiSection
            keySection
            providerHelpSection
            aboutSection
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    // MARK: - 语言

    private var languageSection: some View {
        Section(L10n.text("应用语言")) {
            Picker(L10n.text("应用语言"), selection: $languagePreference) {
                ForEach(AppLanguagePreference.allCases) { option in
                    Text(option.localizedName).tag(option.rawValue)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()

            Text(L10n.text("选择“跟随系统”时，中文系统使用中文，其他系统使用英语。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - AI 服务商

    private var aiSection: some View {
        Section {
            Picker(L10n.text("服务商"), selection: $providerKind) {
                ForEach(AIProviderKind.allCases) { kind in
                    Text(AIProviderCatalog.provider(kind: kind).displayName).tag(kind)
                }
            }
            .onChange(of: providerKind) { _, newValue in
                let newProvider = AIProviderCatalog.provider(kind: newValue)
                AIConfiguration.select(provider: newProvider)
                apiKeyInput = ""
                statusMessage = nil
                keyVerification = .idle
                refreshKeyStatus()
            }

            LabeledContent(L10n.text("模型")) {
                Text(model.displayName)
            }

            Text(L10n.text(model.detailKey))
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text(L10n.text("AI 识别"))
        } footer: {
            Text(L10n.text("照片只在你主动点击识别时上传，发送的是长边 1024 像素的压缩副本；本地 Vision 识别始终可用，不依赖网络。"))
        }
    }

    // MARK: - 密钥

    private var keySection: some View {
        Section {
            SecureField(
                L10n.text(hasStoredAPIKey ? "输入新 Key 以更新" : "输入 API Key"),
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
                Label(L10n.text("API Key 已安全保存在本机 Keychain"), systemImage: "checkmark.shield.fill")
                    .font(.caption)
                    .foregroundStyle(.green)

                // 存进去不等于能用：这次就是 Key 无效才发现，所以给一个当场验证的入口。
                Button {
                    Task { await verifyStoredKey() }
                } label: {
                    HStack {
                        Text(L10n.text("验证 Key 是否可用"))
                        Spacer()
                        if isVerifyingKey { ProgressView() }
                    }
                }
                .disabled(isVerifyingKey)

                switch keyVerification {
                case .idle, .verifying:
                    EmptyView()
                case .valid:
                    Label(L10n.text("Key 可用，已成功连接服务商"), systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                case .invalid(let message):
                    Label(message, systemImage: "xmark.octagon.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(provider.keyName)
        } footer: {
            Text(L10n.text("密钥只保存在这台设备的 Keychain 中，不会写入作品数据库，也不会出现在日志里。"))
        }
    }

    // MARK: - 配置帮助

    private var providerHelpSection: some View {
        Section(L10n.format("如何配置 %@", provider.displayName)) {
            Text(L10n.format("1. 打开 %@ 控制台并登录。", provider.displayName))
            Text(L10n.format("2. 创建或复制 %@。", provider.keyName))
            Text(L10n.text("3. 回到此页面粘贴，然后点击“保存到 Keychain”。"))

            Link(destination: provider.consoleURL) {
                Label(L10n.format("打开 %@ 控制台", provider.displayName), systemImage: "arrow.up.right.square")
            }

            Text(L10n.text("切换服务商不会删除已保存的 Key：每个服务商在本机 Keychain 里各存一条。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Apple Watch

    private var watchSection: some View {
        Section {
            // 根视图设了 .tint(.primary)，开关打开时会变成"白底白钮"，这里显式给一个能看清的颜色。
            Toggle(L10n.text("自动同步"), isOn: $autoSyncEnabled)
                .tint(.green)

            LabeledContent(L10n.text("上次同步")) {
                Text(lastSyncText)
            }

            Button {
                watchSync.syncNow()
            } label: {
                HStack {
                    Text(L10n.text("立即同步"))
                    Spacer()
                    if watchSync.status == .syncing {
                        ProgressView()
                    }
                }
            }
            .disabled(watchSync.status == .syncing)

            // 真实进度：分母是本轮需要送达的张数，分子是已经确认送达的张数。
            if watchSync.syncTotal > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: watchSync.syncProgress)
                        .progressViewStyle(.linear)
                        .tint(.green)
                    HStack {
                        Text(L10n.text("原图上传进度"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(watchSync.syncCompleted)/\(watchSync.syncTotal)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            if let watchStatusText {
                Text(watchStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.text("Apple Watch"))
        } footer: {
            Text(L10n.text("同步会把全部作品的原始照片发送到手表，不压缩、不裁剪；摄影故事与 AI 简介仍只留在 iPhone。首次同步照片较多时请保持 iPhone 在前台，之后只传输有变化的照片。也可以在手表上向下轻拉请求同步。"))
        }
    }

    private var lastSyncText: String {
        guard let lastSyncedAt = watchSync.lastSyncedAt else { return L10n.text("尚未同步") }
        return lastSyncedAt.formatted(date: .abbreviated, time: .shortened)
    }

    private var watchStatusText: String? {
        switch watchSync.status {
        case .idle:
            return watchSync.isWatchReachable
                ? L10n.text("手表当前可达。")
                : L10n.text("打开手表上的光迹后，同步会立即送达。")
        case .unsupported:
            return L10n.text("此设备不支持与 Apple Watch 同步。")
        case .syncing:
            return L10n.text("正在同步…")
        case .sent(let count, let images):
            return images > 0
                ? L10n.format("已同步 %d 件作品，新传 %d 张原图。", count, images)
                : L10n.format("已同步 %d 件作品（原图均已是最新）。", count)
        case .failed(let message):
            return L10n.format("同步失败：%@", message)
        }
    }

    // MARK: - 关于

    private var aboutSection: some View {
        Section(L10n.text("关于")) {
            LabeledContent(L10n.text("版本"), value: versionText)

            Text(L10n.text("AI 只负责描述与建议：标题、分类、标签、简介都可以改，摄影故事永远以你写的为准。"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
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
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "5.7.1"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "16"
        return "\(version) (\(build))"
    }

    private func refreshKeyStatus() {
        hasStoredAPIKey = KeychainStore.hasAPIKey(for: provider)
    }

    @MainActor
    private func verifyStoredKey() async {
        let storedKey = (try? KeychainStore.loadAPIKey(for: provider)) ?? nil
        guard let key = storedKey, !key.isEmpty else {
            keyVerification = .invalid(L10n.text("尚未保存 API Key。"))
            return
        }
        isVerifyingKey = true
        keyVerification = .verifying
        do {
            try await AIVisionService.verifyKey(apiKey: key, provider: provider, model: model)
            keyVerification = .valid
        } catch {
            keyVerification = .invalid(error.localizedDescription)
        }
        isVerifyingKey = false
    }

    private func saveAPIKey() {
        do {
            try KeychainStore.saveAPIKey(apiKeyInput, for: provider)
            apiKeyInput = ""
            hasStoredAPIKey = true
            keyVerification = .idle
            statusMessage = L10n.text("API Key 已更新。")
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}
