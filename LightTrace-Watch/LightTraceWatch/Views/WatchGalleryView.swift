import SwiftUI

/// Watch 首屏只承载“最近作品”和“精选”，避免复杂筛选及高频交互。
struct WatchGalleryView: View {
    @EnvironmentObject private var store: WatchPortfolioStore

    var body: some View {
        NavigationStack {
            List {
                if store.works.isEmpty {
                    ContentUnavailableView(
                        "等待 iPhone 同步",
                        systemImage: "iphone.and.arrow.forward",
                        description: Text("打开 iPhone 上的光迹后，最近作品会出现在这里。")
                    )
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
                }
            }
            .navigationTitle("光迹")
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
