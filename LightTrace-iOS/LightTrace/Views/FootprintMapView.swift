import SwiftUI
import SwiftData
import MapKit
import CoreLocation

/// 地图页读取全部作品，使用 UUID 作为 Map 的稳定选择值。
struct FootprintMapView: View {
    var isActive = true
    @Query(sort: \PhotoWork.shootingDate, order: .reverse) private var works: [PhotoWork]
    @State private var selectedWorkID: UUID?
    @State private var cameraPosition: MapCameraPosition = .automatic

    private var selectedWork: PhotoWork? { works.first { $0.id == selectedWorkID } }
    /// 只在作品增删或坐标真的变化时重算相机，避免无关字段编辑触发地图刷新。
    private var coordinateSignature: Int {
        var hasher = Hasher()
        for work in works {
            hasher.combine(work.id)
            hasher.combine(work.latitude.bitPattern)
            hasher.combine(work.longitude.bitPattern)
        }
        return hasher.finalize()
    }

    var body: some View {
        NavigationStack {
            Group {
                // Tab 不可见时移除 Map 渲染器，避免 iOS 26 在后台 Tab 持续合成地图图层。
                if !isActive {
                    Color(uiColor: .systemBackground)
                        .ignoresSafeArea()
                } else if works.isEmpty {
                    ContentUnavailableView {
                        Label("还没有摄影足迹", systemImage: "map")
                    } description: {
                        Text("添加带有经纬度的作品后，它们会出现在这里。")
                    }
                } else {
                    Map(position: $cameraPosition, selection: $selectedWorkID) {
                        ForEach(works) { work in
                            Marker(work.displayTitle, systemImage: work.photoCategory.symbolName, coordinate: work.mapCoordinate)
                                .tint(.primary)
                                .tag(work.id)
                        }
                    }
                    .mapControls {
                        MapCompass()
                        MapScaleView()
                    }
                    .safeAreaInset(edge: .bottom) {
                        if let selectedWork {
                            LocationInfoCard(work: selectedWork) { selectedWorkID = nil }
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: selectedWorkID)
                    .onAppear(perform: updateCameraPosition)
                    .onChange(of: coordinateSignature) { _, _ in updateCameraPosition() }
                }
            }
            .navigationTitle("摄影足迹")
            .navigationDestination(for: PhotoWork.self) { PhotoDetailView(work: $0) }
        }
    }

    /// 根据全部有效坐标计算地图区域，防止地图停留在默认位置。
    private func updateCameraPosition() {
        var minLatitude = Double.greatestFiniteMagnitude
        var maxLatitude = -Double.greatestFiniteMagnitude
        var minLongitude = Double.greatestFiniteMagnitude
        var maxLongitude = -Double.greatestFiniteMagnitude
        var validCount = 0

        for work in works {
            let coordinate = work.mapCoordinate
            guard CLLocationCoordinate2DIsValid(coordinate) else { continue }
            validCount += 1
            minLatitude = min(minLatitude, coordinate.latitude)
            maxLatitude = max(maxLatitude, coordinate.latitude)
            minLongitude = min(minLongitude, coordinate.longitude)
            maxLongitude = max(maxLongitude, coordinate.longitude)
        }

        guard validCount > 0 else {
            cameraPosition = .automatic
            return
        }
        let center = CLLocationCoordinate2D(
            latitude: (minLatitude + maxLatitude) / 2,
            longitude: (minLongitude + maxLongitude) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLatitude - minLatitude) * 1.5, 0.02),
            longitudeDelta: max((maxLongitude - minLongitude) * 1.5, 0.02)
        )
        cameraPosition = .region(MKCoordinateRegion(center: center, span: span))
    }
}
