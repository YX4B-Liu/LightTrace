import SwiftUI

/// 支持 0...5 星；再次点击当前星级可清为 0 星。
struct StarRatingView: View {
    @Binding var rating: Int
    var size: Font = .title3

    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...5, id: \.self) { value in
                Button {
                    rating = rating == value ? 0 : value
                } label: {
                    Image(systemName: value <= rating ? "star.fill" : "star")
                        .font(size)
                        .foregroundStyle(value <= rating ? .yellow : .secondary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.format("%d 星", value))
            }
        }
        .accessibilityElement(children: .contain)
    }
}
