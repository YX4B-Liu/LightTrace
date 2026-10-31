# LightTrace 工程总览

> 2026-10-31 由 DeepSeek Harness 拆分整理。拆分原因、验证记录与回退方式见交付文档
> `LightTrace_v5.5-Watch构建报告_2026-10-31.md`（在会话工作区的 `lighttrace-handoff/` 下）。

## 一、目录结构

```
wo/
├── LightTrace-iOS/                 # iPhone / iPad / Mac Catalyst —— 日常开发主工程
│   ├── LightTrace.xcodeproj        #   只剩 LightTrace 一个 target
│   ├── LightTrace/                 #   45 个 Swift 文件 + Assets + 双语 strings
│   ├── Config/LightTrace-Info.plist
│   └── README.md                   #   应用功能说明（拆分前就有）
├── LightTrace-Watch/               # watchOS 独立工程
│   ├── LightTraceWatch.xcodeproj   #   单 target watchOS App（SwiftUI，watchOS 10+）
│   └── LightTraceWatch/            #   5 个 Swift 文件 + Assets.xcassets
└── _archive/                       # 拆分前的原工程 + 旧 DerivedData（勿删，回退用）
```

**为什么拆**：拆分前 Watch app 以「target 依赖 + Embed Watch Content」焊在 iPhone target 上，
本机缺少 watchOS 26.5 平台组件，Xcode 会直接拒绝**整个** scheme（连 iPhone 都编不了）。
拆开后 iPhone 工程不再引用任何 watchOS 产物，可以独立构建、独立真机调试；
Watch 工程也不再被 iPhone 的 SDK 域污染。

## 二、打开与构建

### iPhone / iPad

```bash
open LightTrace-iOS/LightTrace.xcodeproj      # scheme 选 LightTrace，目标选你的 iPhone 16 Pro
```

命令行验证（本机已实测通过）：

```bash
cd LightTrace-iOS
xcodebuild -project LightTrace.xcodeproj -scheme LightTrace \
           -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/lt build
# → ** BUILD SUCCEEDED **
```

- Bundle ID `com.Junwei-Liu.LightTrace`，Marketing 5.5 / Build 13，最低 iOS 17.0
- 签名：Automatic，Team `W26SXP23L3`（Personal Team）
- 该工程里仍保留 `LightTrace/Services/WatchPortfolioSync.swift`——iPhone 侧负责把作品快照推给手表，
  只是不再负责「打包手表 App」。

### Apple Watch

```bash
open LightTrace-Watch/LightTraceWatch.xcodeproj   # scheme 选 LightTrace Watch
```

- Bundle ID `com.Junwei-Liu.LightTrace.watchkitapp`
- `WKCompanionAppBundleIdentifier = com.Junwei-Liu.LightTrace`，`WKApplication = true`
- 最低 watchOS 10.0，`TARGETED_DEVICE_FAMILY = 4`（仅手表）

**当前环境限制**：本机 Xcode 26.6 只装了 iOS 26.5 运行时，没有 watchOS 平台组件，
所以 Xcode 会提示 `watchOS 26.5 must be installed`，**无法在这里运行或安装到手表**。
装好之后（Xcode → Settings → Components）即可直接用 `LightTrace Watch` scheme 跑到
已配对的 Apple Watch（系统里能看到「Liu's Apple Watch」）。

## 三、两个工程之间的数据契约

手表不读 SwiftData，只接收 iPhone 推送的轻量快照。两侧各有一份结构体，**字段必须保持一致**：

```
WatchPortfolioSnapshot { updatedAt: Date, works: [WatchPortfolioItem] }
WatchPortfolioItem     { id, title, locationName, shootingDate, category, isFavorite, rating, thumbnailData }
```

| 位置 | 角色 |
|---|---|
| `LightTrace-iOS/LightTrace/Services/WatchPortfolioSync.swift` | 编码端：精选优先、最多 12 条、52 KB 预算、缩略图压到 120px |
| `LightTrace-Watch/LightTraceWatch/Models/WatchPortfolioItem.swift` | 解码端：同一份 JSON |

**改任何一侧的字段，另一侧必须同步改**，否则手表端会静默解析失败（`try?` 吞掉错误）。

## 四、Phase 2：把手表 App 装回 iPhone 包（等 watchOS 平台可用后再做）

目前两个工程各自独立，适合开发调试；但正式分发时，Apple 要求 Watch App 嵌在 iOS App 包里。
两种恢复方式：

**A. 加回 target（推荐，Codex 原来的做法）**
1. 打开 `LightTrace-iOS/LightTrace.xcodeproj`，File → Add Files 加入 `LightTrace-Watch/LightTraceWatch.xcodeproj`；
2. 选中 LightTrace target → Build Phases → 加 `Dependencies` 指向 `LightTrace Watch`；
3. Build Phases 加 `Copy Files`，Destination 选 `Wrapper` → 子路径 `$(CONTENTS_FOLDER_PATH)/Watch`，加入 `LightTrace Watch.app`；
4. 注意：这一步会让 iPhone 构建重新依赖 watchOS 平台组件，**没装平台时不要做**。

**B. 只做本地联调**
装好 watchOS 平台后，先单独装 Watch App 到手表，再装 iPhone App，让 `WCSession` 自行配对。
若系统提示「找不到配套 App」，说明必须走 A。

## 五、注意事项

- `_archive/` 里是拆分前的完整原工程（含 `Embed Watch Content` 的旧 pbxproj）。任何时候想回到拆分前，从那里取。
- 工程仍**没有 Git**。动结构或改数据模型前，先建仓库或 `rsync` 一份基线。
- 两台设备上的版本号要一起升：iPhone 在 `LightTrace-iOS`，手表在 `LightTrace-Watch`，两边 `CURRENT_PROJECT_VERSION` 目前都是 13。
