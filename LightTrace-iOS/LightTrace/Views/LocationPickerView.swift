import CoreLocation
import MapKit
import SwiftUI

/// 给没有 GPS 的照片补拍摄地点。
/// 交互：**点地图任意位置落针**，或搜索地名直接跳过去；确认后回填经纬度与地点名。
struct LocationPickerView: View {
    var onConfirm: (CLLocationCoordinate2D, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var completer = LocalSearchCompleter()
    @State private var camera: MapCameraPosition
    @State private var pin: CLLocationCoordinate2D?
    @State private var address: String
    @State private var isResolving = false

    init(
        initialCoordinate: CLLocationCoordinate2D?,
        initialName: String,
        onConfirm: @escaping (CLLocationCoordinate2D, String) -> Void
    ) {
        self.onConfirm = onConfirm
        let start = initialCoordinate ?? CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
        _camera = State(initialValue: .region(
            MKCoordinateRegion(center: start, span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
        ))
        _pin = State(initialValue: initialCoordinate)
        _address = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $camera, interactionModes: [.pan, .zoom]) {
                    if let pin {
                        Marker("拍摄地点", coordinate: pin)
                            .tint(.red)
                    }
                }
                .mapStyle(.standard)
                // 点地图落针：用 SpatialTapGesture 取屏幕点，再换算成经纬度
                .simultaneousGesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            guard let coordinate = proxy.convert(value.location, from: .local) else { return }
                            dropPin(at: coordinate)
                        }
                )
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .top) { searchPanel }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .navigationTitle("选择拍摄地点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onChange(of: completer.query) { _, newValue in
                completer.update(query: newValue)
            }
            .onChange(of: completer.picked) { _, picked in
                guard let picked else { return }
                moveTo(picked.coordinate, name: picked.title)
                completer.picked = nil
            }
        }
    }

    private var searchPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索地点（如：西湖、东京塔）", text: $completer.query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !completer.query.isEmpty {
                    Button {
                        completer.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            if !completer.results.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(completer.results.prefix(6).enumerated()), id: \.offset) { _, item in
                            Button {
                                completer.pick(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.subheadline)
                                    if !item.subtitle.isEmpty {
                                        Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 200)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.top, 8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(.secondary)
                Text(pin == nil ? "点击地图任意位置放置图钉" : (address.isEmpty ? "已选定位置" : address))
                    .font(.footnote)
                    .lineLimit(2)
                Spacer()
                if isResolving { ProgressView().controlSize(.small) }
            }

            Button {
                guard let pin else { return }
                onConfirm(pin, address)
                dismiss()
            } label: {
                Text("使用此地点")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(pin == nil ? Color.secondary.opacity(0.25) : Color.primary)
                    )
                    // 用「系统背景色」作字色：深色模式下按钮底是白的、字是黑的，浅色模式相反，
                    // 不会出现白底白字。
                    .foregroundStyle(pin == nil ? Color.secondary : Color(uiColor: .systemBackground))
            }
            .buttonStyle(.plain)
            .disabled(pin == nil)
        }
        .padding(16)
        .background(.bar)
    }

    private func dropPin(at coordinate: CLLocationCoordinate2D) {
        pin = coordinate
        resolveAddress(coordinate)
    }

    private func moveTo(_ coordinate: CLLocationCoordinate2D, name: String) {
        pin = coordinate
        address = name
        withAnimation(.easeInOut(duration: 0.35)) {
            camera = .region(MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            ))
        }
    }

    private func resolveAddress(_ coordinate: CLLocationCoordinate2D) {
        isResolving = true
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "zh_Hans_CN")) { placemarks, _ in
            Task { @MainActor in
                isResolving = false
                guard let place = placemarks?.first else {
                    address = String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
                    return
                }
                address = place.name
                    ?? place.locality
                    ?? place.administrativeArea
                    ?? String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
            }
        }
    }
}

/// 搜索联想：包一层 MapKit 的 completer，方便 SwiftUI 绑定。
@MainActor
final class LocalSearchCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    struct Picked: Equatable {
        let title: String
        let coordinate: CLLocationCoordinate2D

        static func == (lhs: Picked, rhs: Picked) -> Bool {
            lhs.title == rhs.title
                && lhs.coordinate.latitude == rhs.coordinate.latitude
                && lhs.coordinate.longitude == rhs.coordinate.longitude
        }
    }

    @Published var query = ""
    @Published var results: [MKLocalSearchCompletion] = []
    @Published var picked: Picked?

    private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
        completer.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 34.0, longitude: 108.0),
            span: MKCoordinateSpan(latitudeDelta: 40, longitudeDelta: 40)
        )
    }

    func update(query: String) {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            results = []
            completer.cancel()
            return
        }
        completer.queryFragment = query
    }

    func pick(_ completion: MKLocalSearchCompletion) {
        let request = MKLocalSearch.Request(completion: completion)
        MKLocalSearch(request: request).start { [weak self] response, _ in
            guard let item = response?.mapItems.first else { return }
            Task { @MainActor in
                self?.picked = Picked(title: completion.title, coordinate: item.placemark.coordinate)
            }
        }
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let items = completer.results
        Task { @MainActor in self.results = items }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.results = [] }
    }
}
