import SwiftUI

struct TagChipView: View {
    let text: String
    var onDelete: (() -> Void)?

    var body: some View {
        HStack(spacing: 5) {
            Text(text).lineLimit(1)
            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.format("删除标签 %@", text))
            }
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
    }
}
