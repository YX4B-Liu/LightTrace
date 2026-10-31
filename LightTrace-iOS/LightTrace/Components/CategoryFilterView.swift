import SwiftUI

/// 横向滚动的轻量分类筛选条。
struct CategoryFilterView: View {
    @Binding var selection: CategoryFilter

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CategoryFilter.allCases) { filter in
                    Button(filter.localizedName) {
                        withAnimation(.easeInOut(duration: 0.18)) { selection = filter }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(selection == filter ? Color(uiColor: .systemBackground) : .primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(selection == filter ? Color.primary : Color(uiColor: .secondarySystemBackground))
                    .clipShape(Capsule())
                }
            }
            .padding(.horizontal)
        }
    }
}
