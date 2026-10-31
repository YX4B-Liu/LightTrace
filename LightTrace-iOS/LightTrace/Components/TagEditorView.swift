import SwiftUI

/// 标签输入支持回车和添加按钮，统一执行去空格、去重、长度和数量限制。
struct TagEditorView: View {
    @Binding var tags: [String]
    @State private var input = ""
    @State private var message: String?

    private let columns = [GridItem(.adaptive(minimum: 78), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("输入标签", text: $input)
                    .submitLabel(.done)
                    .onSubmit(addTag)
                Button("添加", action: addTag).disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if !tags.isEmpty {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        TagChipView(text: tag) { tags.removeAll { $0 == tag } }
                    }
                }
            }

            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func addTag() {
        guard tags.count < TagRules.maximumCount else {
            message = L10n.text("每张作品最多保存 20 个标签。")
            return
        }
        guard let tag = TagRules.normalized(input) else { return }
        let merged = TagRules.merging(tags, with: [tag])
        guard merged.count > tags.count else {
            message = L10n.text("这个标签已经存在。")
            input = ""
            return
        }
        tags = merged
        input = ""
        message = tag.count >= TagRules.maximumLength ? L10n.text("标签已限制为 20 个字符。") : nil
    }
}
