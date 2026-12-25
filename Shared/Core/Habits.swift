import Foundation

/// Thói quen học từ cách dùng app. Chỉ có số đếm, không có nội dung ghi chú, và không rời khỏi máy.
struct Habits: Codable, Equatable {
    var isOn = true
    /// Mức hoạt động theo từng giờ trong ngày.
    var hours = [Double](repeating: 0, count: 24)
    var tags: [String: Double] = [:]
    var opens: [String: Double] = [:]

    /// Việc cũ nhạt dần để thói quen mới thay chỗ.
    private static let fade = 0.99

    mutating func worked(at date: Date = .now, calendar: Calendar = .current, weight: Double = 1) {
        guard isOn else { return }
        hours = hours.map { $0 * Self.fade }
        hours[calendar.component(.hour, from: date)] += weight
    }

    mutating func opened(note: UUID, tags noteTags: [String]) {
        guard isOn else { return }
        opens = opens.mapValues { $0 * Self.fade }.filter { $0.value > 0.05 }
        tags = tags.mapValues { $0 * Self.fade }.filter { $0.value > 0.05 }
        opens[note.uuidString, default: 0] += 1
        for tag in noteTags { tags[tag, default: 0] += 1 }
    }

    /// Hệ số từ 1 đến 1.6: thói quen chỉ phân hạng giữa những kết quả đã khớp, không lấn át nội dung.
    func boost(note: UUID, tags noteTags: [String]) -> Double {
        guard isOn else { return 1 }
        let byOpen = (opens[note.uuidString] ?? 0) / max(opens.values.max() ?? 1, 1)
        let byTag = (noteTags.compactMap { tags[$0] }.max() ?? 0) / max(tags.values.max() ?? 1, 1)
        return 1 + 0.3 * byOpen + 0.3 * byTag
    }

    /// Hai giờ liền nhau hay làm việc nhất, nil khi chưa đủ dữ liệu.
    var peak: Int? {
        guard isOn, hours.reduce(0, +) >= 8 else { return nil }
        let pairs: [Double] = (0..<24).map { hours[$0] + hours[($0 + 1) % 24] }
        return pairs.indices.max { pairs[$0] < pairs[$1] }
    }

    var favouriteTags: [String] {
        isOn ? tags.filter { $0.value >= 2 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(4).map(\.key) : []
    }
}

struct PlanTask: Identifiable, Equatable {
    var id: Int
    var note: UUID
    var noteTitle: String
    var line: NoteLine
    var tags: [String] = []
    var due: Date?
}

enum Planner {
    /// Buổi trong ngày: 0 sáng, 1 chiều, 2 tối.
    static func slot(hour: Int) -> Int { hour < 5 ? 2 : hour < 12 ? 0 : hour < 18 ? 1 : 2 }

    /// Các buổi hôm nay còn dùng được.
    static func openSlots(now: Date, calendar: Calendar = .current) -> [Int] {
        Array(min(2, slot(hour: calendar.component(.hour, from: now)))...2)
    }

    /// Xếp không cần AI: việc có hạn vào đúng hạn, việc thuộc chủ đề hay làm vào buổi làm việc tốt nhất, phần còn lại rải đều.
    static func assign(_ tasks: [PlanTask], slots: [Int], habits: Habits, best: Int?, dueSlot: (Date) -> Int?) -> [Int: Int] {
        guard !slots.isEmpty else { return [:] }
        var load = Dictionary(uniqueKeysWithValues: slots.map { ($0, 0) })
        var result: [Int: Int] = [:]
        func put(_ task: PlanTask, _ slot: Int) { result[task.id] = slot; load[slot, default: 0] += 1 }

        for task in tasks { if let due = task.due, let slot = dueSlot(due), slots.contains(slot) { put(task, slot) } }
        let rest = tasks.filter { result[$0.id] == nil }
            .sorted { habits.boost(note: $0.note, tags: $0.tags) > habits.boost(note: $1.note, tags: $1.tags) }
        let share = Int((Double(tasks.count) / Double(slots.count)).rounded(.up))
        for task in rest {
            if let best, slots.contains(best), load[best]! < share + 1 {
                put(task, best)
            } else {
                put(task, slots.min { load[$0]! < load[$1]! }!)
            }
        }
        return result
    }
}
