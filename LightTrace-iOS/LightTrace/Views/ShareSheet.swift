import Photos
import SwiftUI
import UIKit

/// 系统分享面板。传入海报图或原图即可。
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

/// 把作品原图写进系统相册（只申请「仅添加」权限，不读取相册）。
enum PhotoLibrarySaver {
    enum Result {
        case saved
        case denied
        case failed(String)
    }

    @MainActor
    static func saveOriginal(of work: PhotoWork) async -> Result {
        let data = work.imageData.isEmpty ? (work.thumbnailData ?? Data()) : work.imageData
        guard !data.isEmpty, let image = UIImage(data: data) else {
            return .failed("这张作品没有可保存的原图数据。")
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            return .denied
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            }
            return .saved
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
