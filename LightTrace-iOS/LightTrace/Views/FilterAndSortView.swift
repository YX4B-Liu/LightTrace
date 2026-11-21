import SwiftUI

struct FilterAndSortView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var viewModel: GalleryViewModel
    let availableTags: [String]
    let availableYears: [Int]

    var body: some View {
        NavigationStack {
            Form {
                Section("快速筛选") {
                    // 只给开关上绿色：其余控件保持系统默认（深色白、浅色黑）
                    Toggle("仅看精选作品", isOn: $viewModel.favoritesOnly)
                        .tint(.green)
                    Toggle("仅看 4 星及以上", isOn: $viewModel.fourStarsOnly)
                        .tint(.green)
                }

                Section("分类") {
                    Picker("作品分类", selection: $viewModel.category) {
                        ForEach(CategoryFilter.allCases) { item in
                            Text(item.localizedName).tag(item)
                        }
                    }
                }

                if !availableTags.isEmpty {
                    Section("标签") {
                        Picker("标签", selection: $viewModel.selectedTag) {
                            Text("全部标签").tag(String?.none)
                            ForEach(availableTags, id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    }
                }

                if !availableYears.isEmpty {
                    Section("拍摄年份") {
                        Picker("年份", selection: $viewModel.shootingYear) {
                            Text("全部年份").tag(Int?.none)
                            ForEach(availableYears, id: \.self) { Text(String($0)).tag(Optional($0)) }
                        }
                    }
                }

                Section("排序") {
                    Picker("排列依据", selection: sortOptionBinding) {
                        ForEach(GallerySortOption.allCases) { Text($0.localizedName).tag($0) }
                    }
                    Picker("排列方向", selection: $viewModel.sortDirection) {
                        ForEach(GallerySortDirection.allCases) { Text($0.localizedName).tag($0) }
                    }
                }

                Section {
                    Button("重置筛选", role: .destructive) { viewModel.resetFilters() }
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
            .navigationTitle("筛选与排序")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }

    private var sortOptionBinding: Binding<GallerySortOption> {
        Binding(get: { viewModel.sortOption }, set: viewModel.setSortOption)
    }
}
