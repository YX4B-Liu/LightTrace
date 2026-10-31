import SwiftUI
import UIKit

struct WatchWorkDetailView: View {
    @EnvironmentObject private var store: WatchPortfolioStore
    let work: WatchPortfolioItem

    @State private var image: UIImage?

    private var currentWork: WatchPortfolioItem {
        store.works.first(where: { $0.id == work.id }) ?? work
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // 这里用的是同步过来的原图，不是缩略图。
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                    } else {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(.tertiary)
                            .frame(height: 150)
                            .overlay {
                                VStack(spacing: 6) {
                                    Image(systemName: "photo").foregroundStyle(.secondary)
                                    Text("原图传输中").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                Text(currentWork.title).font(.headline)
                if !currentWork.locationName.isEmpty {
                    Label(currentWork.locationName, systemImage: "mappin")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Label(currentWork.shootingDate.formatted(date: .abbreviated, time: .omitted), systemImage: "calendar")
                    .font(.caption).foregroundStyle(.secondary)

                Button {
                    store.toggleFavorite(currentWork)
                } label: {
                    Label(
                        currentWork.isFavorite ? "取消精选" : "设为精选",
                        systemImage: currentWork.isFavorite ? "star.fill" : "star"
                    )
                }
                .tint(currentWork.isFavorite ? .yellow : .accentColor)
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle("作品")
        .task(id: store.receivedImageCount) {
            image = store.fullImage(for: currentWork.id)
        }
    }
}
