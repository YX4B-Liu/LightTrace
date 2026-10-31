import SwiftUI

/// 地图标记选中后显示的紧凑信息卡。
struct LocationInfoCard: View {
    let work: PhotoWork
    let closeAction: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            StoredPhotoImage(id: work.id, data: work.thumbnailData ?? work.imageData, maxPixelSize: 240)
            .frame(width: 88, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(work.displayTitle).font(.headline).lineLimit(1)
                Label(work.locationName, systemImage: "mappin")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                NavigationLink(value: work) { Text("查看详情").font(.subheadline.weight(.semibold)) }
            }
            Spacer()
            Button(action: closeAction) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
            .accessibilityLabel("关闭信息卡")
        }
        .padding(12)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 5)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
        .padding(.bottom)
    }
}
