import SwiftUI

/// Watch 首屏只承载“最近作品”和“精选”，避免复杂筛选及高频交互。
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
                            ForEach(store.favorites.prefix(4)) { work in
                                NavigationLink(value: work) { WatchWorkRow(work: work) }
                            }
                        }
                    }
                    Section("最近作品") {
                        ForEach(store.works) { work in
                            NavigationLink(value: work) { WatchWorkRow(work: work) }
                        }
                    }
                    if let lastUpdated = store.lastUpdated {
                        Section {
                            Text("更新于 \(lastUpdated.formatted(date: .omitted, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("光迹")
            // 用户想立刻看到新照片时，向下轻拉即可让 iPhone 回推一次快照。
            .refreshable { store.requestSync() }
            .navigationDestination(for: WatchPortfolioItem.self) { WatchWorkDetailView(work: $0) }
        }
    }
}

private struct WatchWorkRow: View {
    let work: WatchPortfolioItem

    var body: some View {
        HStack(spacing: 10) {
            WatchThumbnail(data: work.thumbnailData)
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


/// watchOS 9 起没有系统 `ContentUnavailableView`，这里手写等价空状态，
/// 保持与系统观感一致的层级：图标 → 标题 → 说明。
private struct WatchEmptyStateView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone.and.arrow.forward")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
            Text("等待 iPhone 同步")
                .font(.headline)
            Text("打开 iPhone 上的光迹后，最近作品会出现在这里。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .listRowBackground(Color.clear)
    }
}
