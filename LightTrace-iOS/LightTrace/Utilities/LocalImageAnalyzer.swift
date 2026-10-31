import Foundation
import Vision
import UIKit

/// 使用 Apple Vision 的设备端分类器。以置信度加权多个结果，避免单个低置信度标签误导分类。
enum LocalImageAnalyzer {
    struct Analysis: Sendable {
        let suggestedTitle: String
        let category: PhotoCategory
        let suggestedLocation: String?
    }

    private struct Candidate: Sendable {
        let identifier: String
        let confidence: Float
    }

    private struct RecognizedText: Sendable {
        let value: String
        let confidence: Float
    }

    static func analyze(
        data: Data,
        language: AppLanguage = .current,
        dataIsPrepared: Bool = false,
        detectLocation: Bool = true
    ) async -> Analysis {
        await Task.detached(priority: .utility) {
            let analysisData: Data?
            if dataIsPrepared {
                analysisData = data
            } else {
                analysisData = ImageProcessor.prepareForStorage(
                    data: data,
                    maxDimension: 768,
                    compressionQuality: 0.76
                )
            }
            guard let analysisData else {
                return fallback(language: language)
            }

            let request = VNClassifyImageRequest()
            request.revision = VNClassifyImageRequestRevision2
            let textRequest: VNRecognizeTextRequest? = detectLocation ? makeLocationTextRequest(language: language) : nil
            var requests: [VNRequest] = [request]
            if let textRequest { requests.append(textRequest) }
            let handler = VNImageRequestHandler(data: analysisData, orientation: .up, options: [:])
            do {
                // 分类和地点文字识别共享同一次图片解码，避免为 OCR 再读取一遍照片。
                try handler.perform(requests)
                let candidates = (request.results ?? [])
                    .filter { $0.confidence >= 0.012 }
                    .prefix(30)
                    .map { Candidate(identifier: $0.identifier.lowercased(), confidence: $0.confidence) }
                let baseAnalysis = candidates.isEmpty
                    ? fallbackAnalysis(from: analysisData, language: language)
                    : makeAnalysis(from: candidates, fallbackData: analysisData, language: language)
                let recognizedTexts = (textRequest?.results ?? []).compactMap { observation -> RecognizedText? in
                    guard let candidate = observation.topCandidates(1).first,
                          candidate.confidence >= 0.48 else { return nil }
                    return RecognizedText(value: candidate.string, confidence: candidate.confidence)
                }
                return Analysis(
                    suggestedTitle: baseAnalysis.suggestedTitle,
                    category: baseAnalysis.category,
                    suggestedLocation: detectLocation
                        ? suggestedLocation(from: candidates, texts: recognizedTexts, language: language)
                        : nil
                )
            } catch {
                return fallbackAnalysis(from: analysisData, language: language)
            }
        }.value
    }

