import AppIntents
import SwiftData
import SwiftUI
import UserNotifications
import WidgetKit

@main
struct PumsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    @State private var router = Router.shared
    @State private var pro = Pro.shared
    @State private var account = Account.shared

    var body: some Scene {
        WindowGroup {
            RootView()
            .environment(router)
            .environment(pro)
            .environment(account)
            .modelContainer(Library.container)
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

/// Intro, rồi màn chào hoặc thư viện. Giao diện đen hay trắng cũng quyết định ở đây.
private struct RootView: View {
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @AppStorage("welcomed") private var welcomed = false
    @State private var showsIntro = true

    var body: some View {
        ZStack {
            Color.back.ignoresSafeArea()
            Group {
                if welcomed {
                    LibraryView().transition(.opacity)
                } else if !showsIntro {
                    OnboardingView { withAnimation(.smooth(duration: 0.6)) { welcomed = true } }.transition(.opacity)
                }
            }
            .accessibilityHidden(showsIntro)
            ZStack {
                if showsIntro {
                    ArchIntro(isReady: phase == .active && !AppLock.shared.isCovering) {
                        withAnimation(.smooth(duration: 0.7)) { showsIntro = false }
                    }
                    .transition(.opacity)
                }
            }
            // Lúc intro mờ dần thì app bên dưới đã bấm được, không nuốt cú chạm.
            .allowsHitTesting(showsIntro)
            .zIndex(1)
        }
        .tint(.fore)
        .background(WindowStyle(choice: Theme.shared.choice))
        // Mở từ widget, lời nhắc hay phím tắt thì vào thẳng việc cần làm.
        .onChange(of: router.path.isEmpty && router.sheet == nil) { _, isIdle in if !isIdle { showsIntro = false } }
        .onChange(of: scheme, initial: true) { followSystem() }
        .onChange(of: Theme.shared.choice) { followSystem() }
        .onChange(of: Theme.isLight, initial: true) { _, isLight in
            guard SharedStore.shared.isLight != isLight else { return }
            SharedStore.shared.isLight = isLight
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func followSystem() {
        if Theme.shared.choice == .system { Theme.shared.system = scheme }
    }
}

/// Đặt đen hay trắng cho cả cửa sổ. `preferredColorScheme` ở màn gốc không đổi được những tấm đang mở,
/// nên đổi giao diện trong Cài đặt từng làm tấm đó nửa đen nửa trắng.
private struct WindowStyle: UIViewRepresentable {
    var choice: Theme.Choice

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ view: Probe, context: Context) {
        view.style = switch choice {
        case .dark: .dark
        case .light: .light
        case .system: .unspecified
        }
    }

    final class Probe: UIView {
        var style = UIUserInterfaceStyle.unspecified { didSet { apply() } }
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        private func apply() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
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

    enum Sheet: Hashable, Identifiable {
        case ai(AskView.Start), settings, studio, pro
        static let ask = Sheet.ai(.advise)
        var id: Self { self }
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

    /// Ghi chú tạo từ liên kết thì chồng lên trang đang mở; còn lại mở thẳng từ thư viện.
    func create(_ mode: CaptureMode = .write, title: String = "", body: String = "", linked: Bool = false) {
        let chosen = Paper(rawValue: UserDefaults.standard.string(forKey: "paper") ?? "") ?? .den
        // Hết hạn Pro thì ghi chú mới về giấy đen; ghi chú cũ giữ nguyên màu.
        let note = Note(title: title, body: body, paper: chosen.isPro && !Pro.shared.isActive ? .den : chosen)
        Library.context.insert(note)
        capture = (note.id, mode)
        sheet = nil
        path = linked ? path + [note.id] : [note.id]
    }

    /// Riêng `.write` còn giữ lại tới khi tiêu đề có con trỏ: máy chậm có thể dựng lại trang, trang cũ lấy mất yêu cầu thì trang mới không có bàn phím.
    func takeCapture(for id: UUID) -> CaptureMode? {
        guard let capture, capture.note == id, capture.mode != .write else { return nil }
        self.capture = nil
        return capture.mode
    }

    func wantsTitle(_ id: UUID) -> Bool { capture?.note == id && capture?.mode == .write }

    func titleDone(_ id: UUID) { if wantsTitle(id) { capture = nil } }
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
