import AppIntents
import SwiftData
import SwiftUI
import UserNotifications

@main
struct PumsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @AppStorage("welcomed") private var welcomed = false
    @State private var router = Router.shared
    @State private var pro = Pro.shared
    @State private var account = Account.shared

    var body: some Scene {
        WindowGroup {
            ZStack {
                if welcomed {
                    LibraryView().transition(.opacity)
                } else {
                    OnboardingView { withAnimation(.smooth(duration: 0.6)) { welcomed = true } }
                        .transition(.opacity)
                }
            }
            .environment(router)
            .environment(pro)
            .environment(account)
            .modelContainer(Library.container)
            .preferredColorScheme(.dark)
            .tint(.white)
            .onOpenURL { router.open($0) }
            .onAppear { AppLock.shared.cover() }
            .task {
                if phase == .active { AppLock.shared.ask() }
                Library.emptyOldTrash()
                await account.refresh()
                await pro.start()
            }
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active:
                AppLock.shared.ask()
                Library.sync()
                if let route = SharedStore.shared.takeRoute(), let url = URL(string: route) { router.open(url) }
            case .background:
                AppLock.shared.cover()
                Library.sync()
            default: break
            }
        }
    }
}

/// Mở ghi chú khi chạm vào lời nhắc.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        await MainActor.run {
            if let id = UUID(uuidString: id) { Router.shared.show(id) } else if id == DailyReminder.id { Router.shared.path = []; Router.shared.sheet = .ask }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@MainActor @Observable
final class Router {
    static let shared = Router()

    enum Sheet: String, Identifiable {
        case ask, settings, studio, pro
        var id: String { rawValue }
    }

    var path: [UUID] = []
    var sheet: Sheet?
    /// Cách ghi mà trang viết cần mở ngay khi xuất hiện.
    private var capture: (note: UUID, mode: CaptureMode)?

    func open(_ url: URL) {
        guard url.scheme == "pums" else { return }
        let value = url.pathComponents.last ?? ""
        switch url.host() {
        case "new": create(CaptureMode(rawValue: value) ?? .write)
        case "note": if let id = UUID(uuidString: value) { show(id) }
        case "ask": path = []; sheet = .ask
        default: break
        }
    }

    func show(_ id: UUID) {
        guard let note = Library.note(id), note.trashedAt == nil else { return }
        sheet = nil
        if path.last != id { path = [id] }
    }

    func create(_ topic: Profile.Topic) { create(title: topic.templateTitle, body: topic.templateBody) }

    func create(_ mode: CaptureMode = .write, title: String = "", body: String = "") {
        let chosen = Paper(rawValue: UserDefaults.standard.string(forKey: "paper") ?? "") ?? .den
        // Hết hạn Pro thì ghi chú mới về giấy đen; ghi chú cũ giữ nguyên màu.
        let note = Note(title: title, body: body, paper: chosen.isPro && !Pro.shared.isActive ? .den : chosen)
        Library.context.insert(note)
        capture = (note.id, mode)
        sheet = nil
        path.append(note.id)
    }

    func takeCapture(for id: UUID) -> CaptureMode? {
        guard capture?.note == id else { return nil }
        defer { capture = nil }
        return capture?.mode
    }
}

/// "Ghi vào Pums" cho Siri và Phím tắt, không cần mở app.
struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Thêm ghi chú"
    static let description = IntentDescription("Lưu một đoạn chữ thành ghi chú mới.")

    @Parameter(title: "Nội dung", requestValueDialog: "Bạn muốn ghi gì?") var text: String

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let note = Note(body: text)
        note.foldLocally()
        Library.context.insert(note)
        Library.sync()
        return .result(dialog: "Đã lưu ghi chú.")
    }
}

struct PumsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddNoteIntent(), phrases: ["Ghi vào \(.applicationName)", "Thêm ghi chú \(.applicationName)"],
                    shortTitle: "Thêm ghi chú", systemImageName: "square.and.pencil")
        AppShortcut(intent: CaptureIntent(), phrases: ["Ghi nhanh \(.applicationName)"],
                    shortTitle: "Ghi nhanh", systemImageName: "plus")
    }
}
