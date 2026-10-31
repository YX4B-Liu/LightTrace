import SwiftUI
import SwiftData

/// App 入口：统一配置本地 SwiftData 数据库。
@main
struct LightTraceApp: App {
    @Environment(\.scenePhase) private var scenePhase
    /// Personal Team 暂不支持 CloudKit。以后开通开发者计划后改为 true，并恢复 Target 的 iCloud 能力即可。
    private static let iCloudSyncEnabled = false
    private static let cloudContainerIdentifier = "iCloud.com.Junwei-Liu.LightTrace"
    private let modelContainer: ModelContainer

    init() {
        // 监听器在本地模式保持静默；以后恢复 CloudKit 时无需重写界面。
        // 云端 AI 的默认服务商与模型在这里落一次，避免各处读到空值。
        AIConfiguration.prepareDefaults()
        _ = ICloudSyncMonitor.shared
        let result = Self.makeModelContainer()
        modelContainer = result.container
        ICloudSyncMonitor.shared.configure(cloudStoreEnabled: result.cloudStoreEnabled)
        // Watch 只接收小型快照，本地模式同样可用，不依赖 CloudKit。
        WatchPortfolioSync.shared.start(with: modelContainer)
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                // 回到前台时补一次手表同步：WatchConnectivity 在后台不会持续推送。
                .onChange(of: scenePhase) { _, newPhase in
                    guard newPhase == .active else { return }
                    WatchPortfolioSync.shared.handleAppActive()
                }
        }
        .modelContainer(modelContainer)
    }

    /// 当前固定使用本地 SwiftData；CloudKit 分支保留，方便以后恢复多设备同步。
    private static func makeModelContainer() -> (container: ModelContainer, cloudStoreEnabled: Bool) {
        let schema = Schema([PhotoWork.self])

        if iCloudSyncEnabled {
            let cloudConfiguration = ModelConfiguration(
                schema: schema,
                cloudKitDatabase: .private(cloudContainerIdentifier)
            )
            do {
                return (try ModelContainer(for: schema, configurations: [cloudConfiguration]), true)
            } catch {
                #if DEBUG
                print("CloudKit 暂不可用，使用本地 SwiftData：\(error.localizedDescription)")
                #endif
            }
        }

        let localConfiguration = ModelConfiguration(
            schema: schema,
            cloudKitDatabase: .none
        )
        do {
            return (try ModelContainer(for: schema, configurations: [localConfiguration]), false)
        } catch {
            fatalError("无法打开 LightTrace 数据库：\(error.localizedDescription)")
        }
    }
}
