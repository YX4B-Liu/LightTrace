import SwiftUI
import UIKit

/// 分享用的海报。
///
/// 版式克制：照片是主体，下面一行标题、一行地点与日期，底部一个很小的署名。
/// 1080×1440（3:4），适合微信/朋友圈直接发。
struct PosterCard: View {
    let work: PhotoWork
    let image: UIImage

    private let canvas = CGSize(width: 540, height: 720)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: canvas.width - 64, height: 402)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            Spacer(minLength: 26)

            Text(work.displayTitle)
                .font(.system(size: 30, weight: .semibold, design: .serif))
                .foregroundStyle(Color(red: 0.09, green: 0.09, blue: 0.10))
                .lineLimit(2)

            Spacer(minLength: 10)

            HStack(spacing: 10) {
                if !work.locationName.isEmpty {
                    Text(work.locationName)
                    Text("·")
                }
                Text(DateFormatterUtility.workDate.string(from: work.shootingDate))
                if work.ratingValue > 0 {
                    Text("·")
                    Text(String(repeating: "★", count: work.ratingValue))
                        .foregroundStyle(Color(red: 0.85, green: 0.48, blue: 0.13))
                }
            }
            .font(.system(size: 14))
            .foregroundStyle(Color(red: 0.42, green: 0.42, blue: 0.44))
            .lineLimit(1)

            Spacer(minLength: 22)

            Rectangle()
                .fill(Color(red: 0.85, green: 0.85, blue: 0.83))
                .frame(height: 0.7)

            Spacer(minLength: 14)

            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(red: 0.95, green: 0.55, blue: 0.18))
                    .frame(width: 10, height: 10)
                Text("光迹")
                    .font(.system(size: 12, weight: .semibold))
                Text("LIGHTTRACE")
                    .font(.system(size: 9, weight: .medium))
                    .tracking(1.6)
                    .foregroundStyle(Color(red: 0.55, green: 0.55, blue: 0.57))
            }
            .foregroundStyle(Color(red: 0.15, green: 0.15, blue: 0.16))
        }
        .padding(32)
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .background(Color(red: 0.973, green: 0.969, blue: 0.957))
    }
}

enum PosterRenderer {
    /// 生成 1080×1440 的海报图。
    @MainActor
    static func render(work: PhotoWork) -> UIImage? {
        guard let data = work.imageData.isEmpty ? work.thumbnailData : work.imageData,
              let image = UIImage(data: data) else { return nil }

        let renderer = ImageRenderer(content: PosterCard(work: work, image: image))
        renderer.scale = 2                       // 540×720pt → 1080×1440px
        renderer.isOpaque = true
        return renderer.uiImage
    }
}
