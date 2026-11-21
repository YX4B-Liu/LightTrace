# LightTrace 工程总览

> 2026-10-31 由 DeepSeek Harness 拆分整理。
> **本目录 `~/Documents/XCode/LightTrace` 是唯一权威工程位置**，Codex 目录里的副本已归档，
> 不要再在别处改代码。拆分原因、验证记录与回退方式见会话工作区
> `lighttrace-handoff/LightTrace_v5.5-Watch构建报告_2026-10-31.md`。

## 一、目录结构

```
~/Documents/XCode/LightTrace/
├── LightTrace.xcodeproj            # 单一工程：LightTrace + LightTrace Watch 两个 target
├── LightTrace-iOS/                 # iPhone / iPad / Mac Catalyst 源码
│   ├── LightTrace/                 #   45 个 Swift 文件 + Assets + 双语 strings
│   ├── Config/LightTrace-Info.plist
│   └── README.md
├── LightTrace-Watch/               # watchOS 源码
│   └── LightTraceWatch/            #   5 个 Swift 文件 + Assets.xcassets
├── LightTrace.png                  # 图标源图
├── work/                           # 旧的 Xcode DerivedData（已在 .gitignore，可删）
└── _archive/                       # 5.4.1 旧版 + 拆开时的两个旧工程（勿删）
```

> 2026-11-01：**又合并回一个工程了**。原因是 Apple 的配套规则——手表 App 必须内嵌在 iPhone 的
> .app 里（`LightTrace.app/Watch/LightTrace Watch.app`），否则 iOS 一律认为"未安装手表版 App"，
> `WCSession` 直接拒绝通信。源码仍然分 `LightTrace-iOS/` 与 `LightTrace-Watch/` 两个文件夹。
> 内嵌由 `LightTrace` target 的「Embed Watch Content」脚本阶段完成（Xcode 对手写拷贝阶段的
> 跨平台复制会静默跳过，脚本版可验证、行为确定）。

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
- 最低 **watchOS 9.0**，`TARGETED_DEVICE_FAMILY = 4`（仅手表）

本机已装 watchOS 26.5 运行时（2026-10-31）。模拟器实测：

```bash
xcodebuild -project LightTraceWatch.xcodeproj -scheme "LightTrace Watch" \
  -destination 'platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)' \
  -derivedDataPath /tmp/lt-watch-sim build          # → BUILD SUCCEEDED

xcrun simctl boot 1CA76408-047D-437B-B8A0-4F797A084B0A
xcrun simctl install  <UDID> "/tmp/lt-watch-sim/Build/Products/Debug-watchsimulator/LightTrace Watch.app"
xcrun simctl launch   <UDID> com.Junwei-Liu.LightTrace.watchkitapp
```

真机（`Liu's Apple Watch`）需要 Personal Team 签名后再跑一次。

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
- 本目录已建立 Git 仓库（首个提交 `5334d3a`，69 个文件入库）。`work/`、`_archive/`、`outputs/` 已排除。
  改完先 `git status` 看差异、`git commit` 留基线；出错直接 `git checkout .` 回退。
- 提交身份目前是仓库本地配置（`Junwei Liu / junwei@local`），要换成本人信息：
  `git config user.name "你的名字"; git config user.email "你的邮箱"`。
- 两台设备上的版本号要一起升：iPhone 在 `LightTrace-iOS`，手表在 `LightTrace-Watch`，两边 `CURRENT_PROJECT_VERSION` 目前都是 13。

## 六、watchOS 9 兼容与图标（2026-10-31 补）

- 部署目标由 10.0 降到 **9.0**：`WATCHOS_DEPLOYMENT_TARGET = 9.0`（Debug/Release 各一处）。
- `ContentUnavailableView`（watchOS 10 才有）已替换为手写的 `WatchEmptyStateView`，
  观感保持一致：图标 → 标题 → 说明。用 `swiftc -target arm64_32-apple-watchos9.0 -typecheck`
  验证过五个源文件在 9.0 下无 API 可用性问题。
