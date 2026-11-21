import CoreLocation
import SwiftUI
import SwiftData
import PhotosUI

/// 添加页支持一次选择多张照片，并为每张照片保留独立、可编辑的信息。
struct AddPhotoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var drafts: [PhotoDraft] = []
    @State private var isProcessing = false
    @State private var locationTarget: LocationTarget?
    @State private var processedCount = 0
    @State private var totalCount = 0
    @State private var activeLoadID = UUID()
    @State private var hasStoredAPIKey = false
    @State private var errorMessage: String?

    private var canSave: Bool {
        !drafts.isEmpty && !isProcessing && drafts.allSatisfy(\.isValid)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("选择照片") {
                    PhotosPicker(
                        selection: $pickerItems,
                        maxSelectionCount: 30,
                        matching: .images,
                        preferredItemEncoding: .current
                    ) {
                        Label(
                            L10n.text(drafts.isEmpty ? "从系统相册选择照片" : "重新选择照片（最多 30 张）"),
                            systemImage: "photo.stack"
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .onChange(of: pickerItems) { _, newItems in
                        loadPhotos(from: newItems)
                    }

                    if isProcessing {
                        VStack(alignment: .leading, spacing: 8) {
                            ProgressView(value: Double(processedCount), total: Double(max(totalCount, 1)))
                            Text(L10n.format(
                                "正在处理第 %d 张，共 %d 张",
                                min(processedCount + 1, totalCount),
                                totalCount
                            ))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(L10n.format("导入后会先给出本地建议；联网且已配置 Key 时会自动用 %@ 分析，无需手动点击。", AIConfiguration.provider.displayName))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section(L10n.format("%@ 云端识别", AIConfiguration.provider.displayName)) {
                    if !AIConfiguration.supportsVision {
                        Label(
                            L10n.format("当前模型 %@ 不支持图片输入", AIConfiguration.model.displayName),
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                        Text("请到“设置”里换一个支持图片的模型，或继续使用本地识别。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if hasStoredAPIKey {
                        Label(L10n.format("%@ 已配置", AIConfiguration.provider.keyName), systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Label(L10n.format("尚未配置 %@", AIConfiguration.provider.keyName), systemImage: "exclamationmark.circle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text("如需使用云端识别，请关闭此页面，打开底部“设置”Tab 粘贴并保存密钥。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(L10n.format("点击分析会把压缩后的照片副本发送到 %@；失败或离线时自动使用本地识别。", AIConfiguration.provider.displayName))
                    Text("可在设置页随时切换服务商与模型。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ForEach($drafts) { $draft in
                    Section {
                        DisclosureGroup(isExpanded: $draft.isExpanded) {
                            TextField("作品标题（可留空）", text: $draft.title)
                            HStack {
                                TextField("拍摄地点（必填）", text: $draft.locationName)
                                Button {
                                    locationTarget = LocationTarget(id: draft.id)
                                } label: {
                                    Image(systemName: "map")
                                }
                                .buttonStyle(.borderless)
                            }
                            DatePicker("拍摄日期", selection: $draft.shootingDate, displayedComponents: .date)
                            Picker("作品分类", selection: $draft.category) {
                                ForEach(PhotoCategory.allCases) { item in
                                    Label(item.localizedName, systemImage: item.symbolName).tag(item)
                                }
                            }

                            HStack {
                                TextField("纬度", text: $draft.latitude)
                                    .keyboardType(.numbersAndPunctuation)
                                TextField("经度", text: $draft.longitude)
                                    .keyboardType(.numbersAndPunctuation)
                            }

                            TextField("摄影故事", text: $draft.story, axis: .vertical)
                                .lineLimit(2...5)

                            TagEditorView(tags: $draft.tags)

                            HStack {
                                Text("作品评分")
                                Spacer()
                                StarRatingView(rating: $draft.rating, size: .body)
                            }

                            if !draft.aiDescription.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("AI图片介绍").font(.caption.weight(.semibold))
                                    Text(draft.aiDescription).font(.caption).foregroundStyle(.secondary)
                                }
                            }

                            if draft.exif.hasDisplayMetadata {
                                Label("已读取照片中的拍摄参数", systemImage: "camera.aperture")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Button {
                                Task { await analyzeDraft(id: draft.id) }
                            } label: {
                                if draft.isAnalyzing {
                                    HStack {
                                        ProgressView()
                                        Text("正在分析照片……")
                                    }
                                } else {
                                    Label("分析照片", systemImage: "sparkles")
                                }
                            }
                            .disabled(draft.isAnalyzing)

                            if let analysisStatus = draft.analysisStatus {
                                Text(analysisStatus)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if !draft.isValid {
                                Text("请填写地点，并检查经纬度范围。")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }

                            Button("移除此照片", role: .destructive) {
                                removeDraft(id: draft.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                StoredPhotoImage(
                                    id: draft.id,
                                    data: draft.imageData,
                                    maxPixelSize: 240
                                )
                                .frame(width: 92, height: 69)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                                VStack(alignment: .leading, spacing: 5) {
                                    Text(draft.title.trimmed.isEmpty ? L10n.text("未命名作品") : draft.title)
                                        .font(.headline)
                                        .lineLimit(1)
                                    Label(draft.category.localizedName, systemImage: draft.category.symbolName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if draft.wasAnalyzed {
                                        Text(draft.analysisStatus ?? "已有本地建议，可继续修改")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red).font(.footnote) }
                }
            }
            .frame(maxWidth: 780)
            .frame(maxWidth: .infinity)
            .navigationTitle(L10n.text(drafts.count > 1 ? "批量添加作品" : "添加作品"))
            .sheet(item: $locationTarget) { target in
                let draft = drafts.first(where: { $0.id == target.id })
                LocationPickerView(
                    initialCoordinate: draft?.parsedCoordinate,
                    initialName: draft?.locationName ?? ""
                ) { coordinate, name in
                    guard let index = drafts.firstIndex(where: { $0.id == target.id }) else { return }
                    drafts[index].latitude = String(format: "%.6f", coordinate.latitude)
                    drafts[index].longitude = String(format: "%.6f", coordinate.longitude)
                    if !name.isEmpty { drafts[index].locationName = name }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isProcessing)
            .onAppear {
                hasStoredAPIKey = AIConfiguration.hasAPIKey
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(
                        drafts.count > 1 ? L10n.format("保存 %d 张", drafts.count) : L10n.text("保存"),
                        action: save
                    )
                        .disabled(!canSave)
                }
            }
        }
    }

    private func loadPhotos(from items: [PhotosPickerItem]) {
        guard !items.isEmpty else {
            drafts = []
            return
        }

        let loadID = UUID()
        activeLoadID = loadID
        drafts = []
        processedCount = 0
        totalCount = items.count
        isProcessing = true
        errorMessage = nil

        Task {
            var failedCount = 0
            for item in items {
                guard await MainActor.run(body: { activeLoadID == loadID }) else { return }
                do {
                    guard let originalData = try await item.loadTransferable(type: Data.self) else {
                        throw PhotoLoadError.invalidImage
                    }
                    guard let prepared = await Task.detached(priority: .userInitiated, operation: { () -> PreparedPhoto? in
                        guard let storedData = ImageProcessor.prepareForStorage(data: originalData) else { return nil }
                        let thumbnailData = ImageProcessor.prepareForStorage(
                            data: storedData,
                            maxDimension: 600,
                            compressionQuality: 0.78
                        )
                        return PreparedPhoto(
                            imageData: storedData,
                            thumbnailData: thumbnailData,
                            exif: EXIFMetadataReader.metadata(from: originalData),
                            originalData: originalData
                        )
                    }).value else {
                        throw PhotoLoadError.invalidImage
                    }
                    let storedData = prepared.imageData
                    let metadata = prepared.exif
                    var resolvedLocation = metadata.embeddedLocationName
                    if resolvedLocation == nil, let latitude = metadata.latitude, let longitude = metadata.longitude {
                        resolvedLocation = await LocationNameResolver.resolve(
                            coordinate: .init(latitude: latitude, longitude: longitude)
                        )
                    }
                    // 缩略图已经在后台完成方向校正与缩放，直接用于 Vision，避免再次解码原图。
                    // 已从元数据或 GPS 获得地点时不启动 OCR，降低批量导入的能耗。
                    let analysis = await LocalImageAnalyzer.analyze(
                        data: prepared.thumbnailData ?? storedData,
                        language: .current,
                        dataIsPrepared: true,
                        detectLocation: resolvedLocation == nil
                    )
                    let locallyRecognizedLocation = resolvedLocation == nil ? analysis.suggestedLocation : nil
                    resolvedLocation = resolvedLocation ?? locallyRecognizedLocation

                    let draft = PhotoDraft(
                        imageData: storedData,
                        originalImageData: originalData,
                        title: analysis.suggestedTitle,
                        locationName: resolvedLocation ?? "",
                        shootingDate: metadata.originalDate ?? Date(),
                        category: analysis.category,
                        story: "",
                        tags: [],
                        aiDescription: "",
                        rating: 0,
                        latitude: metadata.latitude.map {
                            String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), $0)
                        } ?? "",
                        longitude: metadata.longitude.map {
                            String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), $0)
                        } ?? "",
                        exif: metadata,
                        thumbnailData: prepared.thumbnailData,
                        wasAnalyzed: true,
                        isAnalyzing: false,
                        analysisStatus: locallyRecognizedLocation.map {
                            L10n.format("本地识别到地点：%@", $0)
                        } ?? L10n.text("已有本地建议，可继续修改"),
                        hasCloudAnalysis: false,
                        isExpanded: items.count == 1
                    )

                    await MainActor.run {
                        guard activeLoadID == loadID else { return }
                        drafts.append(draft)
                        processedCount += 1
                    }
                } catch {
                    failedCount += 1
                    await MainActor.run { processedCount += 1 }
                }
            }

            await MainActor.run {
                guard activeLoadID == loadID else { return }
                isProcessing = false
                if failedCount > 0 {
                    errorMessage = L10n.format("有 %d 张照片无法读取，请重新选择。", failedCount)
                }
            }

            // 联网 + 已配置 Key：自动逐张送云端分析，不再需要用户点按钮
            await autoAnalyzeAll()
        }
    }

    /// 导入完成后自动分析。串行执行，避免一次并发十几个请求。
    private func autoAnalyzeAll() async {
        guard NetworkMonitor.shared.isOnline,
              AIConfiguration.hasAPIKey,
              AIConfiguration.supportsVision else { return }

        let pendingIDs = await MainActor.run {
            drafts.filter { !$0.hasCloudAnalysis }.map(\.id)
        }
        for id in pendingIDs {
            if Task.isCancelled { return }
            await analyzeDraft(id: id)
        }
    }

    private func removeDraft(id: UUID) {
        drafts.removeAll { $0.id == id }
    }

    private func analyzeDraft(id: UUID) async {
        guard let initialIndex = drafts.firstIndex(where: { $0.id == id }) else { return }
        if drafts[initialIndex].hasCloudAnalysis {
            drafts[initialIndex].analysisStatus = L10n.text("已使用本次导入的云端分析缓存，没有重复请求")
            return
        }
        let imageData = drafts[initialIndex].imageData
        let localAnalysisData = drafts[initialIndex].thumbnailData ?? imageData
        let localAnalysisDataIsPrepared = drafts[initialIndex].thumbnailData != nil
        let shouldDetectLocalLocation = drafts[initialIndex].locationName.trimmed.isEmpty
        let provider = AIConfiguration.provider
        let model = AIConfiguration.model
        drafts[initialIndex].isAnalyzing = true
        drafts[initialIndex].analysisStatus = L10n.format("正在调用 %@……", provider.displayName)

        do {
            guard let apiKey = try KeychainStore.loadAPIKey(for: provider), !apiKey.isEmpty else {
                throw AnalyzeError.missingAPIKey
            }
            let result = try await AIVisionService.analyze(
                imageData: imageData,
                apiKey: apiKey,
                provider: provider,
                model: model,
                language: .current
            )
            guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
            drafts[index].title = result.title
            drafts[index].category = result.category
            // AI 标签与用户已有标签合并，不覆盖用户输入；AI 描述与摄影故事分开保存。
            drafts[index].tags = TagRules.merging(drafts[index].tags, with: result.tags)
            drafts[index].aiDescription = result.description
            drafts[index].rating = result.rating
            drafts[index].wasAnalyzed = true
            drafts[index].isAnalyzing = false
            drafts[index].hasCloudAnalysis = true
            drafts[index].analysisStatus = L10n.format("已使用 %@ 云端识别，可继续修改", provider.displayName)
        } catch {
            let localResult = await LocalImageAnalyzer.analyze(
                data: localAnalysisData,
                language: .current,
                dataIsPrepared: localAnalysisDataIsPrepared,
                detectLocation: shouldDetectLocalLocation
            )
            guard let index = drafts.firstIndex(where: { $0.id == id }) else { return }
            drafts[index].title = localResult.suggestedTitle
            drafts[index].category = localResult.category
            if drafts[index].locationName.trimmed.isEmpty,
               let suggestedLocation = localResult.suggestedLocation {
                drafts[index].locationName = suggestedLocation
            }
            drafts[index].wasAnalyzed = true
            drafts[index].isAnalyzing = false
            drafts[index].analysisStatus = L10n.format(
                "云端不可用，已使用本地识别：%@",
                error.localizedDescription
            )
        }
    }

    private func save() {
        guard canSave else { return }
        var insertedWorks: [PhotoWork] = []

        for draft in drafts {
            guard let latitude = draft.parsedLatitude, let longitude = draft.parsedLongitude else { return }
            let work = PhotoWork(
                title: draft.title.trimmed,
                locationName: draft.locationName.trimmed,
                shootingDate: draft.shootingDate,
                category: draft.category,
                story: draft.story.trimmed,
                tags: TagRules.serialize(draft.tags),
                rating: draft.rating,
                aiDescription: draft.aiDescription,
                exif: draft.exif,
                latitude: latitude,
                longitude: longitude,
                imageData: draft.imageData,
                thumbnailData: draft.thumbnailData
            )
            work.originalImageData = draft.originalImageData
            modelContext.insert(work)
            insertedWorks.append(work)
        }

        do {
            try modelContext.save()
            dismiss()
        } catch {
            insertedWorks.forEach(modelContext.delete)
            errorMessage = L10n.text("保存失败，请稍后重试。")
        }
    }
}

private struct LocationTarget: Identifiable {
    let id: UUID
}

private struct PhotoDraft: Identifiable {
    let id = UUID()
    let imageData: Data
    let originalImageData: Data?
    var title: String
    var locationName: String
    var shootingDate: Date
    var category: PhotoCategory
    var story: String
    var tags: [String]
    var aiDescription: String
    var rating: Int
    var latitude: String
    var longitude: String
    var exif: PhotoEXIFMetadata
    var thumbnailData: Data?
    var wasAnalyzed: Bool
    var isAnalyzing: Bool
    var analysisStatus: String?
    var hasCloudAnalysis: Bool
    var isExpanded: Bool

    var parsedCoordinate: CLLocationCoordinate2D? {
        guard let lat = parsedLatitude, let lon = parsedLongitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    var parsedLatitude: Double? { Double(latitude.trimmingCharacters(in: .whitespaces)) }
    var parsedLongitude: Double? { Double(longitude.trimmingCharacters(in: .whitespaces)) }
    var isValid: Bool {
        guard !locationName.trimmed.isEmpty,
              let latitude = parsedLatitude,
              let longitude = parsedLongitude else { return false }
        return (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

private enum PhotoLoadError: Error { case invalidImage }

private struct PreparedPhoto: Sendable {
    let imageData: Data
    let thumbnailData: Data?
    let exif: PhotoEXIFMetadata
    /// 未经任何处理的原始文件字节。
    let originalData: Data
}

private enum AnalyzeError: LocalizedError {
    case missingAPIKey
    var errorDescription: String? { L10n.format("请先在设置页保存 %@。", AIConfiguration.provider.keyName) }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

// © 2026 LITE
