import AppIntents
import SwiftUI
import WidgetKit

@main
struct PumsWidgets: WidgetBundle {
    var body: some Widget {
        NoteWidget()
        TodoWidget()
        CaptureWidget()
        CaptureControl()
    }
}

// MARK: - Lựa chọn khi sửa widget

struct NoteEntity: AppEntity {
    var id: UUID
    var title: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ghi chú"
    static let defaultQuery = NoteQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct NoteQuery: EntityStringQuery {
    private var all: [NoteEntity] { SharedStore.shared.notes().map { NoteEntity(id: $0.id, title: $0.displayTitle) } }
    func entities(for ids: [UUID]) async throws -> [NoteEntity] { all.filter { ids.contains($0.id) } }
    func suggestedEntities() async throws -> [NoteEntity] { all }
    func entities(matching text: String) async throws -> [NoteEntity] {
        all.filter { NoteText.plain($0.title).contains(NoteText.plain(text)) }
    }
}

struct PresetEntity: AppEntity {
    var id: UUID
    var name: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Kiểu widget"
    static let defaultQuery = PresetQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PresetQuery: EntityQuery {
    private var all: [PresetEntity] {
        let store = SharedStore.shared
        return ([.standard] + (store.isPro ? store.presets() : [])).map { PresetEntity(id: $0.id, name: $0.name) }
    }
    func entities(for ids: [UUID]) async throws -> [PresetEntity] { all.filter { ids.contains($0.id) } }
    func suggestedEntities() async throws -> [PresetEntity] { all }
}

enum FoldOption: String, AppEnum {
    case open, points, gist
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mức gấp"
    static let caseDisplayRepresentations: [FoldOption: DisplayRepresentation] = [.open: "Toàn bài", .points: "Ý chính", .gist: "Một câu"]

    var level: FoldLevel {
        switch self {
        case .open: .open
        case .points: .points
        case .gist: .gist
        }
    }
}

// MARK: - Widget ghi chú

struct NoteWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Ghi chú"
    static let description = IntentDescription("Chọn ghi chú, mức gấp và kiểu.")

    @Parameter(title: "Ghi chú") var note: NoteEntity?
    @Parameter(title: "Mức gấp", default: .open) var fold: FoldOption
    @Parameter(title: "Kiểu") var preset: PresetEntity?
}

struct NoteEntry: TimelineEntry {
    var date = Date.now
    var note: NoteSnapshot?
    var level = FoldLevel.open
    var preset = WidgetPreset.standard
}

struct NoteProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> NoteEntry { NoteEntry(note: .example) }
    func snapshot(for intent: NoteWidgetIntent, in context: Context) async -> NoteEntry {
        let entry = entry(intent)
        return context.isPreview && entry.note == nil ? NoteEntry(note: .example) : entry
    }
    func timeline(for intent: NoteWidgetIntent, in context: Context) async -> Timeline<NoteEntry> {
        Timeline(entries: [entry(intent)], policy: .never)
    }

    private func entry(_ intent: NoteWidgetIntent) -> NoteEntry {
        let store = SharedStore.shared
        let notes = store.notes()
        // Chưa chọn thì lấy ghi chú đã ghim, rồi tới ghi chú mới nhất.
        let note = intent.note.map { chosen in notes.first { $0.id == chosen.id } } ?? (notes.first(where: \.pinned) ?? notes.first)
        let preset = store.isPro ? store.presets().first { $0.id == intent.preset?.id } : nil
        return NoteEntry(note: note, level: note.flatMap { store.foldLevel(for: $0.id) } ?? intent.fold.level, preset: preset ?? .standard)
    }
}

struct NoteWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "note", intent: NoteWidgetIntent.self, provider: NoteProvider()) { NoteWidgetFace(entry: $0) }
            .configurationDisplayName("Ghi chú")
            .description("Một ghi chú biết gấp, ngay trên màn hình chính.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct NoteWidgetFace: View {
    @Environment(\.widgetFamily) private var family
    var entry: NoteEntry

    var body: some View {
        Group {
            if let note = entry.note {
                switch family {
                case .accessoryInline: Text(note.displayTitle)
                case .accessoryRectangular:
                    VStack(alignment: .leading) {
                        Text(note.displayTitle).font(.headline).lineLimit(1).widgetAccentable()
                        Text(note.gist).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                default: NoteWidgetView(note: note, level: entry.level, preset: entry.preset, family: family)
                }
            } else {
                Text("Chọn một ghi chú để đặt ở đây").foregroundStyle(.secondary)
            }
        }
        .containerBackground(for: .widget) {
            entry.note.map { NoteWidgetView.tinted($0, by: entry.preset).paper.color } ?? Paper.den.color
        }
        .environment(\.colorScheme, Theme.scheme)
        .widgetURL(entry.note.flatMap { URL(string: "pums://note/\($0.id)") })
    }
}

// MARK: - Việc còn lại

struct TodoWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Việc còn lại"
    static let description = IntentDescription("Gom việc chưa xong từ mọi ghi chú.")
    @Parameter(title: "Chỉ lấy thẻ") var tag: String?
}

struct TodoEntry: TimelineEntry {
    struct Item: Identifiable {
        var note: UUID
        var line: NoteLine
        var id: String { "\(note)\(line.index)" }
    }
    var date = Date.now
    var items: [Item] = []
}

