import SwiftUI
import UIKit

struct WatchWorkDetailView: View {
    @EnvironmentObject private var store: WatchPortfolioStore
    let work: WatchPortfolioItem

    private var currentWork: WatchPortfolioItem {
        store.works.first(where: { $0.id == work.id }) ?? work
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                WatchThumbnail(data: currentWork.thumbnailData)
                    .frame(maxWidth: .infinity)
                    .frame(height: 145)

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
    }
}

struct WatchThumbnail: View {
    let data: Data?

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.tertiary)
                    .overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
