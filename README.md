# 光迹 · LightTrace

光迹是一个面向 iPhone、iPad、Mac 和 Apple Watch 的个人摄影作品集。把照片、拍摄地点和当时的故事放在一起，用作品集回看照片，也能在地图上找回拍摄足迹。

当前版本为 **5.7.2（Build 17）**。工程最低部署目标为 iOS／iPadOS 17、macOS 14（Mac Catalyst）和 watchOS 9。

## 主要功能

- **整理作品**：一次导入最多 30 张照片。为作品添加标题、故事、分类、标签、评分和精选标记，支持搜索、组合筛选和排序。
- **查看摄影足迹**：从可用的照片元数据读取拍摄时间与位置。也可以搜索地点或在地图上落针，在导入后继续修改。
- **回看与分享**：支持全屏缩放、照片幻灯片、海报预览与系统分享。可将照片保存到系统相册，优先使用导入时保留的原始文件。
- **AI 整理**：设备端 Vision 提供初步建议。可配置 DeepSeek 或阿里云百炼 Qwen，辅助生成标题、分类、标签、简介及评分。作品故事与 AI 简介分别保存。
- **Apple Watch 伴侣**：在配对手表上浏览作品、查看地点与日期、切换精选。iPhone 上可查看同步进度和手动同步。

## 技术架构

| 技术 | 用途 |
| --- | --- |
| SwiftUI、UIKit、Mac Catalyst | 多平台界面、全屏照片浏览与系统分享 |
| SwiftData | 本地保存作品和元数据，图片使用外部存储属性 |
| PhotosUI、PhotoKit、ImageIO | 系统选片、读取 EXIF、生成缩略图和保存到相册 |
| MapKit、Core Location | 摄影足迹、地点搜索、地图落针和反向地理编码 |
| Vision、URLSession、Keychain | 本地识别、云端 AI 请求和 API Key 存储 |
| WatchConnectivity、CryptoKit | 同步作品清单和图片，用内容哈希避免重复传输 |

主工程位于根目录，一个 Xcode 工程包含 iOS 和 watchOS 两个目标。iOS 源码在 [LightTrace-iOS/LightTrace](LightTrace-iOS/LightTrace)，手表源码在 [LightTrace-Watch/LightTraceWatch](LightTrace-Watch/LightTraceWatch)。两端共用作品清单的数据约定，手表在本机保存已同步的照片。

## 数据与隐私

- **本地作品**：作品、缩略图和可用的原始文件保存在设备上。当前构建关闭了光迹自身的 iCloud 同步。
- **云端 AI**：应用联网且当前服务商已配置 API Key 时，完成选片处理后会自动发起分析，无需先保存作品。也可手动发起分析。服务商收到的是最长边 1024 像素的 JPEG 副本。AI 简介缺少当前语言的版本时，应用也可能将已有简介发送给当前服务商翻译。API Key 分服务商存于本机 Keychain。不配置 Key 仍可使用设备端识别。
- **地图与手表**：地点搜索、反向地理编码使用 Apple 的系统服务。手表同步默认开启，可在设置关闭自动同步。同步时，配对的 Apple Watch 会收到作品清单（含地点名）和应用内的作品图。
- **导出与分享**：保存到系统相册时，照片可能保留或补入拍摄时间和 GPS。海报可能直接显示地点与日期，可在分享前预览。

## 构建与运行

1. 在 Mac 上用 Xcode 打开根目录的 `LightTrace.xcodeproj`，并安装构建所需的 iOS 和 watchOS 平台组件。
2. 在 **Scheme** 中选择 `LightTrace`，再选择 iPhone、iPad 模拟器或 Mac Catalyst 运行目标。要运行手表版，选择 `LightTrace Watch`。
3. 使用真机时，在 **Signing & Capabilities** 中选择自己的 Apple 开发团队。如果需要修改 Bundle ID，请一并更新手表目标的 Bundle ID 和配套 iPhone App 标识。

在项目根目录执行以下命令，可进行无需开发签名的模拟器构建：

```bash
xcodebuild -project LightTrace.xcodeproj -scheme LightTrace \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build

xcodebuild -project LightTrace.xcodeproj -scheme 'LightTrace Watch' \
  -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

---

本 README 的整理与本次源码审查由 **Codex** 完成。
