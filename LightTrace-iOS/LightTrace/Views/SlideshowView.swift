import SwiftUI
import SwiftData

/// 以低频自动切换的方式播放本地照片；离开页面后任务会自动取消。
struct SlideshowView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \PhotoWork.shootingDate, order: .forward) private var works: [PhotoWork]
    let isActive: Bool

    @State private var navigationPath = NavigationPath()
    @State private var currentIndex = 0
    @State private var isPlaying = true
    @State private var playbackRevision = 0
    @State private var loadedImageID: UUID?
    @State private var loadedImageSize: CGSize?

    private var currentWork: PhotoWork? {
        guard works.indices.contains(currentIndex) else { return works.first }
        return works[currentIndex]
    }

    private var interval: Duration {
        let processInfo = ProcessInfo.processInfo
        if processInfo.isLowPowerModeEnabled { return .seconds(9) }
        switch processInfo.thermalState {
        case .serious, .critical: return .seconds(10)
        case .fair: return .seconds(7)
        case .nominal: return .seconds(5)
        @unknown default: return .seconds(7)
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            Group {
                if let work = currentWork {
                    GeometryReader { proxy in
                        slideshowContent(work: work, size: proxy.size)
                    }
                } else {
                    ContentUnavailableView {
                        Label("还没有可播放的作品", systemImage: "play.rectangle")
                    } description: {
                        Text("添加照片后，这里会自动生成本地幻灯片。")
                    }
                }
            }
            // 详情页打开后，底层幻灯片不再参与辅助功能或误接收快速点击。
            .accessibilityHidden(!navigationPath.isEmpty)
            .navigationTitle("视频")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: PhotoWork.self) { PhotoDetailView(work: $0) }
            // 幻灯片背景固定为黑色，因此导航栏固定使用浅色内容。
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .task(id: PlaybackState(
                isPlaying: isPlaying,
                count: works.count,
                scenePhase: scenePhase,
                isActive: isActive,
                isShowingDetail: !navigationPath.isEmpty,
                revision: playbackRevision
            )) {
                guard isActive, isPlaying, works.count > 1,
                      scenePhase == .active, navigationPath.isEmpty else { return }
                while !Task.isCancelled {
                    do { try await Task.sleep(for: interval) }
                    catch { return }
                    advance(resetAutomaticDelay: false)
                }
            }
            .onChange(of: works.count) { _, count in
                if count == 0 || currentIndex >= count { currentIndex = 0 }
            }
        }
    }

    /// 照片与黑色留白使用两个独立按钮，避免整屏点击都被误判为查看详情。
    private func slideshowContent(work: PhotoWork, size: CGSize) -> some View {
        let photoSize = fittedPhotoSize(for: work, in: size)

        return ZStack {
            Button { advance(resetAutomaticDelay: true) } label: {
                Color.black.ignoresSafeArea()
            }
            .buttonStyle(.plain)
            .disabled(works.count < 2)
            .accessibilityLabel("下一张照片")

            Button {
                // 切换动画期间也始终读取点击瞬间的当前作品，避免进入上一张详情。
                if let activeWork = currentWork { navigationPath.append(activeWork) }
            } label: {
                StoredPhotoImage(
                    id: work.id,
                    data: work.imageData,
                    maxPixelSize: 2_000,
                    contentMode: .fit,
                    onImageLoaded: { image in
                        loadedImageID = work.id
                        loadedImageSize = image.size
                    }
                )
                .frame(width: photoSize.width, height: photoSize.height)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(work.id)
            .transition(.opacity)
            .accessibilityLabel(L10n.format("查看“%@”详情", work.displayTitle))
        }
        .overlay(alignment: .bottom) { informationOverlay(for: work) }
        .overlay(alignment: .topTrailing) {
            if works.count > 1 {
                Button { isPlaying.toggle() } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.58), in: Circle())
                }
                .foregroundStyle(.white)
                .buttonStyle(.plain)
                .padding(16)
                .accessibilityLabel(L10n.text(isPlaying ? "暂停" : "播放"))
            }
        }
        .background(Color.black.ignoresSafeArea())
    }

    private func informationOverlay(for work: PhotoWork) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(work.displayTitle)
                .font(.title2.bold())
            HStack(spacing: 14) {
                Label(work.locationName, systemImage: "mappin.and.ellipse")
                Label(work.photoCategory.localizedName, systemImage: work.photoCategory.symbolName)
            }
            Text(DateFormatterUtility.workDate.string(from: work.shootingDate))
            if !work.story.isEmpty {
                Text(work.story).lineLimit(2)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.white)
        .frame(maxWidth: 720, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            LinearGradient(
                colors: [.clear, .black.opacity(0.82)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        // 信息只负责展示，点击会自然落到照片或其旁边的留白区域。
        .allowsHitTesting(false)
    }

    private func fittedPhotoSize(for work: PhotoWork, in container: CGSize) -> CGSize {
        let sourceSize: CGSize
        if loadedImageID == work.id, let loadedImageSize,
           loadedImageSize.width > 0, loadedImageSize.height > 0 {
            sourceSize = loadedImageSize
        } else if let width = work.pixelWidth, let height = work.pixelHeight,
                  width > 0, height > 0 {
            sourceSize = CGSize(width: width, height: height)
        } else {
            sourceSize = CGSize(width: 4, height: 3)
        }

        let scale = min(container.width / sourceSize.width, container.height / sourceSize.height)
        return CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
    }

    private func advance(resetAutomaticDelay: Bool) {
        guard works.count > 1 else { return }
        if resetAutomaticDelay { playbackRevision &+= 1 }
        withAnimation(.easeInOut(duration: 0.8)) {
            currentIndex = (currentIndex + 1) % works.count
        }
    }
}

private struct PlaybackState: Equatable {
    let isPlaying: Bool
    let count: Int
    let scenePhase: ScenePhase
    let isActive: Bool
    let isShowingDetail: Bool
    let revision: Int
}
