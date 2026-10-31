import Foundation

/// 全项目共用日期格式，避免每个卡片重复创建 Formatter。
enum DateFormatterUtility {
    private static let chineseDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()

    private static let englishDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()

    static var workDate: DateFormatter {
        AppLanguage.current == .chinese ? chineseDate : englishDate
    }
}