- 图标与 iPhone 完全一致：直接使用 iPhone 工程里的
  `LightTrace-iOS/LightTrace/Assets.xcassets/AppIcon.appiconset/AppIcon.png`
  （它是根目录 `LightTrace.png` 去掉透明通道后的 1024×1024 版本），
  watch 端 `Contents.json` 声明为 `platform: watchos, universal, 1024x1024`。
  两边的图标文件 md5 相同（`3d287d76…`），将来换图标要一起换。

## 七、云端 AI 多服务商与手表同步（2026-10-31 晚）

### AI：不再只绑 Qwen

| 服务商 | 模型 | 图片输入 | 说明 |
|---|---|---|---|
| 阿里云百炼 | `qwen3.6-flash` | ✅ | 原有实现，compatible-mode，沿用旧 Key |
| DeepSeek | `deepseek-flash`（V4.1-Flash-1017） | ✅ | `https://api.deepseek.com`，一张图最多 1024 tokens |

- 目录在 `LightTrace/Models/AIProvider.swift`，请求在 `LightTrace/Services/AIVisionService.swift`，
  两者是**唯一**知道 baseURL / 模型 ID 的地方，视图只读目录。
- 选了不支持图片的模型时，设置页出现橙色提示，分析入口直接拒绝并回退本地 Vision。
- 思考模式两家字段不同：DeepSeek `{"thinking":{"type":"disabled"}}`，Qwen `enable_thinking: false`，
  都由 `BodyOptions` 按服务商注入；不传 `temperature`（DeepSeek 思考模式会忽略它）。
- Keychain 按服务商分区：`com.lighttrace.qwen-cloud` / `com.lighttrace.deepseek-cloud`，
  **切换服务商不会覆盖另一个的 Key**。

### 手表同步：自动 + 手动

| 触发 | 场景 |
|---|---|
| 自动 | 作品增删改、App 回到前台、WCSession 激活 |
| 手动 | 设置页 → Apple Watch → 「立即同步」 |
| 手表请求 | 手表列表下拉刷新，发 `request: sync` 让 iPhone 回推 |

同一份 `WatchPortfolioSync` 里三条路径都走 `publish()`，状态（同步中 / 已推送 N 件 / 失败原因）
和上次同步时间直接显示在设置页，方便判断到底是"没同步"还是"同步失败"。

## 八、v5.6（Build 14）—— 按反馈修正

| 问题 | 处理 |
|---|---|
| DeepSeek 报 `Authentication Fails` | **不是代码问题，是 Key 本身无效**（HTTP 401）。已把 401/402/429 映射成中文可读提示，并新增「验证 Key 是否可用」按钮，存完就能当场验一次 |
| 不要再选模型 | 删掉模型 Picker，改为只读展示；默认 **DeepSeek + `deepseek-flash`（V4.1 Flash）**，旧版本存过的非视觉模型（如 `deepseek-v4-pro`）读取时自动纠正 |
| 自动同步开关"打开时全白" | 根视图 `.tint(.primary)` 让开关在浅色下变成白底白钮；该开关显式 `.tint(.green)` |
| 物理手表一直"正在连接" | 不是编译问题：`Developer Mode` 已开，但开发者镜像没挂上。Xcode 报 `may need to be unlocked to recover from previously reported preparation errors` → 解锁手表、放充电器上、靠近 Mac 重试 |

验证方式：iOS/手表均 `BUILD SUCCEEDED`；模拟器实测开关颜色、Apple Watch 分区、
`Provider → DeepSeek`（默认值已写入容器 `lighttrace.ai.provider/model`）；
`curl` 复现 DeepSeek 401，确认返回结构与错误映射一致。

## 九、2026-11-01 修复：手表 App 未内嵌导致无法同步

**现象**：iPhone 端提示"尚未安装手表版 App"，照片同步不了。

**原因**：之前拆成两个独立工程后，手表 App 不在 iPhone 的包里。iOS 判断"配套手表 App 是否安装"
是看自己 bundle 里有没有 `Watch/<watch app>.app`，没有就永远报未安装，`updateApplicationContext` 直接失败。
这不是同步代码的问题。