    private static func makeLocationTextRequest(language: AppLanguage) -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = language == .chinese
            ? ["zh-Hans", "en-US"]
            : ["en-US", "zh-Hans"]
        // 忽略画面中极小的装饰文字，减少计算量和误识别。
        request.minimumTextHeight = 0.025
        return request
    }

    /// 从设备端分类标签和照片中的路牌/校名等文字推断地点。
    /// 只有明确地标或带地点后缀的高置信度文字才会返回结果。
    private static func suggestedLocation(
        from candidates: [Candidate],
        texts: [RecognizedText],
        language: AppLanguage
    ) -> String? {
        let corpus = (candidates.filter { $0.confidence >= 0.04 }.map(\.identifier) + texts.map(\.value))
            .joined(separator: " ")
            .lowercased()

        let landmarks: [([String], String, String)] = [
            (["玄武湖", "xuanwu lake"], "南京玄武湖", "Xuanwu Lake, Nanjing"),
            (["武汉东湖", "东湖风景区", "east lake wuhan"], "武汉东湖", "East Lake, Wuhan"),
            (["西湖", "west lake hangzhou"], "杭州西湖", "West Lake, Hangzhou"),
            (["故宫", "forbidden city"], "北京故宫", "Forbidden City, Beijing"),
            (["天坛", "temple of heaven"], "北京天坛", "Temple of Heaven, Beijing"),
            (["长城", "great wall of china"], "中国长城", "Great Wall of China"),
            (["东方明珠", "oriental pearl tower"], "上海东方明珠", "Oriental Pearl Tower, Shanghai"),
            (["外滩", "the bund"], "上海外滩", "The Bund, Shanghai"),
            (["埃菲尔铁塔", "eiffel tower"], "巴黎埃菲尔铁塔", "Eiffel Tower, Paris"),
            (["自由女神像", "statue of liberty"], "纽约自由女神像", "Statue of Liberty, New York"),
            (["金门大桥", "golden gate bridge"], "旧金山金门大桥", "Golden Gate Bridge, San Francisco"),
            (["富士山", "mount fuji"], "日本富士山", "Mount Fuji, Japan"),
            (["悉尼歌剧院", "sydney opera house"], "悉尼歌剧院", "Sydney Opera House"),
            (["大本钟", "big ben"], "伦敦大本钟", "Big Ben, London")
        ]
        if let landmark = landmarks.first(where: { aliases, _, _ in
            aliases.contains { corpus.contains($0) }
        }) {
            return language == .chinese ? landmark.1 : landmark.2
        }

        let chineseMarkers = [
            "国家公园", "森林公园", "湿地公园", "地质公园", "风景区", "旅游区", "植物园",
            "博物馆", "美术馆", "图书馆", "体育场", "火车站", "高铁站", "机场", "大学",
            "学院", "中学", "小学", "公园", "广场", "古城", "寺", "塔", "湖", "山",
            "街", "路", "巷", "社区"
        ]
        let englishMarkers = [
            "national park", "forest park", "university", "college", "school", "station",
            "airport", "museum", "gallery", "library", "stadium", "botanical garden", "park",
            "lake", "mount", "street", "road", "avenue", "square", "temple", "tower", "bridge"
        ]

        let ranked = texts.compactMap { text -> (String, Float)? in
            var value = text.value
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            value = value.replacingOccurrences(of: "欢迎来到", with: "")
            if value.lowercased().hasPrefix("welcome to ") {
                value = String(value.dropFirst("welcome to ".count))
            }
            value = value.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            guard (2...36).contains(value.count),
                  !value.contains("http"), !value.contains("@") else { return nil }

            let lowered = value.lowercased()
            let matchedChinese = chineseMarkers.first { lowered.contains($0) && lowered != $0 }
            let matchedEnglish = englishMarkers.first { lowered.contains($0) && lowered != $0 }
            guard matchedChinese != nil || matchedEnglish != nil else { return nil }

            // 地点后缀越具体越优先；OCR 置信度相同时避免选择过长的广告句。
            let specificity = Float((matchedChinese?.count ?? matchedEnglish?.count ?? 0)) / 100
            let lengthPenalty = Float(max(value.count - 24, 0)) / 100
            return (value, text.confidence + specificity - lengthPenalty)
        }
        .sorted { $0.1 > $1.1 }

        return ranked.first?.0
    }

    private static func makeAnalysis(
        from candidates: [Candidate],
        fallbackData: Data,
        language: AppLanguage
    ) -> Analysis {
        let keywordGroups: [PhotoCategory: [String: Double]] = [
            .landscape: [
                "waterfall": 2.8, "cascade": 2.8, "mountain": 2.4, "valley": 2.2,
                "lake": 2.2, "river": 2.0, "ocean": 2.2, "sea": 2.1, "beach": 1.9,
                "landscape": 2.7, "scenic": 1.8, "cliff": 2.0, "canyon": 2.2,
                "forest": 1.7, "snow": 1.5, "sunset": 1.5, "sunrise": 1.5
            ],
            .city: [
                "city": 2.7, "cityscape": 3.0, "urban": 2.5, "street": 1.8,
                "downtown": 2.8, "traffic": 1.8, "metropolis": 2.8, "skyline": 2.6
            ],
            .campus: [
                "school": 3.0, "campus": 3.2, "classroom": 3.0, "student": 2.1,
                "playground": 2.0, "athletic field": 2.4, "school building": 3.2
            ],
            .plant: [
                "flower": 3.0, "blossom": 3.0, "flora": 2.7, "petal": 2.8,
                "leaf": 2.2, "plant": 2.2, "botanical": 2.8, "houseplant": 3.0
            ],
            .architecture: [
                "architecture": 3.0, "building": 2.1, "bridge": 2.8, "tower": 2.6,
                "temple": 2.8, "church": 2.7, "monument": 2.9, "skyscraper": 2.8,
                "facade": 2.8, "castle": 2.8
            ],
            .travel: [
                "airplane": 2.8, "aircraft": 2.8, "train": 2.6, "luggage": 3.0,
                "tourism": 2.6, "vacation": 2.4, "journey": 2.5, "travel": 2.5
            ]
        ]

        var scores: [PhotoCategory: Double] = [:]
        for candidate in candidates {
            let labels = normalizedLabels(candidate.identifier)
            let confidence = Double(candidate.confidence)
            for (category, keywords) in keywordGroups {
                for (keyword, weight) in keywords where labels.contains(where: {
                    $0 == keyword || $0.contains(keyword)
                }) {
                    scores[category, default: 0] += confidence * weight
                }
            }
        }

        let ranked = scores.sorted { $0.value > $1.value }
        let best = ranked.first
        let runnerUpScore = ranked.dropFirst().first?.value ?? 0
        // 至少需要可解释的累计证据，并要求与第二名拉开差距；否则宁可归为“其他”。
        let category: PhotoCategory
        if let best, best.value >= 0.16, best.value >= runnerUpScore * 1.12 {
            category = best.key
        } else {
            category = .other
        }

        if category == .other {
            let colorFallback = fallbackAnalysis(from: fallbackData, language: language)
            if colorFallback.category != .other { return colorFallback }
        }

        return Analysis(
            suggestedTitle: specificTitle(from: candidates, category: category, language: language),
            category: category,
            suggestedLocation: nil
        )
    }

    private static func normalizedLabels(_ identifier: String) -> [String] {
        identifier
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
    }

    /// 标题只使用置信度较高且与主体对应的标签，避免由背景中的小物体起名。
    private static func specificTitle(
        from candidates: [Candidate],
        category: PhotoCategory,
        language: AppLanguage
    ) -> String {
        let reliableText = candidates
            .filter { $0.confidence >= 0.06 }
            .flatMap { normalizedLabels($0.identifier) }
            .joined(separator: " ")

        let rules: [([String], String, String)] = [
            (["waterfall", "cascade"], "瀑布奔流", "Falling Water"),
            (["flower", "blossom", "petal"], "花间色彩", "Among the Blooms"),
            (["mountain", "alpine"], "远山层叠", "Distant Ridges"),
            (["lake"], "湖面微光", "Light Across the Lake"),
            (["river"], "河流远去", "River Passage"),
            (["ocean", "sea", "beach"], "海岸之间", "Along the Coast"),
            (["sunset"], "暮色天际", "Edge of Dusk"),
            (["sunrise"], "晨光初现", "First Light"),
            (["forest", "woodland"], "林深之处", "Into the Woods"),
            (["cityscape", "skyline"], "城市天际", "Urban Horizon"),
            (["street", "urban"], "街巷片刻", "Street Interval"),
            (["bridge"], "桥的延伸", "Across the Bridge"),
            (["building", "architecture", "facade"], "建筑之间", "Architectural Lines"),
            (["school", "campus", "classroom"], "校园一隅", "Campus Corner"),
            (["airplane", "aircraft"], "云端旅程", "Journey Above"),
            (["train", "railway"], "沿轨远行", "Along the Rails")
        ]
        if let match = rules.first(where: { keywords, _, _ in
            keywords.contains { reliableText.contains($0) }
        }) {
            return language == .chinese ? match.1 : match.2
        }

        return switch (category, language) {
        case (.landscape, .chinese): "自然之间"
        case (.landscape, .english): "Natural Layers"
        case (.city, .chinese): "城市片刻"
        case (.city, .english): "City Interval"
        case (.campus, .chinese): "校园一隅"
        case (.campus, .english): "Campus Corner"
        case (.plant, .chinese): "植物细语"
        case (.plant, .english): "Botanical Detail"
        case (.architecture, .chinese): "建筑线条"
        case (.architecture, .english): "Architectural Lines"
        case (.travel, .chinese): "旅途所见"
        case (.travel, .english): "Along the Journey"
        case (.other, .chinese): "未命名作品"
        case (.other, .english): "Untitled Work"
        }
    }

    /// Vision 不可用时，仅在颜色证据明显时提供宽泛建议，避免把普通照片误判成风景。
    private static func fallbackAnalysis(from data: Data, language: AppLanguage) -> Analysis {
        guard let image = ImageProcessor.thumbnail(data: data, maxPixelSize: 64)?.cgImage else {
            return fallback(language: language)
        }
        let width = image.width
        let height = image.height
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return fallback(language: language)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var magenta = 0
        var green = 0
        let count = max(width * height, 1)
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            let red = Double(pixels[offset]) / 255
            let g = Double(pixels[offset + 1]) / 255
            let blue = Double(pixels[offset + 2]) / 255
            if red > 0.48, blue > 0.34, red > g * 1.25, blue > g * 1.08 { magenta += 1 }
            if g > 0.28, g > red * 1.18, g > blue * 1.10 { green += 1 }
        }
        let magentaRatio = Double(magenta) / Double(count)
        let greenRatio = Double(green) / Double(count)
        if magentaRatio > 0.06 {
            return Analysis(
                suggestedTitle: language == .chinese ? "花间色彩" : "Among the Blooms",
                category: .plant,
                suggestedLocation: nil
            )
        }
        if greenRatio > 0.38 {
            return Analysis(
                suggestedTitle: language == .chinese ? "林间绿意" : "Woodland Green",
                category: .landscape,
                suggestedLocation: nil
            )
        }
        return fallback(language: language)
    }

    private static func fallback(language: AppLanguage) -> Analysis {
        Analysis(
            suggestedTitle: language == .chinese ? "未命名作品" : "Untitled Work",
            category: .other,
            suggestedLocation: nil
        )
    }
}
