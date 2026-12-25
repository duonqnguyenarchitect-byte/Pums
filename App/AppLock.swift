import SwiftUI

/// Khoá cả app bằng Face ID. Dùng một cửa sổ riêng nằm trên cùng, nên che được cả những bảng đang mở.
@MainActor @Observable
final class AppLock {
    static let shared = AppLock()
    static let key = "appLock"

    private var window: UIWindow?
    var isCovering: Bool { window != nil }
    private var hasAsked = false

    /// Che ngay khi rời app, để ảnh thu nhỏ trong trình chuyển app cũng không lộ nội dung.
    func cover() {
        // Máy không còn mật mã thì không có gì để xác thực, nên không khoá người dùng ở ngoài.
        guard UserDefaults.standard.bool(forKey: Self.key), Lock.isAvailable, window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        cover.overrideUserInterfaceStyle = .dark
        cover.rootViewController = UIHostingController(rootView: AppLockView { [weak self] in self?.unlock() })
        cover.isHidden = false
        window = cover
        hasAsked = false
    }

    /// Tự hỏi một lần khi quay lại. Người dùng huỷ thì chờ họ bấm nút, không hỏi dồn.
    func ask() {
        guard window != nil, !hasAsked else { return }
        hasAsked = true
        unlock()
    }

    private func unlock() {
        Task {
            guard await Lock.unlock(String(localized: "Mở Pums")), let cover = window else { return }
            window = nil
            UIView.animate(withDuration: 0.35) { cover.alpha = 0 } completion: { _ in cover.isHidden = true }
        }
    }
}

private struct AppLockView: View {
    var unlock: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            Arch().stroke(.white, style: StrokeStyle(lineWidth: 27, lineCap: .round, lineJoin: .round))
                .frame(width: 85, height: 72)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack {
                Spacer()
                Button("Mở khoá", action: unlock).buttonStyle(.glass).controlSize(.extraLarge).tint(.white).padding(.bottom, 40)
            }
        }
    }
}
