import AuthenticationServices
import StoreKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

struct SettingsView: View {
    @Environment(Account.self) private var account
    @Environment(Pro.self) private var pro
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showsSubscription = false
    @State private var profile = SharedStore.shared.profile()
    @AppStorage("paper") private var paper = Paper.den.rawValue
    @AppStorage(ChartStyle.key) private var chartStyle = ChartStyle.mono
    @AppStorage(AppLock.key) private var isLocked = false
    @AppStorage(Lock.shakeKey) private var shakeLocks = true
    @State private var showsPro = false
    @State private var showsCode = false
    @State private var remindersDenied = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if account.isSignedIn {
                        LabeledContent("Tài khoản Apple", value: account.name.isEmpty ? String(localized: "Đã đăng nhập") : account.name)
                        Button("Đăng xuất", role: .destructive) { account.signOut() }
                    } else if AppInfo.usesCloud {
                        SignInWithAppleButton(.signIn) { $0.requestedScopes = [.fullName] } onCompletion: { _ = account.finish($0) }
                            .signInWithAppleButtonStyle(Theme.isLight ? .black : .white).frame(height: 48).clipShape(.capsule)
                            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    }
                } footer: {
                    Text(account.cloudText)
                }
                Section {
                    Picker(selection: Bindable(Theme.shared).choice) {
                        ForEach(Theme.Choice.allCases) { Text($0.name).tag($0) }
                    } label: { Label("Giao diện", systemImage: "circle.lefthalf.filled") }
                    Picker(selection: $profile.capture) {
                        ForEach(CaptureMode.allCases) { Text($0.name).tag($0.rawValue) }
                    } label: { Label("Nút dấu cộng", systemImage: "plus") }
                    Picker(selection: Binding(get: { paper }, set: choose)) {
                        ForEach(Paper.allCases) { item in
                            Text(item.isPro && !pro.isActive ? "\(item.name) (Pro)" : item.name).tag(item.rawValue)
                        }
                    } label: { Label("Giấy mới", systemImage: "swatchpalette") }
                    // Hết Pro thì biểu đồ về trắng đen, nên lựa chọn hiện ra cũng phải như vậy.
                    Picker(selection: Binding(get: { pro.isActive ? chartStyle : .mono }, set: choose)) {
                        ForEach(ChartStyle.allCases) { item in
                            Text(item == .color && !pro.isActive ? "\(item.name) (Pro)" : item.name).tag(item)
                        }
                    } label: { Label("Kiểu biểu đồ", systemImage: "chart.bar.xaxis") }
                    Toggle(isOn: $profile.reminds) { Label("Nhắc xem lại việc", systemImage: "bell") }.tint(.green)
                    if profile.reminds {
                        DatePicker("Giờ nhắc", selection: reminderTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if remindersDenied { Text("Cho phép thông báo trong Cài đặt để nhận lời nhắc.") }
                }
                Section {
                    NavigationLink { WidgetStudioView() } label: { Label("Xưởng widget", systemImage: "square.on.square.dashed") }
                    NavigationLink { HabitsView() } label: { Label("Thói quen", systemImage: "chart.bar") }
                    NavigationLink { TrashView() } label: { Label("Đã xoá", systemImage: "trash") }
                }
                Section {
                    Toggle(isOn: Binding(get: { isLocked }, set: lock)) { Label("Khoá app", systemImage: "faceid") }.tint(.green)
                        .disabled(!Lock.isAvailable)
                    Toggle(isOn: $shakeLocks) { Label("Lắc để khoá ghi chú", systemImage: "iphone.radiowaves.left.and.right") }.tint(.green)
                    ShareLink(item: NotesExport(container: Library.container), preview: SharePreview("Pums.md")) { Label("Xuất ghi chú", systemImage: "square.and.arrow.up") }
                } footer: {
                    Text("Widget vẫn hiện ghi chú khi app khoá. Ghi chú khoá riêng không nằm trong widget và tệp xuất.")
                }
                Section {
                    NavigationLink { ProView().toolbar(.hidden, for: .navigationBar) } label: {
                        // Giá trị rỗng làm nút mất nhãn với VoiceOver, nên chỉ thêm khi đã mua.
                        if pro.isActive {
                            LabeledContent("\(AppInfo.name) Pro", value: pro.giftText ?? String(localized: "Đang dùng"))
                        } else {
                            Text("\(AppInfo.name) Pro")
                        }
                    }
                    Button("Nhập mã") { showsCode = true }
                    if pro.hasPurchase { Button("Quản lý đăng ký") { showsSubscription = true } }
                }
                Section {
                    Button("Ngôn ngữ và quyền truy cập", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    Link(destination: AppInfo.privacy) { Label("Quyền riêng tư", systemImage: "hand.raised") }
                    Link(destination: AppInfo.terms) { Label("Điều khoản", systemImage: "doc.text") }
                } footer: {
                    Text(Intelligence.problem ?? String(localized: "AI chạy ngay trên máy bằng Apple Intelligence. Ghi chú không gửi đi đâu."))
                }
            }
            .foregroundStyle(.fore)
            .animation(.smooth, value: profile.reminds)
            .scrollContentBackground(.hidden)
            .background(.group)
            .onChange(of: profile) { old, new in
                SharedStore.shared.write(new)
                guard old.reminds != new.reminds || old.reminderTime != new.reminderTime else { return }
                Task {
                    await DailyReminder.update()
                    let isAllowed = await DailyReminder.isAllowed()
                    remindersDenied = new.reminds && !isAllowed
                }
            }
            // Khảo sát ở mục Thói quen cũng sửa các lựa chọn này.
            .onAppear { profile = SharedStore.shared.profile() }
            .redeemCode(isPresented: $showsCode)
            .sheet(isPresented: $showsPro) { ProView().presentationBackground(.back) }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } } }
            .manageSubscriptionsSheet(isPresented: $showsSubscription)
            .task { await account.refresh() }
        }
        // Màu nhấn của màn gốc không tới được tấm đang mở, nên đặt lại ở đây để đổi giao diện là đổi theo ngay.
        // Dùng .primary vì giá trị của Picker chỉ tự đổi màu khi màu đó đổi theo hệ thống.
        .tint(.primary)
    }

    private var reminderTime: Binding<Date> {
        Binding {
            Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(profile.reminderTime) * 60)
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            profile.reminderTime = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
        }
    }

    private func choose(_ style: ChartStyle) {
        guard style == .mono || pro.isActive else { showsPro = true; return }
        chartStyle = style
        SharedStore.shared.isChartColored = style == .color
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func choose(_ raw: String) {
        guard let item = Paper(rawValue: raw), !item.isPro || pro.isActive else { showsPro = true; return }
        paper = raw
    }

    /// Bật hay tắt đều phải xác thực, để người khác cầm máy không tự đổi được.
    private func lock(_ on: Bool) {
        Task { if await Lock.unlock(String(localized: "Mở Pums")) { isLocked = on } }
    }
}

/// Mọi ghi chú trong một tệp Markdown, để người dùng luôn mang dữ liệu đi được.
/// Bảng chia sẻ giữ luồng chính trong lúc chờ tệp, nên ở đây không được gọi lại luồng chính: hai bên chờ nhau thì app đứng hẳn.
struct NotesExport: Transferable {
    let container: ModelContainer

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "md") ?? .plainText) { export in
            let text = Library.markdown(in: export.container)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Pums.md")
            try text.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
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
                Toggle("Học thói quen của tôi", isOn: Binding(get: { habits.isOn }, set: { value in update { $0.isOn = value } })).tint(.green)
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
                                Capsule().fill(.fore.opacity(isPeak ? 1 : 0.3))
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
        .background(.back)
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
        .background(.group)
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
