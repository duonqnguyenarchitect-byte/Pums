import AuthenticationServices
import AVFoundation
import Speech
import SwiftUI
import UserNotifications

/// Lần mở đầu tiên: thử gấp, đăng nhập, ba câu khảo sát, rồi cho phép quyền truy cập.
struct OnboardingView: View {
    var done: () -> Void
    @Environment(Account.self) private var account
    @State private var step = 0

    var body: some View {
        ZStack {
            Color.back.ignoresSafeArea()
            if step == 0 {
                WelcomeStep { withAnimation(Motion.page) { step = 1 } }.transition(.blurReplace)
            } else if step == 1 {
                SurveyView { withAnimation(Motion.page) { step = 2 } }.transition(.blurReplace)
            } else {
                PermissionStep {
                    done()
                    // Chỉ hỏi lại quyền thông báo khi người dùng đã bật lời nhắc trong khảo sát.
                    Task { await DailyReminder.update() }
                }
                .transition(.blurReplace)
            }
        }
    }
}

private struct WelcomeStep: View {
    var next: () -> Void
    @Environment(Account.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fold = 0.0
    @State private var start: Double?
    @State private var failed = false

    private let lines: [LocalizedStringKey] = [
        "Chị Linh muốn bếp mở về phía đông.", "Phòng làm việc phải thật yên tĩnh.", "Gỗ óc chó, đá xám, không dùng màu vàng.",
        "Gửi hai phương án trước thứ sáu.", "Hỏi lại giá đá ốp bếp.", "Đo cửa sổ phòng khách.",
    ]

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { area in
                let size = CGSize(width: min(area.size.width - 56, 360), height: min(area.size.height - 40, 360))
                VStack(spacing: 14) {
                    PleatedSheet(progress: fold * 0.94, size: size, paper: Paper.trang.color) { sheet }
                        .clipShape(.rect(cornerRadius: 28))
                        .shadow(color: .fore.opacity(0.12), radius: 40)
                    Text("Bếp hướng đông, phòng làm việc yên tĩnh.")
                        .font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                        .opacity(max(0, fold * 2 - 1)).scaleEffect(0.9 + 0.1 * fold)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 4).onChanged { value in
                    let from = start ?? fold
                    start = from
                    fold = min(max(from - value.translation.height / size.height, 0), 1)
                }.onEnded { _ in start = nil; settle() })
                .simultaneousGesture(MagnifyGesture().onChanged { value in
                    let from = start ?? fold
                    start = from
                    fold = min(max(from + (1 - value.magnification) * 1.4, 0), 1)
                }.onEnded { _ in start = nil; settle() })
            }
            .sensoryFeedback(.impact, trigger: fold > 0.5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Tờ giấy gấp lại thành một câu")

            VStack(spacing: 12) {
                Text("Ghi hết ra. Rồi gấp lại.").font(.largeTitle.bold()).multilineTextAlignment(.center)
                Text("Vuốt tờ giấy lên để thử.").foregroundStyle(.secondary).padding(.bottom, 16)
                if AppInfo.usesCloud {
                    SignInWithAppleButton(.continue) { $0.requestedScopes = [.fullName] } onCompletion: { result in
                        if account.finish(result) { next() } else { withAnimation { failed = true } }
                    }
                    .signInWithAppleButtonStyle(Theme.isLight ? .black : .white)
                    .frame(maxWidth: 380).frame(height: 54).clipShape(.capsule)
                    if failed { Text("Chưa đăng nhập được. Bạn vẫn có thể bắt đầu và đăng nhập sau.").font(.footnote).foregroundStyle(.secondary) }
                    Button("Để sau", action: next).buttonStyle(.plain).foregroundStyle(.secondary).frame(minHeight: 44)
                } else {
                    Button("Bắt đầu", action: next).buttonStyle(.glassProminent).tint(.fore).foregroundStyle(.back).controlSize(.extraLarge)
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 12)
        }
        .task {
            // Tự gấp một lần để gợi ý cử chỉ, rồi nhường cho người dùng.
            guard !reduceMotion else { return }
            try? await Task.sleep(for: .seconds(0.9))
            guard fold == 0, start == nil else { return }
            withAnimation(.spring(duration: 1.1, bounce: 0.1)) { fold = 1 }
            try? await Task.sleep(for: .seconds(1.9))
            guard fold == 1, start == nil else { return }
            withAnimation(.spring(duration: 0.9, bounce: 0.15)) { fold = 0 }
        }
    }

