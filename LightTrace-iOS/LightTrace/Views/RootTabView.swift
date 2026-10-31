import SwiftUI

/// 第四版增加“视频”幻灯片入口，仍只使用本地作品。
struct RootTabView: View {
    @State private var selection: RootTab = .gallery
    @AppStorage(AppLanguage.preferenceKey) private var languagePreference = AppLanguagePreference.system.rawValue

    private var selectedLanguage: AppLanguage {
        AppLanguagePreference(rawValue: languagePreference)?.resolvedLanguage ?? AppLanguage.system
    }

    var body: some View {
        Group {
            #if targetEnvironment(macCatalyst)
            if #available(iOS 18.0, *) {
                tabs
                    .tabViewStyle(.sidebarAdaptable)
                    .frame(minWidth: 900, idealWidth: 1_180, minHeight: 650, idealHeight: 780)
            } else {
                tabs
                    .frame(minWidth: 900, idealWidth: 1_180, minHeight: 650, idealHeight: 780)
            }
            #else
            tabs
            #endif
        }
        .environment(\.locale, selectedLanguage.locale)
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            GalleryView()
                .tabItem { Label("作品", systemImage: "photo.stack") }
                .tag(RootTab.gallery)

            SlideshowView(isActive: selection == .slideshow)
                .tabItem { Label("视频", systemImage: "play.rectangle") }
                .tag(RootTab.slideshow)

            FootprintMapView(isActive: selection == .map)
                .tabItem { Label("足迹", systemImage: "map") }
                .tag(RootTab.map)

            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
                .tag(RootTab.settings)
        }
        .tint(.primary)
        // Tab Bar 使用系统背景，避免视频页的黑色内容穿透后让浅色模式图标消失。
        .toolbarBackground(Color(uiColor: .systemBackground), for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
}

private enum RootTab: Hashable {
    case gallery, slideshow, map, settings
}
