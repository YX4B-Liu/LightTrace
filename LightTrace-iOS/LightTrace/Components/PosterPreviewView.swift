import SwiftUI

/// 分享前先看海报：确认版式再决定发出去。
struct PosterPreviewView: View {
    let poster: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingShareSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                Image(uiImage: poster)
                    .resizable()
                    .scaledToFit()
                    .padding(20)
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
            }
            .navigationTitle("海报预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        isShowingShareSheet = true
                    } label: {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .sheet(isPresented: $isShowingShareSheet) {
                ShareSheet(items: [poster])
                    .presentationDetents([.medium, .large])
            }
        }
    }
}
