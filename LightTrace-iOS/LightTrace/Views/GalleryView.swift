import SwiftUI
import SwiftData

/// 作品首页：查询 SwiftData、筛选，并导航到详情页。
struct GalleryView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: \PhotoWork.createdAt, order: .reverse) private var works: [PhotoWork]
    @State private var viewModel = GalleryViewModel()
    @State private var isAddingPhoto = false
    @State private var isShowingFilters = false
    @State private var isSelecting = false
    @State private var selectedWorkIDs: Set<UUID> = []
    @State private var showBatchDeleteConfirmation = false
    @StateObject private var syncMonitor = ICloudSyncMonitor.shared

    /// iPhone 保持原来的两列；iPad 和 Mac 根据可用宽度自动增加列数。
    private var columns: [GridItem] {
        if horizontalSizeClass == .compact {
            return [
                GridItem(.flexible(), spacing: 12, alignment: .top),
                GridItem(.flexible(), spacing: 12, alignment: .top)
            ]
        }
        return [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 16, alignment: .top)]
    }

    private var availableTags: [String] {
        TagRules.unique(works.flatMap(\.tagList)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var availableYears: [Int] {
        Array(Set(works.map { Calendar.current.component(.year, from: $0.shootingDate) })).sorted(by: >)
    }

    /// 不把图片二进制数据纳入签名；作品信息、精选状态或缩略图变化时才同步给 Watch。
    private var watchSyncSignature: Int {
        var hasher = Hasher()
        for work in works {
            hasher.combine(work.id)
            hasher.combine(work.title)
            hasher.combine(work.locationName)
            hasher.combine(work.shootingDate)
            hasher.combine(work.category)
            hasher.combine(work.favoriteValue)
            hasher.combine(work.ratingValue)
            hasher.combine(work.thumbnailData?.count ?? work.imageData.count)
        }
        return hasher.finalize()
    }

    private var categoryBinding: Binding<CategoryFilter> {
        Binding(get: { viewModel.category }, set: { viewModel.category = $0 })
    }

    var body: some View {
        // 每次 UI 更新只计算一次结果，避免同一轮 body 内重复 filter/sort。
        let displayedWorks = viewModel.results(from: works)
        NavigationStack {
            VStack(spacing: 0) {
                HStack {
                    Text("记录光线经过的地方")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.bottom, 8)

                ICloudSyncStatusView(state: syncMonitor.state)
                    .animation(.easeInOut(duration: 0.2), value: syncMonitor.state)

                Group {
                    if works.isEmpty {
                        EmptyGalleryView { isAddingPhoto = true }
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                CategoryFilterView(selection: categoryBinding)

                                if viewModel.hasActiveFilters {
                                    ActiveFilterSummaryView(viewModel: viewModel) {
                                        withAnimation { viewModel.resetFilters() }
                                    }
                                }

                                if displayedWorks.isEmpty {
                                    emptyResultsView
                                        .frame(maxWidth: .infinity)
                                        .padding(.top, 80)
                                } else {
                                    LazyVGrid(columns: columns, spacing: horizontalSizeClass == .compact ? 12 : 16) {
                                        ForEach(displayedWorks) { work in
                                            if isSelecting {
                                                Button { toggleSelection(for: work) } label: {
                                                    ZStack(alignment: .topTrailing) {
                                                        PhotoCardView(work: work)
                                                        Image(systemName: selectedWorkIDs.contains(work.id)
                                                              ? "checkmark.circle.fill" : "circle")
                                                            .font(.title2)
                                                            .foregroundStyle(selectedWorkIDs.contains(work.id) ? .blue : .white)
                                                            .background(.black.opacity(0.25), in: Circle())
                                                            .padding(8)
                                                    }
                                                    .overlay {
                                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                            .stroke(selectedWorkIDs.contains(work.id) ? Color.blue : .clear, lineWidth: 3)
                                                    }
                                                }
                                                .buttonStyle(.plain)
                                            } else {
                                                NavigationLink(value: work) { PhotoCardView(work: work) }
                                                    .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, horizontalSizeClass == .compact ? 16 : 24)
                                }
                            }
                            .padding(.vertical)
                        }
                    }
                }
            }
            .navigationTitle("光迹")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !works.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(L10n.text(isSelecting ? "完成" : "选择")) {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isSelecting.toggle()
                                if !isSelecting { selectedWorkIDs.removeAll() }
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if !isSelecting {
                        HStack {
                            Menu {
                                ForEach(GallerySortOption.allCases) { option in
                                    Button {
                                        viewModel.selectSortOption(option)
                                    } label: {
                                        if option == viewModel.sortOption {
                                            Label(option.localizedName, systemImage: viewModel.sortDirection.symbolName)
                                        } else {
                                            Text(option.localizedName)
                                        }
                                    }
                                }
                            } label: {
                                Label("排列顺序", systemImage: "arrow.up.arrow.down")
                            }
                            .menuOrder(.fixed)
                            .accessibilityValue(
                                "\(viewModel.sortOption.localizedName)，\(viewModel.sortDirection.localizedName)"
                            )
                            .accessibilityHint("再次点击当前项目切换升降序")

                            Button { isShowingFilters = true } label: {
                                Label("筛选与排序", systemImage: viewModel.hasActiveFilters
                                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                            }
                            Button { isAddingPhoto = true } label: {
                                Label("添加作品", systemImage: "plus")
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting {
                    HStack {
                        Text(L10n.format("已选择 %d 项", selectedWorkIDs.count))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("删除", role: .destructive) {
                            showBatchDeleteConfirmation = true
                        }
                        .disabled(selectedWorkIDs.isEmpty)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 12)
                    .background(Color(uiColor: .secondarySystemBackground))
                }
            }
            .navigationDestination(for: PhotoWork.self) { PhotoDetailView(work: $0) }
            .sheet(isPresented: $isAddingPhoto) { AddPhotoView() }
            .sheet(isPresented: $isShowingFilters) {
                FilterAndSortView(
                    viewModel: viewModel,
                    availableTags: availableTags,
                    availableYears: availableYears
                )
            }
            .searchable(
                text: $viewModel.searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索标题、地点、故事或标签"
            )
            .task(id: viewModel.searchText) {
                // 短暂防抖，连续输入时不会对整个作品数组逐字符重复搜索。
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled else { return }
                viewModel.commitSearchText()
            }
            .confirmationDialog(
                L10n.format("确定删除选中的 %d 件作品吗？", selectedWorkIDs.count),
                isPresented: $showBatchDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive, action: deleteSelectedWorks)
                Button("取消", role: .cancel) {}
            } message: {
                Text("照片和作品信息将从本机永久删除，此操作无法撤销。")
            }
            .onChange(of: viewModel.selectionSignature) { _, _ in selectedWorkIDs.removeAll() }
            .task(id: watchSyncSignature) {
                // applicationContext 会合并为最后一次快照，不为每次编辑创建额外传输。
                WatchPortfolioSync.shared.updateSnapshot(works: works)
            }
        }
    }

    @ViewBuilder
    private var emptyResultsView: some View {
        if !viewModel.trimmedSearchText.isEmpty {
            ContentUnavailableView {
                Label("没有找到作品", systemImage: "magnifyingglass")
            } description: {
                Text(L10n.format("没有与“%@”匹配的摄影作品。", viewModel.trimmedSearchText))
            }
        } else {
            ContentUnavailableView {
                Label("当前筛选暂无作品", systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text("可以调整筛选条件或重置筛选。")
            } actions: {
                Button("重置筛选") { viewModel.resetFilters() }
            }
        }
    }

    private func toggleSelection(for work: PhotoWork) {
        if selectedWorkIDs.contains(work.id) {
            selectedWorkIDs.remove(work.id)
        } else {
            selectedWorkIDs.insert(work.id)
        }
    }

    private func deleteSelectedWorks() {
        works.filter { selectedWorkIDs.contains($0.id) }.forEach(modelContext.delete)
        try? modelContext.save()
        selectedWorkIDs.removeAll()
        isSelecting = false
    }
}