**修复**：合并为单工程（源码目录不变），并让 `LightTrace` target 把手表产物拷进
`$(CONTENTS_FOLDER_PATH)/Watch`。验证：

```
$ ls LightTrace.app/Watch/
LightTrace Watch.app

$ plutil -p LightTrace.app/Watch/LightTrace Watch.app/Info.plist
CFBundleIdentifier             = com.Junwei-Liu.LightTrace.watchkitapp
WKCompanionAppBundleIdentifier = com.Junwei-Liu.LightTrace
```

**使用**：打开 `LightTrace.xcodeproj` → scheme `LightTrace` → 跑在你的 iPhone 16 Pro 上。
Xcode 安装时会把手表 App 一并推到已配对的手表；之后手表端才能出现在"已安装"列表里。
（前提仍是：手表解锁、开发者模式开启、靠近 Mac。）

## 十、v5.7（Build 15）：同步改为「全量 + 原图」

按需求改掉了两个限制：**不再只传 12 件**、**不再传 120px 缩略图**。

| 项 | v5.6 | v5.7 |
|---|---|---|
| 作品数量 | 最多 12 件、52 KB 预算 | **全部作品** |
| 图片 | 120px 缩略图，随 applicationContext 走 | **原图** `work.imageData`，逐张 `transferFile` |
| 传输通道 | `updateApplicationContext` 单一通道 | 清单走 applicationContext，原图走文件传输 |
| 重传 | 每次全量 | 按 SHA256 内容哈希去重，只传变化的 |
| 删除 | — | 清单里没有的作品，手表端自动删掉本地原图 |

**为什么必须换通道**：`applicationContext` 的载荷上限只有几十 KB 到 ~262 KB，一张 2000px JPEG
就 0.5–1 MB，放不进去；`transferFile` 是排队式文件传输，没有这个限制。

**手表端的取舍**：原图会完整落盘（`Documents/Photos/<uuid>.jpg`），但列表行为了不把几十张原图
全读进内存，用 ImageIO 现场降采样成 120px 显示；详情页读的是原图本身。也就是说
**传输的是原图，省内存只是渲染手段**。

**注意**：首次同步几十张原图会比较慢，请把 iPhone 保持在前台；之后只传有变化的照片。

## 十一、2026-11-01：Mac 支持 + 手表安装方式（版本号不变，仍 5.7 / 15）

### Mac 上运行（Mac Catalyst）

`LightTrace` target 已开启：

```
SUPPORTS_MACCATALYST = YES
SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = YES
SUPPORTED_PLATFORMS = "iphoneos iphonesimulator macosx"
```

即：**在 Mac 上跑的是 iPad 布局的 Catalyst 版**（宽屏时自动变成侧栏式双栏）。
构建/运行：

```bash
open LightTrace.xcodeproj
# scheme 选 LightTrace，目的地选「My Mac (Designed for iPad)」或「My Mac (Mac Catalyst)」
```

命令行验证：

```bash
xcodebuild -project LightTrace.xcodeproj -scheme LightTrace \
  -destination 'platform=macOS,variant=Mac Catalyst' build
# → BUILD SUCCEEDED
```

Mac 上没有 WatchConnectivity 通道，因此 `WatchPortfolioSync` 提供了一份 Catalyst 空实现：
设置页里 Apple Watch 分区仍会显示，但状态固定为「此设备不支持与 Apple Watch 同步」，
不会假装成功。照片、地图、AI、导入导出等功能在 Mac 上照常可用。

### 手表 App 怎么装到物理手表

**注意：在 Xcode 里 Run iPhone 的 scheme 不会把手表 App 装到手表上。**
两者是同一个工程里的两个 target，但运行目标不同：

| 想装什么 | 选哪个 scheme | 目的设备 |
|---|---|---|
| iPhone / iPad / Mac 的 App | `LightTrace` | 你的 iPhone 16 Pro / My Mac |
| 手表 App | `LightTrace Watch` | Liu's Apple Watch |

装手表 App 有两种方式：

