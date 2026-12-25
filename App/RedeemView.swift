import StoreKit
import SwiftUI

extension View {
    /// Bản thử nội bộ nhận mã tặng của Pums. Bản App Store mở bảng nhập mã của Apple.
    @ViewBuilder func redeemCode(isPresented: Binding<Bool>) -> some View {
        if AppInfo.usesGiftCodes {
            sheet(isPresented: isPresented) { RedeemView().presentationDetents([.medium, .large]).presentationBackground(.black) }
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
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Spacer()
                Button("Đóng", systemImage: "xmark") { dismiss() }.labelStyle(.iconOnly).buttonStyle(.glass)
            }
            // Tờ giấy đang gấp mở ra khi mã đúng.
            FoldGlyph(closed: isDone ? 0 : 1)
                .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 72, height: 53)
                .animation(reduceMotion ? nil : Motion.fold, value: isDone)
                .accessibilityHidden(true)
            if isDone {
                Text("Bạn đang dùng Pro").font(.title2.bold())
                if let text = pro.giftText { Text(text).font(.title3).foregroundStyle(.secondary) }
                Button("Xong") { dismiss() }.buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black).controlSize(.extraLarge)
            } else {
                TextField("Nhập mã", text: $code, prompt: Text(verbatim: "XXXX-XXXX-XXXX-XXXX"))
                    .font(.system(.title3, design: .monospaced, weight: .medium))
                    .multilineTextAlignment(.center)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .onSubmit(redeem)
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
                    .buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black).controlSize(.extraLarge)
                    .disabled(GiftCode.clean(code).count < GiftCode.length)
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .sensoryFeedback(.success, trigger: isDone)
        .sensoryFeedback(.error, trigger: misses)
        .onAppear { isFocused = true }
    }

    private func redeem() {
        guard GiftCode.clean(code).count == GiftCode.length else { return }
        Task {
            switch await pro.redeem(code) {
            case .added:
                isFocused = false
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
