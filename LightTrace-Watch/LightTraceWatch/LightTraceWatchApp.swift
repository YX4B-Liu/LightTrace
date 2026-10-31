import SwiftUI

@main
struct LightTraceWatchApp: App {
    @StateObject private var portfolioStore = WatchPortfolioStore()

    var body: some Scene {
        WindowGroup {
            WatchGalleryView()
                .environmentObject(portfolioStore)
        }
    }
}
