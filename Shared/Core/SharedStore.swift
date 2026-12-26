import Foundation

/// Màu giấy. Mặc định là đen; màu chỉ có khi người dùng chọn.
enum Paper: String, Codable, CaseIterable, Identifiable {
    case den, trang, cam, vang, luc, lam
    var id: String { rawValue }

    var name: String {
        switch self {
        case .den: String(localized: "Theo giao diện")
        case .trang: String(localized: "Trắng")
        case .cam: String(localized: "Cam")
        case .vang: String(localized: "Vàng")
        case .luc: String(localized: "Lục")
        case .lam: String(localized: "Lam")
        }
    }
}

/// Bản sao gọn của ghi chú, để thẻ trong app và widget vẽ giống hệt nhau.
struct NoteSnapshot: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var body: String
    var paper: Paper
    var points: [String]
    var gist: String
    var pinned: Bool
    var updated: Date

    var displayTitle: String {
        if !title.isEmpty { return title }
        return NoteText.lines(body).first { !$0.text.isEmpty }?.text ?? String(localized: "Ghi chú mới")
    }
}

/// Kiểu widget do người dùng tự chỉnh trong Xưởng widget.
struct WidgetPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = String(localized: "Kiểu của tôi")
    /// nil: theo màu giấy của ghi chú.
    var paper: Paper?
    var textScale = 1.0
    var showsTitle = true
    var showsDate = false
    var showsFoldButton = true

    static let standard = WidgetPreset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: String(localized: "Theo ghi chú"))
}

/// Một lần chạm trên widget. Mỗi lần là một file riêng nên app và widget không ghi đè nhau.
struct PendingToggle: Codable, Equatable {
    var noteID: UUID
    var index: Int
    var text: String
    var done: Bool
    var date = Date()
}

/// Thư mục dùng chung giữa app và widget (App Group).
struct SharedStore {
    let root: URL

    static let groupID = Bundle.main.object(forInfoDictionaryKey: "PumsAppGroup") as? String ?? "group.com.example.pums"

    static let shared: SharedStore = {
        let manager = FileManager.default
        let base = manager.containerURL(forSecurityApplicationGroupIdentifier: groupID)
            ?? manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return SharedStore(root: base.appendingPathComponent("Pums", isDirectory: true))
    }()

    init(root: URL) {
        self.root = root
        try? FileManager.default.createDirectory(at: pendingFolder, withIntermediateDirectories: true)
    }

    // MARK: Ghi chú cho widget

    /// Ghi chú kèm những thay đổi từ widget mà app chưa kịp lưu.
    func notes() -> [NoteSnapshot] {
        var notes: [NoteSnapshot] = read("notes.json") ?? []
        for (_, toggle) in pending() {
            guard let i = notes.firstIndex(where: { $0.id == toggle.noteID }) else { continue }
            notes[i].body = NoteText.setDone(notes[i].body, index: toggle.index, text: toggle.text, done: toggle.done)
        }
        return notes
    }

    func write(_ notes: [NoteSnapshot]) { save(notes, "notes.json") }

    // MARK: Chạm trên widget

    func enqueue(_ toggle: PendingToggle) { save(toggle, "pending/\(UUID().uuidString).json") }

    func pending() -> [(URL, PendingToggle)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: pendingFolder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let toggle = try? JSONDecoder().decode(PendingToggle.self, from: data) else { return nil }
            return (url, toggle)
        }.sorted { $0.1.date < $1.1.date }
    }

    func clear(_ urls: [URL]) { urls.forEach { try? FileManager.default.removeItem(at: $0) } }

    // MARK: Mức gấp trên widget

    func foldLevel(for note: UUID) -> FoldLevel? {
        let levels: [String: FoldLevel]? = read("folds.json")
        return levels?[note.uuidString]
    }

    func setFoldLevel(_ level: FoldLevel?, for note: UUID) {
        var levels: [String: FoldLevel] = read("folds.json") ?? [:]
        levels[note.uuidString] = level
        save(levels, "folds.json")
    }

    // MARK: Kiểu widget

    func presets() -> [WidgetPreset] { read("presets.json") ?? [] }
    func write(_ presets: [WidgetPreset]) { save(presets, "presets.json") }

    /// Widget cần biết để dùng kiểu riêng; nguồn chính xác vẫn là StoreKit trong app.
    var isPro: Bool {
        get { read("pro.json") ?? false }
        nonmutating set { save(newValue, "pro.json") }
    }

    /// Giao diện app đang dùng, để widget cùng màu.
    var isLight: Bool {
        get { read("light.json") ?? false }
        nonmutating set { save(newValue, "light.json") }
    }

    /// Biểu đồ trên widget dùng màu hay trắng đen, theo lựa chọn trong Cài đặt.
    var isChartColored: Bool {
        get { read("chart-color.json") ?? false }
        nonmutating set { save(newValue, "chart-color.json") }
    }

    // MARK: Thói quen

    func profile() -> Profile { read("profile.json") ?? Profile() }
    func write(_ profile: Profile) { save(profile, "profile.json") }
    func habits() -> Habits { read("habits.json") ?? Habits() }
    func learn(_ change: (inout Habits) -> Void) {
        var habits = habits()
        change(&habits)
        save(habits, "habits.json")
    }

    // MARK: Mở app từ widget, Trung tâm điều khiển

    func setRoute(_ route: String) { save(route, "route.json") }
    func takeRoute() -> String? {
        let route: String? = read("route.json")
        try? FileManager.default.removeItem(at: root.appendingPathComponent("route.json"))
        return route
    }

    private var pendingFolder: URL { root.appendingPathComponent("pending", isDirectory: true) }

    private func read<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: root.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, _ name: String) {
        do {
            try JSONEncoder().encode(value).write(to: root.appendingPathComponent(name), options: .atomic)
        } catch {
            NSLog("Pums: không ghi được %@: %@", name, error.localizedDescription)
        }
    }
}
