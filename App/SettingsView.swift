import AuthenticationServices
import StoreKit
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(Account.self) private var account
    @Environment(Pro.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showsSubscription = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if account.isSignedIn {
                        LabeledContent("Tài khoản Apple", value: account.name.isEmpty ? String(localized: "Đã đăng nhập") : account.name)
                        Button("Đăng xuất", role: .destructive) { account.signOut() }
                    } else if AppInfo.usesCloud {
                        SignInWithAppleButton(.signIn) { $0.requestedScopes = [.fullName] } onCompletion: { _ = account.finish($0) }
                            .signInWithAppleButtonStyle(.white).frame(height: 48).clipShape(.capsule)
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    }
                } footer: {
                    Text(account.cloudText)
                }
                Section {
                    NavigationLink { WidgetStudioView() } label: { Label("Xưởng widget", systemImage: "square.on.square.dashed") }
                    NavigationLink { HabitsView() } label: { Label("Thói quen", systemImage: "chart.bar") }
                    NavigationLink { TrashView() } label: { Label("Đã xoá", systemImage: "trash") }
                }
                Section {
                    NavigationLink { ProView().toolbar(.hidden, for: .navigationBar) } label: {
                        // Giá trị rỗng làm nút mất nhãn với VoiceOver, nên chỉ thêm khi đã mua.
                        if pro.isActive {
                            LabeledContent("\(AppInfo.name) Pro", value: String(localized: "Đang dùng"))
                        } else {
                            Text("\(AppInfo.name) Pro")
                        }
                    }
                    if pro.isActive { Button("Quản lý đăng ký") { showsSubscription = true } }
                }
                Section {
                    Button("Ngôn ngữ và quyền truy cập", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } footer: {
                    Text(Intelligence.problem ?? String(localized: "AI chạy ngay trên máy bằng Apple Intelligence. Ghi chú không gửi đi đâu."))
                }
            }
            .foregroundStyle(.white)
            .scrollContentBackground(.hidden)
            .background(.black)
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } } }
            .manageSubscriptionsSheet(isPresented: $showsSubscription)
            .task { await account.refresh() }
        }
    }
}

/// Cho thấy đúng những gì app đã học, để người dùng tắt hoặc xoá.
private struct HabitsView: View {
    @State private var habits = SharedStore.shared.habits()
    @State private var showsSurvey = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                Toggle("Học thói quen của tôi", isOn: Binding(get: { habits.isOn }, set: { value in update { $0.isOn = value } }))
                if habits.isOn {
                    VStack(alignment: .leading, spacing: 12) {
                        if let peak = habits.peak {
                            Text("Bạn hay ghi nhất từ \(peak) đến \((peak + 2) % 24) giờ").font(.title2.bold())
                        } else {
                            Text("Dùng thêm vài ngày để thấy giờ bạn hay ghi").font(.title2.bold())
                        }
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(0..<24, id: \.self) { hour in
                                let isPeak = habits.peak.map { hour == $0 || hour == ($0 + 1) % 24 } ?? false
                                Capsule().fill(.white.opacity(isPeak ? 1 : 0.3))
                                    .frame(height: 6 + 110 * habits.hours[hour] / max(habits.hours.max() ?? 1, 1))
                            }
                        }
                        .frame(height: 116, alignment: .bottom)
                        .accessibilityHidden(true)
                        HStack { ForEach([0, 6, 12, 18], id: \.self) { Text(verbatim: "\($0)").frame(maxWidth: .infinity, alignment: .leading) } }
                            .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                    if !habits.favouriteTags.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Chủ đề hay mở").font(.headline)
                            Text(habits.favouriteTags.map { "#" + $0 }.joined(separator: "  ")).foregroundStyle(.secondary)
                        }
                    }
                }
                Text("Pums chỉ giữ câu trả lời khảo sát và đếm giờ dùng, thẻ, số lần mở, để xếp kế hoạch và kết quả hỏi. Tất cả nằm trên máy này, không đồng bộ, không gửi đi.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("Trả lời lại khảo sát") { showsSurvey = true }.buttonStyle(.glass).controlSize(.large)
                Button("Xoá những gì đã học", role: .destructive) {
                    SharedStore.shared.write(Profile())
                    withAnimation(.smooth) { update { $0 = Habits(isOn: $0.isOn) } }
                    Task { await DailyReminder.update() }
                }
                .frame(minHeight: 44)
            }
            .padding(24)
        }
        .background(.black)
        .sheet(isPresented: $showsSurvey) {
            SurveyView {
                showsSurvey = false
                habits = SharedStore.shared.habits()
                Task { await DailyReminder.update() }
            }
        }
        .navigationTitle("Thói quen")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func update(_ change: (inout Habits) -> Void) {
        SharedStore.shared.learn(change)
        habits = SharedStore.shared.habits()
    }
}

private struct TrashView: View {
    @Query(filter: #Predicate<Note> { $0.trashedAt != nil }, sort: \Note.trashedAt, order: .reverse) private var notes: [Note]
    @State private var confirms = false

    var body: some View {
        List(notes) { note in
            VStack(alignment: .leading, spacing: 2) {
                Text(note.locked && note.title.isEmpty ? String(localized: "Ghi chú đã khoá") : note.snapshot.displayTitle).lineLimit(1)
                if let date = note.trashedAt { Text(date, format: .relative(presentation: .named)).font(.footnote).foregroundStyle(.secondary) }
            }
            .swipeActions(edge: .leading) {
                Button("Khôi phục", systemImage: "arrow.uturn.backward") { withAnimation { note.trashedAt = nil }; Library.sync() }.tint(.gray)
            }
            .swipeActions(edge: .trailing) {
                Button("Xoá hẳn", systemImage: "trash", role: .destructive) { withAnimation { Library.context.delete(note) }; Library.sync() }
            }
            .contextMenu {
                Button("Khôi phục", systemImage: "arrow.uturn.backward") { withAnimation { note.trashedAt = nil }; Library.sync() }
                Button("Xoá hẳn", systemImage: "trash", role: .destructive) { withAnimation { Library.context.delete(note) }; Library.sync() }
            }
        }
        .scrollContentBackground(.hidden)
        .background(.black)
        .overlay {
            if notes.isEmpty { ContentUnavailableView("Thùng rác trống", systemImage: "trash", description: Text("Ghi chú đã xoá ở đây 30 ngày rồi mất hẳn.")) }
        }
        .navigationTitle("Đã xoá")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !notes.isEmpty { Button("Xoá hết", role: .destructive) { confirms = true } } }
        .confirmationDialog("Xoá hẳn mọi ghi chú trong thùng rác?", isPresented: $confirms, titleVisibility: .visible) {
            Button("Xoá hết", role: .destructive) {
                withAnimation { notes.forEach(Library.context.delete) }
                Library.sync()
            }
        } message: {
            Text("Không khôi phục lại được, kể cả trên các máy khác dùng chung iCloud.")
        }
    }
}
