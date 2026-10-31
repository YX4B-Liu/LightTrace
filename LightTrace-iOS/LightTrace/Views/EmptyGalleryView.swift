import SwiftUI

/// 数据为空时给出明确行动入口。
struct EmptyGalleryView: View {
    let addAction: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("还没有摄影作品", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("添加你的第一张照片，记录它背后的地点与故事。")
        } actions: {
            Button("添加作品", action: addAction)
                .buttonStyle(.borderedProminent)
                .tint(.primary)
                .foregroundStyle(Color(uiColor: .systemBackground))
        }
    }
}