    private var sheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(.system(size: 18, weight: index == 0 ? .semibold : .regular))
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 24)
    }

    private func settle() {
        withAnimation(.spring(duration: 0.5, bounce: 0.2)) { fold = fold > 0.45 ? 1 : 0 }
    }
}

// MARK: - Quyền truy cập

/// Mỗi quyền một dòng, nói rõ dùng để làm gì. Bỏ qua được; tính năng nào cần sẽ hỏi lại đúng lúc.
private struct PermissionStep: View {
    var done: () -> Void
    @State private var granted: [Permission: Bool] = [:]
    @State private var isAsking = false

    var body: some View {
        // Máy nhỏ hoặc chữ lớn thì phần giải thích cuộn được, không bị cắt; hai nút luôn nằm dưới cùng.
        VStack(spacing: 12) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("Cho phép trước, dùng cho nhanh").font(.largeTitle.bold())
                    VStack(alignment: .leading, spacing: 24) {
                        ForEach(Array(Permission.allCases.enumerated()), id: \.element) { index, item in
                            row(item).arrive(index)
                        }
                    }
                    Text("Giọng nói và ảnh được xử lý trên máy khi máy hỗ trợ. Bạn đổi lại được trong Cài đặt.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 24).padding(.bottom, 8)
            }
            .defaultScrollAnchor(.center, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 6) {
                Button { Task { await ask() } } label: { Text("Tiếp tục").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).tint(.fore).foregroundStyle(.back).controlSize(.extraLarge).disabled(isAsking)
                Button("Bỏ qua", action: done).buttonStyle(.plain).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44).disabled(isAsking)
            }
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 28).padding(.bottom, 12)
    }

    private func row(_ item: Permission) -> some View {
        HStack(alignment: .top, spacing: 18) {
            Image(systemName: item.symbol).font(.title2).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.headline)
                Text(item.reason).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let value = granted[item] {
                Image(systemName: value ? "checkmark" : "minus").font(.headline)
                    .foregroundStyle(value ? .primary : .secondary)
                    .accessibilityLabel(value ? "Đã cho phép" : "Chưa cho phép")
                    .transition(.scale.combined(with: .opacity))
            }
        }
    }

    private func ask() async {
        isAsking = true
        for item in Permission.allCases {
            let value = await item.request()
            withAnimation(.spring(duration: 0.4, bounce: 0.4)) { granted[item] = value }
        }
        try? await Task.sleep(for: .seconds(0.6))
        done()
    }
}

private enum Permission: CaseIterable, Identifiable {
    case notifications, microphone, speech, camera
    var id: Self { self }

    var symbol: String {
        switch self {
        case .notifications: "bell"
        case .microphone: "mic"
        case .speech: "waveform"
        case .camera: "camera"
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .notifications: "Thông báo"
        case .microphone: "Micrô"
        case .speech: "Nhận dạng giọng nói"
        case .camera: "Camera"
        }
    }

    var reason: LocalizedStringKey {
        switch self {
        case .notifications: "Nhắc bạn về ghi chú đúng giờ đã đặt."
        case .microphone: "Nghe khi bạn chọn ghi bằng giọng nói."
        case .speech: "Chép lời nói, ghi âm và video thành chữ."
        case .camera: "Chụp giấy tờ và lấy chữ vào ghi chú."
        }
    }

    func request() async -> Bool {
        switch self {
        case .notifications: (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        case .microphone: await AVAudioApplication.requestRecordPermission()
        case .camera: await AVCaptureDevice.requestAccess(for: .video)
        case .speech: await Self.requestSpeech()
        }
    }

    private nonisolated static func requestSpeech() async -> Bool {
        await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }
}
