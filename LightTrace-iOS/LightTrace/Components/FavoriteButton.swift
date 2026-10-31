import SwiftUI

struct FavoriteButton: View {
    let isFavorite: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(
                L10n.text(isFavorite ? "取消精选" : "设为精选"),
                systemImage: isFavorite ? "star.fill" : "star"
            )
                .foregroundStyle(isFavorite ? .yellow : .primary)
        }
    }
}