struct TodoProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TodoEntry { TodoEntry(items: items([.example], nil)) }
    func snapshot(for intent: TodoWidgetIntent, in context: Context) async -> TodoEntry {
        TodoEntry(items: items(context.isPreview ? [.example] : SharedStore.shared.notes(), intent.tag))
    }
    func timeline(for intent: TodoWidgetIntent, in context: Context) async -> Timeline<TodoEntry> {
        Timeline(entries: [TodoEntry(items: items(SharedStore.shared.notes(), intent.tag))], policy: .never)
    }

    private func items(_ notes: [NoteSnapshot], _ tag: String?) -> [TodoEntry.Item] {
        let wanted = tag?.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).lowercased() ?? ""
        return notes.filter { wanted.isEmpty || NoteText.tags(in: $0.body).contains(wanted) }.flatMap { note in
            NoteText.lines(note.body).filter { $0.isTodo && !$0.isDone && !$0.text.isEmpty }.map { TodoEntry.Item(note: note.id, line: $0) }
        }
    }
}

struct TodoWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "todo", intent: TodoWidgetIntent.self, provider: TodoProvider()) { TodoFace(entry: $0) }
            .configurationDisplayName("Việc còn lại")
            .description("Đánh dấu xong mà không cần mở app.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular])
    }
}

struct TodoFace: View {
    @Environment(\.widgetFamily) private var family
    var entry: TodoEntry

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Text("\(entry.items.count)").font(.title.bold()).contentTransition(.numericText())
                }
                .accessibilityLabel("Còn \(entry.items.count) việc")
            } else if entry.items.isEmpty {
                Label("Xong hết rồi", systemImage: "checkmark").font(.headline)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(entry.items.prefix(family == .systemLarge ? 10 : 4)) { item in
                        Button(intent: ToggleTodoIntent(note: item.note, line: item.line)) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "circle")
                                Text(item.line.text).lineLimit(family == .systemSmall ? 1 : 2)
                            }
                            .font(.system(size: 15, weight: .medium))
                        }
                        .buttonStyle(.plain)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .foregroundStyle(.fore)
        .containerBackground(Paper.den.color, for: .widget)
    }
}

// MARK: - Ghi nhanh

struct CaptureWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Ghi nhanh"
    static let description = IntentDescription("Chọn các nút bạn muốn có.")
    @Parameter(title: "Nút", default: [.write, .speak, .scan, .file]) var modes: [CaptureMode]
}

struct CaptureEntry: TimelineEntry {
    var date = Date.now
    var modes: [CaptureMode]
}

struct CaptureProvider: AppIntentTimelineProvider {
    private let standard: [CaptureMode] = [.write, .speak, .scan, .file]
    func placeholder(in context: Context) -> CaptureEntry { CaptureEntry(modes: standard) }
    func snapshot(for intent: CaptureWidgetIntent, in context: Context) async -> CaptureEntry { entry(intent) }
    func timeline(for intent: CaptureWidgetIntent, in context: Context) async -> Timeline<CaptureEntry> {
        Timeline(entries: [entry(intent)], policy: .never)
    }
    private func entry(_ intent: CaptureWidgetIntent) -> CaptureEntry {
        var seen = Set<CaptureMode>()
        let modes = intent.modes.filter { seen.insert($0).inserted }
        return CaptureEntry(modes: modes.isEmpty ? standard : Array(modes.prefix(4)))
    }
}

struct CaptureWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "capture", intent: CaptureWidgetIntent.self, provider: CaptureProvider()) { CaptureFace(entry: $0) }
            .configurationDisplayName("Ghi nhanh")
            .description("Viết, nói, chụp hoặc nhập tệp chỉ với một chạm.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}

struct CaptureFace: View {
    @Environment(\.widgetFamily) private var family
    var entry: CaptureEntry

    var body: some View {
        Group {
            if family == .accessoryCircular {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: entry.modes[0].symbol).font(.title2)
                }
                .widgetURL(entry.modes[0].url)
            } else {
                let columns = family == .systemMedium ? entry.modes.count : min(2, entry.modes.count)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
                    ForEach(entry.modes) { mode in
                        Link(destination: mode.url) {
                            Image(systemName: mode.symbol).font(.system(size: 24, weight: .medium))
                                .frame(maxWidth: .infinity, minHeight: 60)
                                .background(.fore.opacity(0.1), in: .rect(cornerRadius: 18))
                        }
                        .accessibilityLabel(mode.name)
                    }
                }
            }
        }
        .foregroundStyle(.fore)
        .containerBackground(.back, for: .widget)
    }
}

struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "capture-control") {
            ControlWidgetButton(action: CaptureIntent()) { Label("Ghi nhanh", systemImage: "square.and.pencil") }
        }
        .displayName("Ghi nhanh")
    }
}

extension NoteSnapshot {
    static let example = NoteSnapshot(
        id: UUID(), title: String(localized: "Cuối tuần"),
        body: [String(localized: "Mua cà phê"), String(localized: "Gọi cho mẹ")].map { NoteText.todo + $0 }.joined(separator: "\n"),
        paper: .den, points: [String(localized: "Mua cà phê"), String(localized: "Gọi cho mẹ")], gist: String(localized: "Gọi cho mẹ"), pinned: false, updated: .now)
}
