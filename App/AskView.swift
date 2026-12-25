import SwiftData
import SwiftUI

/// Hỏi bằng một câu, nhận câu trả lời kèm những ghi chú đã dùng.
struct AskView: View {
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Note> { $0.trashedAt == nil && !$0.locked }) private var notes: [Note]
    @State private var question = ""
    @State private var asked = ""
    @State private var answer = ""
    @State private var problem: String?
    @State private var sources: [NoteSnapshot] = []
    @State private var task: Task<Void, Never>?
    @FocusState private var focused: Bool

    private let suggestions = [String(localized: "Tuần này tôi còn việc gì?"), String(localized: "Tôi đã ghi gì về khách hàng?"), String(localized: "Những ý tưởng nào chưa làm?")]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if asked.isEmpty {
                        NavigationLink("Lập kế hoạch hôm nay") { PlanView(span: .today) }.buttonStyle(.plain).font(.title2.bold()).frame(minHeight: 44)
                        NavigationLink("Lập kế hoạch tuần này") { PlanView(span: .week) }.buttonStyle(.plain).font(.title2.bold()).frame(minHeight: 44)
                        ForEach(suggestions, id: \.self) { text in
                            Button(text) { question = text; ask() }
                                .buttonStyle(.plain).font(.title3.weight(.medium)).foregroundStyle(.secondary)
                                .frame(minHeight: 44)
                        }
                    } else {
                        Text(asked).font(.title2.bold())
                        if let problem {
                            Text(problem).foregroundStyle(.secondary)
                        } else {
                            Text(answer.isEmpty ? String(localized: "Đang đọc ghi chú") : answer)
                                .foregroundStyle(answer.isEmpty ? .secondary : .primary)
                                .textSelection(.enabled)
                                .contentTransition(.opacity)
                                .animation(.smooth, value: answer)
                        }
                        ForEach(sources) { note in
                            Button { dismiss(); router.show(note.id) } label: {
                                FoldedContent(note: note, level: .gist)
                                    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                                    .background { SheetBackground(paper: note.paper) }
                            }
                            .buttonStyle(SheetPress())
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    TextField("Hỏi ghi chú của bạn", text: $question).focused($focused).submitLabel(.send).onSubmit(ask)
                    Button("Hỏi", systemImage: "arrow.up", action: ask)
                        .labelStyle(.iconOnly).font(.headline).foregroundStyle(.black)
                        .frame(width: 36, height: 36).background(.white, in: .circle)
                        .opacity(question.isEmpty ? 0.3 : 1).disabled(question.isEmpty)
                }
                .padding(.leading, 18).padding(6)
                .glassEffect(.regular.interactive(), in: .capsule)
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .navigationTitle("Hỏi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } } }
        }
        .onDisappear { task?.cancel() }
    }

    private func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        task?.cancel()
        focused = false
        question = ""
        answer = ""
        problem = nil
        let habits = SharedStore.shared.habits()
        let ranked = notes.map { note in
            (note, NoteText.score(query: text, title: note.title, body: note.body) * habits.boost(note: note.id, tags: NoteText.tags(in: note.body)))
        }
            .sorted { ($0.1, $0.0.updated) > ($1.1, $1.0.updated) }
        let matching = ranked.filter { $0.1 > 0 }
        // Câu hỏi chung chung không trùng từ nào thì đọc những ghi chú mới nhất.
        let used = (matching.isEmpty ? ranked : matching).prefix(5).map(\.0.snapshot)
        withAnimation(.smooth) { asked = text; sources = used }

        if let reason = Intelligence.problem {
            problem = reason + (used.isEmpty ? "" : " " + String(localized: "Đây là những ghi chú gần nhất với câu hỏi."))
            return
        }
        guard !used.isEmpty else { problem = String(localized: "Chưa có ghi chú nào để đọc."); return }
        task = Task {
            do {
                for try await part in Intelligence.answer(text, from: used) { answer = part.content }
            } catch {
                if !Task.isCancelled { problem = Intelligence.message(for: error) }
            }
        }
    }
}
