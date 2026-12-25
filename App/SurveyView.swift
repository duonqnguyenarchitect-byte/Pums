import SwiftUI
import UserNotifications

/// Ba câu hỏi ngắn, mỗi câu một màn, bỏ qua được bất cứ lúc nào.
struct SurveyView: View {
    var done: () -> Void
    @State private var profile = SharedStore.shared.profile()
    @State private var question = 0
    /// Buổi: nil là chưa trả lời, -1 là không cố định.
    @State private var slot: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button("Câu trước", systemImage: "chevron.left") { move(-1) }
                    .labelStyle(.iconOnly).buttonStyle(.plain).font(.title3).frame(width: 44, height: 44, alignment: .leading)
                    .opacity(question == 0 ? 0 : 1).disabled(question == 0)
                Spacer()
                HStack(spacing: 7) {
                    ForEach(0..<3, id: \.self) { index in
                        Capsule().fill(.white.opacity(index <= question ? 1 : 0.25)).frame(width: index == question ? 26 : 8, height: 8)
                    }
                }
                .accessibilityElement().accessibilityLabel("Câu \(question + 1) trên 3")
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }

            ScrollView {
                Group {
                    switch question {
                    case 0: topics
                    case 1: time
                    default: capture
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 36)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(question)
            .transition(.blurReplace)

            VStack(spacing: 6) {
                Button { if question < 2 { move(1) } else { finish() } } label: {
                    Text(question < 2 ? "Tiếp tục" : "Xong").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).tint(.white).foregroundStyle(.black).controlSize(.extraLarge)
                Button("Bỏ qua", action: done).buttonStyle(.plain).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
                Text("Câu trả lời chỉ nằm trên máy này. Đổi lại được trong Cài đặt, mục Thói quen.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: 460)
        .padding(.horizontal, 28).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .sensoryFeedback(.selection, trigger: profile)
        .onAppear { slot = profile.slot }
    }

    // MARK: Câu hỏi

    private var topics: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Bạn hay ghi gì?", "Chọn bao nhiêu cũng được. Pums chuẩn bị sẵn trang mẫu cho bạn.")
            ForEach(Array(Profile.Topic.allCases.enumerated()), id: \.element) { index, topic in
                choice(topic.name, index, isOn: profile.topics.contains(topic)) {
                    if let index = profile.topics.firstIndex(of: topic) { profile.topics.remove(at: index) } else { profile.topics.append(topic) }
                }
            }
        }
    }

    private var time: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Bạn thường ghi lúc nào?", "Kế hoạch sẽ xếp việc quan trọng vào buổi này.")
            choice(String(localized: "Buổi sáng"), 0, isOn: slot == 0) { slot = 0 }
            choice(String(localized: "Buổi chiều"), 1, isOn: slot == 1) { slot = 1 }
            choice(String(localized: "Buổi tối"), 2, isOn: slot == 2) { slot = 2 }
            choice(String(localized: "Không cố định"), 3, isOn: slot == -1) { slot = -1; profile.reminds = false }
            if let slot, slot >= 0 {
                Toggle("Nhắc tôi xem lại việc mỗi ngày", isOn: $profile.reminds).tint(.green)
                    .padding(.horizontal, 20).padding(.top, 10).transition(.opacity)
            }
        }
        .animation(.smooth, value: slot)
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Bạn thích ghi bằng cách nào?", "Nút dấu cộng sẽ mở thẳng cách này. Chạm giữ để chọn cách khác.")
            ForEach(Array([CaptureMode.write, .speak, .scan, .draw].enumerated()), id: \.element) { index, mode in
                choice(mode.name, index, symbol: mode.symbol, isOn: profile.capture == mode.rawValue) { profile.capture = mode.rawValue }
            }
        }
    }

    private func title(_ text: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).foregroundStyle(.secondary)
        }
        .padding(.bottom, 14)
        .arrive(0)
    }

    private func choice(_ name: String, _ index: Int, symbol: String? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.quick) { action() } } label: {
            HStack(spacing: 14) {
                if let symbol { Image(systemName: symbol).frame(width: 26) }
                Text(name)
                Spacer(minLength: 0)
            }
            .font(.title3.weight(.medium))
            .foregroundStyle(isOn ? .black : .white)
            .padding(.horizontal, 22).frame(minHeight: 56)
            .background(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(Paper.den.color), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(SheetPress())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .arrive(index + 1)
    }

    private func move(_ step: Int) { withAnimation(Motion.page) { question += step } }

    private func finish() {
        let old = SharedStore.shared.profile()
        profile.slot = slot.flatMap { $0 >= 0 ? $0 : nil }
        SharedStore.shared.write(profile)
        if profile.slot != old.slot { SharedStore.shared.learn { $0.expect(slot: profile.slot) } }
        done()
    }
}

/// Lời nhắc xem lại việc, mỗi ngày một lần, chỉ khi người dùng đã bật.
enum DailyReminder {
    static let id = "daily"

    static func isAllowed() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized
    }

    static func update() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let profile = SharedStore.shared.profile()
        guard profile.reminds, (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Hôm nay còn việc gì?")
        content.body = String(localized: "Mở Pums để xem và xếp lại việc trong ngày.")
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: profile.reminderTime / 60, minute: profile.reminderTime % 60), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
