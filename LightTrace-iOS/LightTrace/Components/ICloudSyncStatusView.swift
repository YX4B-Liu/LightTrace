import SwiftUI

/// 作品页顶部的轻量同步提示。空闲时完全隐藏，不占用作品展示空间。
struct ICloudSyncStatusView: View {
    let state: ICloudSyncMonitor.State

    var body: some View {
        if let presentation {
            HStack(spacing: 7) {
                if presentation.isWorking {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: presentation.symbol)
                }

                Text(presentation.message)
                    .lineLimit(2)

                Spacer(minLength: 0)
            }
            .font(.caption)
            .foregroundStyle(presentation.tint)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .transition(.opacity.combined(with: .move(edge: .top)))
            .accessibilityElement(children: .combine)
        }
    }

    private var presentation: Presentation? {
        switch state {
        case .idle:
            nil
        case .preparing:
            Presentation(message: L10n.text("正在准备 iCloud…"), symbol: "icloud", tint: .secondary, isWorking: true)
        case .uploading:
            Presentation(message: L10n.text("正在同步至 iCloud…"), symbol: "icloud.and.arrow.up", tint: .secondary, isWorking: true)
        case .downloading:
            Presentation(message: L10n.text("正在从 iCloud 更新…"), symbol: "icloud.and.arrow.down", tint: .secondary, isWorking: true)
        case .synced:
            Presentation(message: L10n.text("已与 iCloud 同步"), symbol: "checkmark.icloud", tint: .secondary, isWorking: false)
        case .unavailable(let message):
            Presentation(message: message, symbol: "icloud.slash", tint: .secondary, isWorking: false)
        case .failed(let message):
            Presentation(message: message, symbol: "exclamationmark.icloud", tint: .orange, isWorking: false)
        }
    }

    private struct Presentation {
        let message: String
        let symbol: String
        let tint: Color
        let isWorking: Bool
    }
}
