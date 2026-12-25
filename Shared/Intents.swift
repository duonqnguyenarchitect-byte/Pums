import AppIntents
import WidgetKit

/// Đánh dấu một việc ngay trên widget, không mở app.
struct ToggleTodoIntent: AppIntent {
    static let title: LocalizedStringResource = "Đánh dấu việc"
    static let isDiscoverable = false

    @Parameter(title: "Ghi chú") var noteID: String
    @Parameter(title: "Dòng") var index: Int
    @Parameter(title: "Nội dung") var text: String
    @Parameter(title: "Xong") var done: Bool

    init() {}
    init(note: UUID, line: NoteLine) {
        noteID = note.uuidString
        index = line.index
        text = line.text
        done = !line.isDone
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: noteID) {
            SharedStore.shared.enqueue(PendingToggle(noteID: id, index: index, text: text, done: done))
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// Gấp hoặc mở ghi chú ngay trên widget.
struct CycleFoldIntent: AppIntent {
    static let title: LocalizedStringResource = "Gấp ghi chú"
    static let isDiscoverable = false

    @Parameter(title: "Ghi chú") var noteID: String
    @Parameter(title: "Mức gấp") var level: Int

    init() {}
    init(note: UUID, to level: FoldLevel) {
        noteID = note.uuidString
        self.level = level.rawValue
    }

    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: noteID) {
            SharedStore.shared.setFoldLevel(FoldLevel(rawValue: level), for: id)
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

enum CaptureMode: String, AppEnum, CaseIterable, Identifiable {
    case write, speak, scan, draw, file
    var id: String { rawValue }

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Cách ghi"
    static let caseDisplayRepresentations: [CaptureMode: DisplayRepresentation] = [
        .write: "Viết", .speak: "Nói", .scan: "Quét giấy", .draw: "Vẽ", .file: "Nhập tệp",
    ]

    var name: String {
        switch self {
        case .write: String(localized: "Viết")
        case .speak: String(localized: "Nói")
        case .scan: String(localized: "Quét giấy")
        case .draw: String(localized: "Vẽ")
        case .file: String(localized: "Nhập tệp")
        }
    }

    var symbol: String {
        switch self {
        case .write: "square.and.pencil"
        case .speak: "waveform"
        case .scan: "doc.viewfinder"
        case .draw: "scribble"
        case .file: "tray.and.arrow.down"
        }
    }

    var url: URL { URL(string: "pums://new/\(rawValue)")! }
}

/// Mở app để ghi ngay: Trung tâm điều khiển, nút Tác vụ, Phím tắt.
struct CaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Ghi nhanh"
    static let description = IntentDescription("Mở một ghi chú mới.")
    static let openAppWhenRun = true

    @Parameter(title: "Cách ghi", default: .write) var mode: CaptureMode

    init() {}

    func perform() async throws -> some IntentResult {
        SharedStore.shared.setRoute(mode.url.absoluteString)
        return .result()
    }
}
