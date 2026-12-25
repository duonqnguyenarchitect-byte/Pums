import FoundationModels
import SwiftData
import SwiftUI

@Generable
struct PlanResult {
    @Generable
    struct Item {
        @Guide(description: "The number of the task from the list")
        var task: Int
        @Guide(description: "The number of the time slot from the list")
        var slot: Int
    }
    @Guide(description: "Every task exactly once, in the order it should be done")
    var items: [Item]
    @Guide(description: "One short friendly sentence on how the plan is arranged, in the requested language")
    var note: String
}

enum PlanSpan: String, CaseIterable, Identifiable {
    case today, week
    var id: String { rawValue }
}

/// Kế hoạch từ những việc còn dở trong ghi chú, xếp theo thói quen. Đánh dấu ở đây là đánh dấu ngay trong ghi chú gốc.
struct PlanView: View {
    @State var span: PlanSpan
    @Environment(Router.self) private var router
    @Query(filter: #Predicate<Note> { $0.trashedAt == nil && !$0.locked }, sort: \Note.updated, order: .reverse) private var notes: [Note]
    @State private var tasks: [PlanTask] = []
    @State private var order: [Int] = []
    @State private var slotOf: [Int: Int] = [:]
    @State private var done: Set<Int> = []
    @State private var summary = ""
    @State private var isThinking = false

    private let habits = SharedStore.shared.habits()

    private var slots: [Int] { span == .today ? Planner.openSlots(now: .now) : Array(0..<7) }

    private func name(_ slot: Int) -> String {
        if span == .today {
            return [String(localized: "Buổi sáng"), String(localized: "Buổi chiều"), String(localized: "Buổi tối")][slot]
        }
        if slot == 0 { return String(localized: "Hôm nay") }
        return day(slot).formatted(.dateTime.weekday(.wide).day().month())
    }

    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: .now) ?? .now }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                Picker("Khoảng thời gian", selection: $span) {
                    Text("Hôm nay").tag(PlanSpan.today)
                    Text("Tuần này").tag(PlanSpan.week)
                }
                .pickerStyle(.segmented)

                if tasks.isEmpty {
                    ContentUnavailableView("Không còn việc nào", systemImage: "checkmark.circle",
                                           description: Text("Thêm việc cần làm trong ghi chú, chúng sẽ được xếp lịch ở đây.")).padding(.top, 60)
                } else {
                    if isThinking || !summary.isEmpty {
                        Text(isThinking ? String(localized: "Đang xếp theo thói quen của bạn") : summary)
                            .font(.title3.weight(.medium)).foregroundStyle(isThinking ? .secondary : .primary).contentTransition(.opacity)
                    }
                    ForEach(slots, id: \.self) { slot in
                        let list = order.filter { slotOf[$0] == slot }.compactMap { id in tasks.first { $0.id == id } }
                        if !list.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(name(slot)).font(.headline).padding(.bottom, 4)
                                ForEach(list) { row($0) }
                            }
                            .transition(.opacity)
                        }
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Kế hoạch")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !tasks.isEmpty {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu thành ghi chú", systemImage: "square.and.arrow.down", action: save).disabled(isThinking)
                }
            }
        }
        .task(id: span) { await plan() }
    }

    private func row(_ task: PlanTask) -> some View {
        let isDone = done.contains(task.id)
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Button { toggle(task) } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.title3).contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.line.text).strikethrough(isDone).opacity(isDone ? 0.5 : 1)
                        Text(task.noteTitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isDone ? "Đã xong" : "Chưa xong")
            Menu("Dời sang", systemImage: "arrow.up.arrow.down") {
                ForEach(slots, id: \.self) { slot in Button(name(slot)) { withAnimation(.smooth) { slotOf[task.id] = slot } } }
            }
            .labelStyle(.iconOnly).foregroundStyle(.secondary).frame(width: 44, height: 44)
        }
        .frame(minHeight: 48)
        .sensoryFeedback(.success, trigger: isDone) { _, new in new }
    }

    // MARK: Xếp lịch

    private func plan() async {
        collect()
        guard !tasks.isEmpty else { return }
        let slots = slots
        let best = span == .today ? habits.peak.map(Planner.slot(hour:)) : nil
        let first = Planner.assign(tasks, slots: slots, habits: habits, best: best) { due in
            if span == .today {
                return Calendar.current.isDateInToday(due) ? Planner.slot(hour: Calendar.current.component(.hour, from: due)) : nil
            }
            let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: .now), to: Calendar.current.startOfDay(for: due)).day
            return days.flatMap { (0..<7).contains($0) ? $0 : nil }
        }
        // Có ngay một bản dùng được, AI chỉ sắp lại cho hợp lý hơn.
        withAnimation(.smooth) { slotOf = first; order = tasks.map(\.id); summary = "" }

        guard Intelligence.problem == nil else { return }
        isThinking = true
        let result = try? await Intelligence.plan(tasks, slots: slots.map { ($0, name($0)) }, habits: habits)
        guard !Task.isCancelled else { return }
        withAnimation(.spring(duration: 0.6, bounce: 0.15)) {
            isThinking = false
            guard let result else { return }
            // Bỏ số lạ; việc nào AI quên thì giữ chỗ cũ.
            var seen = Set<Int>()
            let valid = result.items.filter { item in
                tasks.contains { $0.id == item.task } && slots.contains(item.slot) && seen.insert(item.task).inserted
            }
            for item in valid where tasks.first(where: { $0.id == item.task })?.due == nil { slotOf[item.task] = item.slot }
            order = valid.map(\.task) + tasks.map(\.id).filter { !seen.contains($0) }
            summary = result.note
        }
    }

    private func collect() {
        var found: [PlanTask] = []
        // Kế hoạch đã lưu cũng là ghi chú, nên cùng một việc có thể xuất hiện hai lần.
        var seen = Set<String>()
        for note in notes {
            let tags = NoteText.tags(in: note.body)
            for line in NoteText.lines(note.body) where line.isTodo && !line.isDone && !line.text.isEmpty && seen.insert(NoteText.plain(line.text)).inserted {
                found.append(PlanTask(id: 0, note: note.id, noteTitle: note.snapshot.displayTitle, line: line, tags: tags,
                                      due: note.reminder.flatMap { $0 > .now ? $0 : nil }))
            }
        }
        let limit = span == .today ? 12 : 24
        found.sort { a, b in
            if (a.due != nil) != (b.due != nil) { return a.due != nil }
            return habits.boost(note: a.note, tags: a.tags) > habits.boost(note: b.note, tags: b.tags)
        }
        tasks = found.prefix(limit).enumerated().map { index, task in
            var task = task
            task.id = index + 1
            return task
        }
        done = []
    }

    private func toggle(_ task: PlanTask) {
        let now = !done.contains(task.id)
        withAnimation(.snappy) { if now { done.insert(task.id) } else { done.remove(task.id) } }
        guard let note = Library.note(task.note) else { return }
        note.body = NoteText.setDone(note.body, index: task.line.index, text: task.line.text, done: now)
        note.updated = .now
        if now { SharedStore.shared.learn { $0.worked(weight: 2) } }
        Library.sync()
    }

    private func save() {
        let body = slots.compactMap { slot -> String? in
            let list = order.filter { slotOf[$0] == slot }.compactMap { id in tasks.first { $0.id == id } }
            guard !list.isEmpty else { return nil }
            return NoteText.heading + name(slot) + "\n" + list.map { (done.contains($0.id) ? NoteText.done : NoteText.todo) + $0.line.text }.joined(separator: "\n")
        }.joined(separator: "\n")
        let title = String(localized: "Kế hoạch") + " " + Date.now.formatted(.dateTime.day().month())
        let note = Note(title: title, body: body)
        note.foldLocally()
        Library.context.insert(note)
        Library.sync()
        router.show(note.id)
    }
}