```bash
# 方式一：脚本（构建 + 安装一步到位）
./scripts/install-watch.sh

# 方式二：Xcode
open LightTrace.xcodeproj    # scheme 选 LightTrace Watch，目的地选手表，Run
```

**前提**（缺一不可，这也是之前一直卡在"正在连接"的原因）：

1. 手表已与 iPhone 配对，iPhone 就在旁边并且已解锁；
2. 手表解锁、**放在充电器上**、靠近 Mac；
3. 手表已开「设置 → 隐私与安全性 → 开发者模式」；
4. 首次安装需要挂载开发者镜像（`ddiServicesAvailable: true`），通常 1–2 分钟。

Personal Team 的签名 7 天过期，过期后重跑一次脚本即可。

## 十二、v5.7.1（Build 16）：同步进度条

设置页 → Apple Watch 里新增真实进度条，右侧跟 `x/y`：

- 分母 `y` = 本轮需要送达的原图张数（全部作品数量）
- 分子 `x` = 已经确认送达的张数（`WCSessionDelegate.session(_:didFinish:)` 回调驱动）
- 已经是最新的照片一开始就计入分子，进度条从 0 走到 100%，不会一上来就从半截开始
- 传输失败时进度条停在原位，并给出「部分原图传输失败，可再次同步重试。」

进度是**回调实测**，不是定时器估的：每张原图送达后由系统回调推进一次。

## 分享与自动分析（2026-11-22 · v5.7.2）

### 分享海报

- **详情页右上角「⋯」** → 分享海报 / 保存原图到相册
- **作品网格长按** → 同样两项

「分享海报」实时渲染一张 **1080×1440** 的海报：

```
┌──────────────────────┐
│   [ 照片，4:3 裁切 ]   │
│                      │
│  标题（衬线体）         │
│  地点 · 日期 · ★★★★    │
│  ─────────────────    │
│  ▪ 光迹 LIGHTTRACE     │
└──────────────────────┘
```

米白底 + 深灰字 + 橙色点缀，没有额外装饰；交给系统分享面板后，
在面板里选「存储图像」也能存进相册。

### 保存原图（含时间与地点）

- 优先写入**导入时保留的原始字节**（HEIC / JPEG / DNG 原样），不是 2000px 的处理版本。
- 原图已带拍摄时间与 GPS 时**原样写入，不重新编码**；缺失才补齐 EXIF 与 GPS。
- 同时设置相册资源的 `creationDate` 与 `location`，在系统相册里时间、地点都正确。
- 只申请「仅添加」权限，不读取相册。
- 旧作品没有保留原始字节，会自动退回使用已存储的图像数据。

### 自动分析

添加照片后，如果**设备联网且已配置 API Key**，会按顺序自动调用云端模型分析每一张，
不需要再手动点「分析照片」。串行请求，避免一次并发十几个。
离线或未配置 Key 时仍先给本地 Vision 建议，工具栏里的「分析照片」按钮保留作手动重试。

### 选片上限

图片选择上限从 12 张提高到 **30 张**。

### 深色模式细节

筛选与排序页**只有两个开关**用绿色（深色模式下原本是白底白钮），
其余控件保持系统默认（深色白、浅色黑），不做额外着色。

### 地图选择拍摄地点

导入页每个作品的地点行右侧有一个地图按钮：

- 打开全屏地图，**点地图任意位置落针**（红色图钉），可以继续点别处改位置
- 顶部搜索框输入地名（如「西湖」），从联想结果里点一条，地图会**直接跳到该位置**
- 落针后底部实时显示反向地理编码得到的地址，点「使用此地点」写入经纬度与地点名
- 对没有 GPS 数据的照片（截图、旧相机照片）同样有效

地图选点在三个地方都能用：

| 位置 | 入口 |
|---|---|
| 导入作品 | 地点行右侧的地图图标 |
| 编辑已保存作品 | 「编辑作品」→「地图位置」→「在地图上选择地点」 |
| 浏览作品时 | 右上角「⋯」→「在地图上修改地点」 |

调用的是 `MapKit` + `MKLocalSearchCompleter`，不依赖任何第三方地图 SDK。
