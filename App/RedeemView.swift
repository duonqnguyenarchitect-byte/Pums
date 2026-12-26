import StoreKit
import SwiftUI

extension View {
    /// Bản thử nội bộ nhận mã tặng của Pums. Bản App Store mở bảng nhập mã của Apple.
    @ViewBuilder func redeemCode(isPresented: Binding<Bool>) -> some View {
        if AppInfo.usesGiftCodes {
            sheet(isPresented: isPresented) { RedeemView().presentationDetents([.medium, .large]).presentationBackground(.back) }
        } else {
            offerCodeRedemption(isPresented: isPresented) { _ in Task { await Pro.shared.refresh() } }
        }
    }
}

private struct RedeemView: View {
    @Environment(Pro.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var code = ""
    @State private var problem: String?
    @State private var misses = 0
    @State private var isDone = false

    var body: some View {
        // Cuộn được, vì trên iPhone Duo lúc mở bàn phím che mất nút.
        ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .sensoryFeedback(.success, trigger: isDone)
            .sensoryFeedback(.error, trigger: misses)
    }

    private var content: some View {
        VStack(spacing: 20) {
            HStack {
                Spacer()
                Button("Đóng", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.glass)
            }
            // Tờ giấy đang gấp mở ra khi mã đúng.
            FoldGlyph(closed: isDone ? 0 : 1)
                .stroke(.fore, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 72, height: 53)
                .animation(reduceMotion ? nil : Motion.fold, value: isDone)
                .accessibilityHidden(true)
            if isDone {
                Text("Bạn đang dùng Pro").font(.title2.bold())
                if let text = pro.giftText { Text(text).font(.title3).foregroundStyle(.secondary) }
                Button("Xong") { dismiss() }.buttonStyle(.glassProminent).tint(.fore).foregroundStyle(.back).controlSize(.extraLarge)
            } else {
                CodeField(text: $code, onSubmit: redeem)
                    .accessibilityLabel("Nhập mã")
                    .padding(.vertical, 18).padding(.horizontal, 12)
                    .background(Paper.den.color, in: .rect(cornerRadius: 18))
                    .phaseAnimator(reduceMotion ? [0.0] : [0, -8, 7, -4, 0], trigger: misses) { view, x in view.offset(x: x) } animation: { _ in .snappy(duration: 0.09) }
                    .onChange(of: code) { _, new in
                        problem = nil
                        // Chỉ chia nhóm khi vừa gõ đủ. Sửa chữ sau từng phím làm ô nhập kẹt khi gõ hoặc xoá nhanh.
                        if new.count == GiftCode.length, GiftCode.clean(new).count == GiftCode.length { code = GiftCode.grouped(new) }
                    }
                Text(problem ?? String(localized: "Mã gồm 16 chữ và số.")).font(.footnote).foregroundStyle(.secondary)
                Button("Dùng mã", action: redeem)
                    .buttonStyle(.glassProminent).tint(.fore).foregroundStyle(.back).controlSize(.extraLarge)
                    .disabled(GiftCode.clean(code).count < GiftCode.length)
            }
        }
        .padding(24)
    }

    private func redeem() {
        guard GiftCode.clean(code).count == GiftCode.length else { return }
        Task {
            switch await pro.redeem(code) {
            case .added:
                withAnimation(Motion.page) { isDone = true }
            case .wrong: miss(String(localized: "Mã chưa đúng. Kiểm tra lại từng ký tự nhé."))
            case .used: miss(String(localized: "Mã này đã dùng trên máy này."))
            case .alreadyLifetime: miss(String(localized: "Bạn đã có Pro trọn đời."))
            }
        }
    }

    private func miss(_ text: String) {
        problem = text
        misses += 1
    }
}

/// Ô nhập mã mở bằng bàn phím tiếng Anh. Bàn phím tiếng Việt kiểu Telex đổi "DD" thành "Đ", "AA" thành "Â", nên gõ đúng mã vẫn ra sai.
private struct CodeField: UIViewRepresentable {
    @Binding var text: String
    var onSubmit: () -> Void

    final class Field: UITextField {
        override var textInputMode: UITextInputMode? {
            UITextInputMode.activeInputModes.first { $0.primaryLanguage?.hasPrefix("en") == true } ?? super.textInputMode
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: CodeField
        init(_ parent: CodeField) { self.parent = parent }

        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.onSubmit()
            return false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Field {
        let field = Field()
        let size = UIFont.preferredFont(forTextStyle: .title3, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize
        field.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: .monospacedSystemFont(ofSize: size, weight: .medium))
        field.adjustsFontForContentSizeCategory = true
        field.adjustsFontSizeToFitWidth = true
        field.minimumFontSize = 12
        field.textAlignment = .center
        field.placeholder = "XXXX-XXXX-XXXX-XXXX"
        field.autocapitalizationType = .allCharacters
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.keyboardType = .asciiCapable
        field.returnKeyType = .done
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
    }
}
