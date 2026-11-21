import CoreLocation
import SwiftUI
import SwiftData

/// 编辑已保存作品；取消时不会改动 SwiftData 中的原数据。
struct EditPhotoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let work: PhotoWork
    @State private var title: String
    @State private var locationName: String
    @State private var shootingDate: Date
    @State private var category: PhotoCategory
    @State private var isPickingLocation = false
    @State private var latitude: String
    @State private var longitude: String
    @State private var story: String
    @State private var tags: [String]
    @State private var isFavorite: Bool
    @State private var rating: Int
    @State private var errorMessage: String?

    init(work: PhotoWork) {
        self.work = work
        _title = State(initialValue: work.title)
        _locationName = State(initialValue: work.locationName)
        _shootingDate = State(initialValue: work.shootingDate)
        _category = State(initialValue: work.photoCategory)
        _latitude = State(initialValue: String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), work.latitude))
        _longitude = State(initialValue: String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), work.longitude))
        _story = State(initialValue: work.story)
        _tags = State(initialValue: work.tagList)
        _isFavorite = State(initialValue: work.favoriteValue)
        _rating = State(initialValue: work.ratingValue)
    }

    private var parsedCoordinate: CLLocationCoordinate2D? {
        guard let lat = parsedLatitude, let lon = parsedLongitude else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private var parsedLatitude: Double? { Double(latitude.trimmingCharacters(in: .whitespaces)) }
    private var parsedLongitude: Double? { Double(longitude.trimmingCharacters(in: .whitespaces)) }
    private var canSave: Bool {
        guard !locationName.trimmed.isEmpty,
              let latitude = parsedLatitude,
              let longitude = parsedLongitude else { return false }
        return (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("作品标题（可留空）", text: $title)
                    TextField("拍摄地点（必填）", text: $locationName)
                    DatePicker("拍摄日期", selection: $shootingDate, displayedComponents: .date)
                    Picker("作品分类", selection: $category) {
                        ForEach(PhotoCategory.allCases) { item in
                                    Label(item.localizedName, systemImage: item.symbolName).tag(item)
                        }
                    }
                }

                Section("地图位置") {
                    Button {
                        isPickingLocation = true
                    } label: {
                        Label("在地图上选择地点", systemImage: "map")
                    }
                    TextField("纬度", text: $latitude).keyboardType(.numbersAndPunctuation)
                    TextField("经度", text: $longitude).keyboardType(.numbersAndPunctuation)
                }

                Section("作品管理") {
                    Toggle("精选作品", isOn: $isFavorite)
                    HStack {
                        Text("评分")
                        Spacer()
                        StarRatingView(rating: $rating, size: .body)
                    }
                }

                Section("摄影故事") {
                    TextField("写下照片背后的故事……", text: $story, axis: .vertical)
                        .lineLimit(4...8)
                }

                Section("标签") {
                    TagEditorView(tags: $tags)
                }

                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red).font(.footnote) }
                }
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .navigationTitle("编辑作品")
            .sheet(isPresented: $isPickingLocation) {
                LocationPickerView(
                    initialCoordinate: parsedCoordinate,
                    initialName: locationName
                ) { coordinate, name in
                    latitude = String(format: "%.6f", coordinate.latitude)
                    longitude = String(format: "%.6f", coordinate.longitude)
                    if !name.isEmpty { locationName = name }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save).disabled(!canSave)
                }
            }
        }
    }

    private func save() {
        guard canSave, let latitude = parsedLatitude, let longitude = parsedLongitude else { return }
        work.title = title.trimmed
        work.locationName = locationName.trimmed
        work.shootingDate = shootingDate
        work.category = category.rawValue
        work.latitude = latitude
        work.longitude = longitude
        work.story = story.trimmed
        work.tagList = tags
        work.favoriteValue = isFavorite
        work.ratingValue = rating

        do {
            try modelContext.save()
            dismiss()
        } catch {
            errorMessage = L10n.text("保存失败，请稍后重试。")
        }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
