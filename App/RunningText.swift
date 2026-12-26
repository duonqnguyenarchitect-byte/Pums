import SwiftUI

/// Câu trả lời hiện ra bằng chữ chạy. Mô hình trả chữ theo từng cụm; ở đây chia nhỏ ra để chữ chạy đều.
struct RunningText: View {
    var text: String
    /// Còn chữ sẽ tới nữa, nên chạy hết phần đang có vẫn chưa phải là xong.
    var isWriting: Bool
    var finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int

    init(_ text: String, isWriting: Bool, hasRun: Bool, finish: @escaping () -> Void) {
        self.text = text
        self.isWriting = isWriting
        self.finish = finish
        _shown = State(initialValue: hasRun ? .max : 0)
    }

    var body: some View {
        Text(shown >= text.count ? text : String(text.prefix(shown)))
            .textSelection(.enabled)
            // VoiceOver đọc cả câu, không đọc từng mẩu.
            .accessibilityLabel(text)
            .task(id: "\(isWriting)\(text)") {
                guard shown != .max else { return }
                while !reduceMotion, shown < text.count {
                    // Càng chậm hơn mô hình thì chạy càng nhanh để đuổi kịp.
                    shown = min(text.count, shown + max(1, (text.count - shown) / 40))
                    try? await Task.sleep(for: .milliseconds(16))
                    if Task.isCancelled { return }
                }
                shown = text.count
                if !isWriting { finish() }
            }
    }
}
