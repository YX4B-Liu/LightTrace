import SwiftUI

struct ActiveFilterSummaryView: View {
    let viewModel: GalleryViewModel
    let reset: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
            Text(L10n.format(
                "已启用 %d 项筛选 · %@",
                viewModel.activeFilterCount,
                viewModel.sortOption.localizedName
            ))
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("重置", action: reset)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemBackground))
    }
}
