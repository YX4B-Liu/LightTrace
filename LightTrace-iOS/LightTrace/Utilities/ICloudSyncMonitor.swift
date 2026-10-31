import Foundation
import Combine
import CloudKit
import CoreData

/// 监听 SwiftData 底层 CloudKit 导入/导出事件，为界面提供类似“照片”App 的同步状态。
/// CloudKit 不公开精确的上传百分比，因此这里只展示真实的同步阶段，避免误导用户。
@MainActor
final class ICloudSyncMonitor: ObservableObject {
    static let shared = ICloudSyncMonitor()

    enum State: Equatable {
        case idle
        case preparing
        case uploading
        case downloading
        case synced(Date)
        case unavailable(String)
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    private let containerIdentifier = "iCloud.com.Junwei-Liu.LightTrace"
    private var observer: NSObjectProtocol?
    private var activeEvents: [UUID: NSPersistentCloudKitContainer.EventType] = [:]
    private var hideCompletionTask: Task<Void, Never>?
    private var cloudStoreEnabled = false

    private init() {}

    private func startObservingIfNeeded() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                self?.handle(notification)
            }
        }
    }

    private func stopObserving() {
        guard let observer else { return }
        NotificationCenter.default.removeObserver(observer)
        self.observer = nil
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        hideCompletionTask?.cancel()
    }

    /// App 建立持久化容器后调用。本地版本保持静默，不显示无意义的同步警告。
    func configure(cloudStoreEnabled: Bool) {
        self.cloudStoreEnabled = cloudStoreEnabled
        guard cloudStoreEnabled else {
            stopObserving()
            hideCompletionTask?.cancel()
            activeEvents.removeAll()
            state = .idle
            return
        }
        startObservingIfNeeded()
        refreshAccountStatus()
    }

    /// 检查当前设备是否已登录并允许使用 iCloud，不会读取用户的其他 iCloud 数据。
    func refreshAccountStatus() {
        guard cloudStoreEnabled else { return }

        Task {
            do {
                let status = try await CKContainer(identifier: containerIdentifier).accountStatus()
                guard activeEvents.isEmpty else { return }

                switch status {
                case .available:
                    if case .unavailable = state { state = .idle }
                case .noAccount:
                    state = .unavailable(L10n.text("请登录 iCloud 以同步作品"))
                case .restricted:
                    state = .unavailable(L10n.text("此设备限制了 iCloud 同步"))
                case .couldNotDetermine:
                    state = .unavailable(L10n.text("暂时无法确认 iCloud 状态"))
                case .temporarilyUnavailable:
                    state = .unavailable(L10n.text("iCloud 暂时不可用，稍后会自动重试"))
                @unknown default:
                    state = .unavailable(L10n.text("暂时无法确认 iCloud 状态"))
                }
            } catch {
                guard activeEvents.isEmpty else { return }
                state = .unavailable(L10n.text("iCloud 暂时不可用，作品仍保存在本机"))
            }
        }
    }

    private func handle(_ notification: Notification) {
        guard cloudStoreEnabled,
              let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event else { return }

        hideCompletionTask?.cancel()

        if event.endDate == nil {
            activeEvents[event.identifier] = event.type
            updateStateForActiveEvents()
            return
        }

        activeEvents.removeValue(forKey: event.identifier)

        if !event.succeeded || event.error != nil {
            state = failureState(for: event.error)
            return
        }

        if activeEvents.isEmpty {
            let completionDate = Date()
            state = .synced(completionDate)
            hideCompletionTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled,
                      self?.activeEvents.isEmpty == true,
                      self?.state == .synced(completionDate) else { return }
                self?.state = .idle
            }
        } else {
            updateStateForActiveEvents()
        }
    }

    private func updateStateForActiveEvents() {
        // 同时存在多个事件时，优先显示用户最关心的上传，其次是下载和初始化。
        if activeEvents.values.contains(where: { $0 == .export }) {
            state = .uploading
        } else if activeEvents.values.contains(where: { $0 == .import }) {
            state = .downloading
        } else {
            state = .preparing
        }
    }

    private func failureState(for error: Error?) -> State {
        let nsError = error as NSError?
        if nsError?.domain == NSCocoaErrorDomain, nsError?.code == 134_400 {
            return .unavailable(L10n.text("请登录 iCloud 以同步作品"))
        }
        if let cloudError = error as? CKError, cloudError.code == .notAuthenticated {
            return .unavailable(L10n.text("请登录 iCloud 以同步作品"))
        }
        return .failed(L10n.text("iCloud 同步未完成，系统稍后会自动重试"))
    }
}
