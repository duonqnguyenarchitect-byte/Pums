import SwiftData
import SwiftUI
import WidgetKit

/// CloudKit yêu cầu mọi thuộc tính có giá trị mặc định và không có ràng buộc duy nhất.
@Model
final class Note {
    var id = UUID()
    var title = ""
    var body = ""
    var created = Date.now
    var updated = Date.now
    var paperRaw = Paper.den.rawValue
    var pinned = false
    var locked = false
    var trashedAt: Date?
    var reminder: Date?
    @Attribute(.externalStorage) var drawing: Data?
    @Attribute(.externalStorage) var photos: [Data] = []

    var points: [String] = []
    var gist = ""
    /// Dấu vân tay của nội dung lúc gấp, để biết khi nào cần gấp lại.
    var foldedFrom = ""
    var foldedByAI = false

    init(title: String = "", body: String = "", paper: Paper = .den) {
        self.title = title
        self.body = body
        paperRaw = paper.rawValue
    }

    var paper: Paper {
        get { Paper(rawValue: paperRaw) ?? .den }
        set { paperRaw = newValue.rawValue }
    }

    var fingerprint: String { NoteText.fingerprint(title + "\n" + body) }

    var isBlank: Bool {
        drawing == nil && photos.isEmpty && (title + body).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var snapshot: NoteSnapshot {
        NoteSnapshot(id: id, title: title, body: body, paper: paper, points: points, gist: gist, pinned: pinned, updated: updated)
    }

    /// Gấp ngay bằng các câu có sẵn, để không bao giờ phải chờ AI.
    func foldLocally() {
        guard foldedFrom != fingerprint else { return }
        points = NoteText.extract(body, limit: 4)
        gist = NoteText.extract(body, limit: 1).first ?? ""
        foldedFrom = fingerprint
        foldedByAI = false
    }
}

enum AppInfo {
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Pums"
    static let usesCloud = Bundle.main.object(forInfoDictionaryKey: "PumsCloud") as? String == "YES"
    static let usesGiftCodes = Bundle.main.object(forInfoDictionaryKey: "PumsGiftCodes") as? String == "YES"
    static let cloudContainer = Bundle.main.object(forInfoDictionaryKey: "PumsCloudContainer") as? String ?? ""
    /// Apple bắt buộc có hai liên kết này ở nơi bán gói đăng ký. Điều khoản là bản chuẩn của Apple.
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacy = URL(string: "https://github.com/duonqnguyenarchitect-byte/Pums/blob/main/PRIVACY.md")!
}

@MainActor
enum Library {
    static let container: ModelContainer = {
        let schema = Schema([Note.self])
        if AppInfo.usesCloud {
            let cloud = ModelConfiguration(schema: schema, cloudKitDatabase: .private(AppInfo.cloudContainer))
            if let container = try? ModelContainer(for: schema, configurations: cloud) { return container }
        }
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, cloudKitDatabase: .none))
        } catch {
            fatalError("Không mở được kho ghi chú: \(error)")
        }
    }()

    static var context: ModelContext { container.mainContext }

    static func note(_ id: UUID) -> Note? {
        try? context.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.id == id })).first
    }

    /// Nhận các lần chạm từ widget, lưu, rồi gửi bản mới nhất ra widget.
    /// Ghi chú đã khoá hoặc đã xoá không bao giờ rời app.
    static func sync() {
        let store = SharedStore.shared
        let pending = store.pending()
        for (_, toggle) in pending {
            guard let note = note(toggle.noteID) else { continue }
            let changed = NoteText.setDone(note.body, index: toggle.index, text: toggle.text, done: toggle.done)
            if changed != note.body {
                note.body = changed
                note.updated = toggle.date
            }
        }
        do {
            try context.save()
        } catch {
            NSLog("Pums: chưa lưu được: %@", error.localizedDescription)
            return
        }
        let visible = (try? context.fetch(FetchDescriptor<Note>(
            predicate: #Predicate { $0.trashedAt == nil && !$0.locked },
            sortBy: [SortDescriptor(\.updated, order: .reverse)]))) ?? []
        store.write(visible.prefix(200).map(\.snapshot))
        store.clear(pending.map(\.0))
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Mọi ghi chú không khoá, mới nhất trước. Đọc bằng kết nối riêng để không đụng tới luồng chính.
    nonisolated static func markdown(in container: ModelContainer) -> String {
        let context = ModelContext(container)
        let notes = (try? context.fetch(FetchDescriptor<Note>(
            predicate: #Predicate { $0.trashedAt == nil && !$0.locked },
            sortBy: [SortDescriptor(\.updated, order: .reverse)]))) ?? []
        return notes.map { NoteText.markdown(title: $0.title, body: $0.body) }.joined(separator: "\n\n---\n\n")
    }

    /// Xoá hẳn những gì đã nằm trong thùng rác quá 30 ngày.
    static func emptyOldTrash() {
        let limit = Date.now.addingTimeInterval(-30 * 86_400)
        let trashed = (try? context.fetch(FetchDescriptor<Note>(predicate: #Predicate { $0.trashedAt != nil }))) ?? []
        for note in trashed where note.trashedAt! < limit { context.delete(note) }
    }

    static func addSamples() {
        var samples = [
            Note(title: String(localized: "Căn hộ chị Linh"), body: String(localized: "Chị Linh muốn bếp mở về phía đông để có nắng sớm. Phòng làm việc cần yên tĩnh, tách khỏi phòng khách bằng tủ sách. Chị thích gỗ óc chó và đá xám, không thích màu vàng.\n# Cần làm\n○ Gửi hai phương án mặt bằng\n○ Hỏi giá đá\n✓ Đo lại cửa sổ\n#dự-án")),
            Note(title: String(localized: "Cuối tuần"), body: String(localized: "○ Mua cà phê\n○ Gọi cho mẹ\n○ Thay lốp xe\n✓ Đặt bàn tối thứ bảy"), paper: .trang),
            Note(title: String(localized: "Ý tưởng"), body: String(localized: "Một cuốn sổ mỗi trang chỉ có một câu. Người đọc tự gấp trang để giấu câu đó đi. Cuối sách, chỉ những câu còn mở mới là của bạn.\n#ý-tưởng")),
            Note(title: String(localized: "Sách nên đọc"), body: String(localized: "• Ca ngợi bóng tối\n• Tư duy về kiến trúc\n• Cuộc đời của những toà nhà\nLiên quan: [[Ý tưởng]]\n#đọc")),
            Note(title: String(localized: "Sửa bếp"), body: String(localized: "• Tủ bếp: 42 triệu\n• Đá mặt bàn: 18 triệu\n• Thiết bị: 15 triệu\n• Điện nước: 9 triệu\n• Sơn: 6 triệu\nCần chốt màu tủ trước thứ Hai.")),
        ]
        #if DEBUG
        // Đủ bốn loại biểu đồ, để thử và chụp ảnh giới thiệu.
        if UserDefaults.standard.bool(forKey: "testCharts") {
            samples = [
                Note(title: "Sửa bếp", body: "Thợ báo giá sáng nay, làm trong 10 ngày.\n• Tủ bếp: 42 triệu\n• Đá mặt bàn: 18 triệu\n• Thiết bị: 15 triệu\n• Điện nước: 9 triệu\n• Sơn: 6 triệu\nCần chốt màu tủ trước thứ Hai."), // câu mẫu
                Note(title: "Cân nặng", body: "1/12: 68,4 kg\n8/12: 67,9 kg\n15/12: 67,2 kg\n22/12: 66,8 kg\n26/12: 66,5 kg\nBỏ nước ngọt từ đầu tháng.\nĐi bộ 30 phút sau bữa tối."), // câu mẫu
                Note(title: "Dời văn phòng", body: "✓ Đo phòng mới\n✓ Chốt ngày dời\n✓ Đóng gói hồ sơ\n✓ Báo toà nhà\n✓ Thuê người dọn\n○ Chuyển đường mạng\n○ Đặt xe chở bàn ghế\n○ Báo địa chỉ mới cho khách"), // câu mẫu
                Note(title: "Kế hoạch ra mắt", body: "5/1: Chốt bản thử\n12/1: Mời 20 người dùng thử\n19/1: Sửa lỗi xong\n2/2: Ra mắt\nCần thêm người viết hướng dẫn."), // câu mẫu
            ]
        }
        #endif
        samples[1].pinned = true
        for (offset, note) in samples.enumerated() {
            note.updated = .now.addingTimeInterval(Double(-offset) * 5_400)
            note.foldLocally()
            context.insert(note)
        }
        sync()
    }
}
