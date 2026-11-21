import CoreLocation
import SwiftUI
import SwiftData
import MapKit

/// V5 详情页以照片和故事为主体，并加入精选、评分、标签、AI 简介与 EXIF。
struct PhotoDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let work: PhotoWork
    @State private var showDeleteConfirmation = false
    @State private var isEditing = false
    @State private var isAIAnalyzing = false
    @State private var aiStatus: String?
    @State private var highResolutionImage: UIImage?
    @State private var isShowingOriginal = false
    // 分享
    @State private var posterImage: UIImage?
    @State private var isShowingShareSheet = false
    @State private var isRenderingPoster = false
    @State private var shareMessage: String?
    @State private var isPickingLocation = false
    @State private var descriptionLanguageAttempt: String?

    private let tagColumns = [GridItem(.adaptive(minimum: 72), spacing: 8)]

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                if proxy.size.width >= 900 {
                    wideDetailLayout(width: proxy.size.width)
                } else {
                    compactDetailLayout
                }
            }
            .accessibilityHidden(isShowingOriginal)

            if isShowingOriginal, let highResolutionImage {
                OriginalPhotoViewer(image: highResolutionImage) {
                    withAnimation(.easeInOut(duration: 0.25)) { isShowingOriginal = false }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.985)))
                .zIndex(10)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isShowingOriginal ? .hidden : .visible, for: .navigationBar)
        .toolbar(isShowingOriginal ? .hidden : .visible, for: .tabBar)
        .statusBarHidden(isShowingOriginal)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("编辑") { isEditing = true } }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        sharePoster()
                    } label: {
                        Label("分享海报", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        saveOriginalToAlbum()
                    } label: {
                        Label("保存原图到相册", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        isPickingLocation = true
                    } label: {
                        Label("在地图上修改地点", systemImage: "map")
                    }
                } label: {
                    if isRenderingPoster {
                        ProgressView()
                    } else {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .disabled(isRenderingPoster)
            }
        }
        .sheet(isPresented: $isShowingShareSheet) {
            if let posterImage {
                PosterPreviewView(poster: posterImage)
            }
        }
        .sheet(isPresented: $isPickingLocation) {
            LocationPickerView(
                initialCoordinate: work.latitude == 0 && work.longitude == 0
                    ? nil
                    : CLLocationCoordinate2D(latitude: work.latitude, longitude: work.longitude),
                initialName: work.locationName
            ) { coordinate, name in
                work.latitude = coordinate.latitude
                work.longitude = coordinate.longitude
                if !name.isEmpty { work.locationName = name }
                try? modelContext.save()
            }
        }
        .alert("分享", isPresented: Binding(
            get: { shareMessage != nil },
            set: { if !$0 { shareMessage = nil } }
        )) {
            Button("好", role: .cancel) { shareMessage = nil }
        } message: {
            Text(shareMessage ?? "")
        }
        .sheet(isPresented: $isEditing) { EditPhotoView(work: work) }
        .confirmationDialog("确定删除这件作品吗？", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
            Button("删除", role: .destructive, action: deleteWork)
            Button("取消", role: .cancel) {}
        } message: {
            Text("照片和作品信息将从本机永久删除，此操作无法撤销。")
        }
        .onDisappear {
            highResolutionImage = nil
            isShowingOriginal = false
        }
        .task(id: AppLanguage.current.rawValue) {
            await ensureAIDescriptionMatchesSystemLanguage()
        }
    }

    /// iPhone 与 iPad 竖屏保持熟悉的纵向阅读顺序。
    private var compactDetailLayout: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                photoHero
                    .frame(maxWidth: .infinity)

                detailContent
                    .padding(.horizontal)
            }
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 24)
        }
    }

    /// iPad 横屏和 Mac 使用摄影软件常见的图像、信息双栏结构。
    private func wideDetailLayout(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            photoHero
                .frame(width: min(width * 0.58, 780))
                .frame(maxHeight: .infinity)
                .background(.black)

            Divider()

            ScrollView {
                detailContent
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var photoHero: some View {
        StoredPhotoImage(
            id: work.id,
            data: work.imageData,
            maxPixelSize: 2_400,
            contentMode: .fit,
            cacheResult: false,
            onImageLoaded: { highResolutionImage = $0 }
        )
        .background(.black)
        .contentShape(Rectangle())
        .onTapGesture {
            guard highResolutionImage != nil else { return }
            withAnimation(.easeInOut(duration: 0.28)) { isShowingOriginal = true }
        }
        .accessibilityLabel("全屏查看原图")
    }

    private var detailContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            managementControls

            if !work.tagList.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("标签").font(.headline)
                    LazyVGrid(columns: tagColumns, alignment: .leading, spacing: 8) {
                        ForEach(work.tagList, id: \.self) { TagChipView(text: $0) }
                    }
                }
            }

            if !work.displayAIParagraph.isEmpty {
                infoSection(title: "AI 图片简介", text: work.displayAIParagraph, systemImage: "sparkles")
            }

            storySection
            EXIFMetadataView(work: work)
            mapSection

            Button(role: .destructive) { showDeleteConfirmation = true } label: {
                Label("删除作品", systemImage: "trash").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .padding(.top, 8)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(work.displayTitle).font(.largeTitle.bold())
            Label(work.locationName, systemImage: "mappin.and.ellipse")
            Label(DateFormatterUtility.workDate.string(from: work.shootingDate), systemImage: "calendar")
            Label(work.photoCategory.localizedName, systemImage: work.photoCategory.symbolName)
        }
    }

    private var managementControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            HStack {
                FavoriteButton(isFavorite: work.favoriteValue) {
                    work.favoriteValue.toggle()
                    saveImmediately()
                }
                Spacer()
                StarRatingView(rating: Binding(
                    get: { work.ratingValue },
                    set: { work.ratingValue = $0; saveImmediately() }
                ))
            }

            Button {
                Task { await analyzeWithAI() }
            } label: {
                if isAIAnalyzing {
                    HStack { ProgressView(); Text("正在进行 AI 分析与评分……") }
                } else {
                    Label("AI 分析与评分", systemImage: "sparkles")
                }
            }
            .disabled(isAIAnalyzing)

            if let aiStatus {
                Text(aiStatus).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var storySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("摄影故事").font(.headline)
            if work.story.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button { isEditing = true } label: {
                    Label("为这张照片写下故事", systemImage: "square.and.pencil")
                }
            } else {
                Text(work.story).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("拍摄位置").font(.headline)
            Map(initialPosition: .region(MKCoordinateRegion(
                center: work.mapCoordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
            ))) {
                Marker(work.displayTitle, coordinate: work.mapCoordinate)
            }
            .frame(height: 220)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .allowsHitTesting(false)
        }
    }

    private func infoSection(title: String, text: String, systemImage: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.text(title), systemImage: systemImage).font(.headline)
            Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @MainActor
    private func analyzeWithAI() async {
        if !(work.aiDescription?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
           work.ratingValue > 0 {
            await ensureAIDescriptionMatchesSystemLanguage()
            aiStatus = L10n.text("已读取本地缓存的 AI 分析结果，没有重复请求。")
            return
        }
        isAIAnalyzing = true
        defer { isAIAnalyzing = false }
        do {
            let provider = AIConfiguration.provider
            let model = AIConfiguration.model
            guard let apiKey = try KeychainStore.loadAPIKey(for: provider), !apiKey.isEmpty else {
                aiStatus = L10n.format("请先在设置页保存 %@。", provider.keyName)
                return
            }
            let result = try await AIVisionService.analyze(
                imageData: work.imageData,
                apiKey: apiKey,
                provider: provider,
                model: model
            )
            work.ratingValue = result.rating
            work.tagList = TagRules.merging(work.tagList, with: result.tags)
            work.setAIParagraph(result.description, language: .current)
            try modelContext.save()
            aiStatus = L10n.format(
                "AI 评分为 %d 星；标签已合并，摄影故事未被修改。",
                result.rating
            )
        } catch {
            aiStatus = L10n.format("AI 分析失败：%@", error.localizedDescription)
        }
    }

    @MainActor
    private func ensureAIDescriptionMatchesSystemLanguage() async {
        let language = AppLanguage.current
        guard descriptionLanguageAttempt != language.rawValue else { return }
        descriptionLanguageAttempt = language.rawValue

        work.backfillLegacyAIDescriptionLanguageIfNeeded()
        if work.hasAIParagraphForCurrentLanguage {
            try? modelContext.save()
            return
        }
        let source = language == .chinese ? work.aiDescriptionEnglish : work.aiDescriptionChinese
        guard let source, !source.isEmpty else {
            try? modelContext.save()
            return
        }
        do {
            let provider = AIConfiguration.provider
            let model = AIConfiguration.model
            guard let apiKey = try KeychainStore.loadAPIKey(for: provider), !apiKey.isEmpty else {
                aiStatus = L10n.text("AI 简介暂时无法翻译，将在联网后重试。")
                return
            }
            aiStatus = L10n.text("AI 简介正在切换为当前语言……")
            let translated = try await AIVisionService.translateDescription(
                source,
                to: language,
                apiKey: apiKey,
                provider: provider,
                model: model
            )
            work.setAIParagraph(translated, language: language)
            try modelContext.save()
            aiStatus = nil
        } catch {
            aiStatus = L10n.text("AI 简介暂时无法翻译，将在联网后重试。")
        }
    }

    // MARK: - 分享

    private func sharePoster() {
        guard !isRenderingPoster else { return }
        isRenderingPoster = true
        Task { @MainActor in
            defer { isRenderingPoster = false }
            guard let poster = PosterRenderer.render(work: work) else {
                shareMessage = "海报生成失败。"
                return
            }
            posterImage = poster
            isShowingShareSheet = true
        }
    }

    private func saveOriginalToAlbum() {
        Task { @MainActor in
            switch await PhotoLibrarySaver.saveOriginal(of: work) {
            case .saved:
                shareMessage = "原图已保存到系统相册。"
            case .denied:
                shareMessage = "没有相册写入权限。请到 设置 → 光迹 → 照片 中允许「添加照片」。"
            case .failed(let reason):
                shareMessage = "保存失败：\(reason)"
            }
        }
    }

    private func saveImmediately() {
        do { try modelContext.save() }
        catch { aiStatus = L10n.text("保存失败，请稍后重试。") }
    }

    private func deleteWork() {
        modelContext.delete(work)
        try? modelContext.save()
        dismiss()
    }
}
