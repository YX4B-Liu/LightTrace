import SwiftUI
import UIKit

/// Watch 首屏只承载“精选”和“最近作品”，避免复杂筛选及高频交互。
/// 图片来自本地落盘的原图，行内用降采样后的缩略图渲染，详情页看原图。
struct WatchGalleryView: View {
    @EnvironmentObject private var store: WatchPortfolioStore

    var body: some View {
        NavigationStack {
            List {
                if store.works.isEmpty {
                    WatchEmptyStateView()
                } else {
                    if !store.favorites.isEmpty {
                        Section("精选") {
                            ForEach(store.favorites) { work in
                                NavigationLink(value: work) { WatchWorkRow(work: work) }
                            }
                        }
                    }
                    Section("最近作品") {
                        ForEach(store.works) { work in
                            NavigationLink(value: work) { WatchWorkRow(work: work) }
                        }
                    }
                    Section {
                        Text(statusText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("光迹")
            // 向下轻拉即让 iPhone 回推一次清单与新增原图。
            .refreshable { store.requestSync() }
            .navigationDestination(for: WatchPortfolioItem.self) { WatchWorkDetailView(work: $0) }
        }
    }

    private var statusText: String {
        var parts = ["原图 \(store.receivedImageCount)/\(store.works.count)"]
        if let lastUpdated = store.lastUpdated {
            parts.append("更新于 \(lastUpdated.formatted(date: .omitted, time: .shortened))")
        }
        return parts.joined(separator: " · ")
    }
}

private struct WatchWorkRow: View {
    @EnvironmentObject private var store: WatchPortfolioStore
    let work: WatchPortfolioItem

    var body: some View {
        HStack(spacing: 10) {
            WatchRowThumbnail(work: work)
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(work.title).lineLimit(1)
                if !work.locationName.isEmpty {
                    Text(work.locationName).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if work.isFavorite { Image(systemName: "star.fill").foregroundStyle(.yellow).font(.caption) }
        }
    }
}

/// 行内小图：由原图现场降采样，避免把整张原图读进手表内存。
private struct WatchRowThumbnail: View {
    @EnvironmentObject private var store: WatchPortfolioStore
    let work: WatchPortfolioItem
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.tertiary)
                    .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        // 收到新图后计数变化，触发重新取图。
        .task(id: store.receivedImageCount) {
            image = store.thumbnail(for: work.id)
        }
    }
}

/// watchOS 9 起没有系统 `ContentUnavailableView`，这里手写等价空状态。
private struct WatchEmptyStateView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone.and.arrow.forward")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
            Text("等待 iPhone 同步")
                .font(.headline)
            Text("打开 iPhone 上的光迹后，作品与原图会出现在这里。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .listRowBackground(Color.clear)
    }
}
