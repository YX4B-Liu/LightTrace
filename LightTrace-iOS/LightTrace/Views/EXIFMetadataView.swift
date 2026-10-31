import SwiftUI

/// 只展示照片真实存在的原始参数，避免用“未知”填满页面。
struct EXIFMetadataView: View {
    let work: PhotoWork

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("拍摄参数").font(.headline)

            if work.hasEXIFMetadata {
                VStack(spacing: 10) {
                    if let camera = joined(work.cameraMake, work.cameraModel) {
                        LabeledContent("相机", value: camera)
                    }
                    if let lens = work.lensModel { LabeledContent("镜头", value: lens) }
                    if let focal = focalLengthText { LabeledContent("焦距", value: focal) }
                    if let aperture = work.aperture {
                        LabeledContent("光圈", value: String(format: "ƒ/%.1f", aperture))
                    }
                    if let shutter = work.shutterSpeed { LabeledContent("快门", value: shutter) }
                    if let iso = work.iso { LabeledContent("ISO", value: String(iso)) }
                    if let width = work.pixelWidth, let height = work.pixelHeight {
                        LabeledContent("尺寸", value: "\(width) × \(height)")
                    }
                    if let date = work.originalShootingDate {
                        LabeledContent("原始拍摄时间", value: DateFormatterUtility.workDate.string(from: date))
                    }
                }
                .font(.subheadline)
                .padding(14)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14))
            } else {
                Text("未读取到拍摄参数")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var focalLengthText: String? {
        guard work.focalLength != nil || work.focalLengthIn35mm != nil else { return nil }
        var parts: [String] = []
        if let focal = work.focalLength { parts.append(String(format: "%.1f mm", focal)) }
        if let equivalent = work.focalLengthIn35mm {
            parts.append(L10n.format("等效 %.0f mm", equivalent))
        }
        return parts.joined(separator: "（") + (parts.count > 1 ? "）" : "")
    }

    private func joined(_ first: String?, _ second: String?) -> String? {
        let values = [first, second].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return values.isEmpty ? nil : values.joined(separator: " ")
    }
}
