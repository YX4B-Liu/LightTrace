import SwiftUI
import SwiftData

/// 网格中的作品卡片，统一使用 4:3 缩略图比例。
struct PhotoCardView: View {
    @Environment(\.modelContext) private var modelContext
    let work: PhotoWork
    @State private var posterImage: UIImage?
    @State private var isShowingShareSheet = false
    @State private var shareMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Color(uiColor: .tertiarySystemFill)
                StoredPhotoImage(id: work.id, data: work.thumbnailData ?? work.imageData, maxPixelSize: 600)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
            // 容器尺寸不依赖照片自身比例，异步加载后也不会撑出相邻网格。
            .aspectRatio(4 / 3, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if work.favoriteValue {
                    Image(systemName: "star.fill")
                        .font(.caption)
                        .foregroundStyle(.yellow)
                        .padding(7)
                        .background(.black.opacity(0.42), in: Circle())
                        .padding(6)
                }
            }

            Text(work.displayTitle)
                .font(.headline)
                .lineLimit(1)

            Label(work.locationName, systemImage: "mappin.and.ellipse")
                .lineLimit(1)

            HStack(spacing: 5) {
                Image(systemName: work.photoCategory.symbolName)
                Text(work.photoCategory.localizedName)
                Spacer(minLength: 2)
                if work.ratingValue > 0 {
                    Label("\(work.ratingValue)", systemImage: "star.fill")
                        .foregroundStyle(.yellow)
                } else {
                    Text(DateFormatterUtility.workDate.string(from: work.shootingDate))
                }
            }
            .lineLimit(1)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(9)
        .background(Color(uiColor: .secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task(id: work.id) { await backfillThumbnailIfNeeded() }
        // 长按作品：分享海报 / 保存原图
        .contextMenu {
            Button {
                sharePoster()
            } label: {
                Label("分享海报", systemImage: "square.and.arrow.up")
            }
            Button {
                saveOriginalToAlbum()
            } label: {
                Label("保存原图到相册", systemImage: "square.and.arrow.down")
            }
        }
        .sheet(isPresented: $isShowingShareSheet) {
            if let posterImage {
                ShareSheet(items: [posterImage])
                    .presentationDetents([.medium, .large])
            }
        }
        .alert("分享", isPresented: Binding(
            get: { shareMessage != nil },
            set: { if !$0 { shareMessage = nil } }
        )) {
            Button("好", role: .cancel) { shareMessage = nil }
        } message: {
            Text(shareMessage ?? "")
        }
    }

    /// 只在旧作品卡片真正进入屏幕时补缩略图，避免启动时批量处理。
    @MainActor
    private func sharePoster() {
        guard let poster = PosterRenderer.render(work: work) else {
            shareMessage = "海报生成失败。"
            return
        }
        posterImage = poster
        isShowingShareSheet = true
    }

    private func saveOriginalToAlbum() {
        Task { @MainActor in
            switch await PhotoLibrarySaver.saveOriginal(of: work) {
            case .saved: shareMessage = "原图已保存到系统相册。"
            case .denied: shareMessage = "没有相册写入权限。请到 设置 → 光迹 → 照片 中允许「添加照片」。"
            case .failed(let reason): shareMessage = "保存失败：\(reason)"
            }
        }
    }

    private func backfillThumbnailIfNeeded() async {
        guard work.thumbnailData == nil,
              await ThumbnailBackfillService.shared.claim(work.id) else { return }
        defer { Task { await ThumbnailBackfillService.shared.finish(work.id) } }

        let sourceData = work.imageData
        let thumbnail = await Task.detached(priority: .background) {
            ImageProcessor.prepareForStorage(
                data: sourceData,
                maxDimension: 600,
                compressionQuality: 0.70
            )
        }.value
        guard !Task.isCancelled, work.thumbnailData == nil, let thumbnail else { return }
        work.thumbnailData = thumbnail
        try? modelContext.save()
    }
}
