import Foundation
import SwiftData
import UIKit

/// 仅供 SwiftUI Preview 使用；正式 App 初次运行保持空白。
@MainActor
enum PreviewData {
    static let container: ModelContainer = {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: PhotoWork.self, configurations: configuration)
        let places: [(String, String, PhotoCategory, Double, Double, UIColor)] = [
            ("湖边晨光", "南京玄武湖", .landscape, 32.0703, 118.7969, .systemTeal),
            ("东湖的风", "武汉东湖", .travel, 30.5553, 114.4214, .systemBlue),
            ("放学之后", "学校操场", .campus, 31.2304, 121.4737, .systemOrange)
        ]
        for place in places {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 600)).image { context in
                place.5.setFill(); context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
            }
            container.mainContext.insert(PhotoWork(
                title: place.0, locationName: place.1, shootingDate: Date(), category: place.2,
                story: "光线与地点共同留下的一段安静记忆。", latitude: place.3, longitude: place.4,
                imageData: image.jpegData(compressionQuality: 0.8) ?? Data()
            ))
        }
        return container
    }()
}
