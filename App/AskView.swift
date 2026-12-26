import SwiftData
import SwiftUI

/// Trò chuyện với AI về ghi chú. Hỏi: đáp thẳng kèm ghi chú nguồn. Tư vấn: Pums hỏi trước, khuyên ngắn, rồi hỏi tiếp cho tới khi chốt được việc.
struct AskView: View {
    /// Ghi chú đang được bàn tới. nil: cả thư viện.
    var focus: UUID?
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Note> { $0.trashedAt == nil && !$0.locked }, sort: \Note.updated, order: .reverse) private var notes: [Note]
    @State private var asker = Adviser(.ask)
    @State private var counsel = Adviser(.advise)
    @State private var mode = Adviser.Mode.advise
    @State private var draft = ""
    @FocusState private var focused: Bool

    private var adviser: Adviser { mode == .ask ? asker : counsel }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        prompt(adviser.opening, adviser.openingOptions, isLive: adviser.turns.isEmpty)
                        if mode == .advise, adviser.turns.isEmpty, focus == nil {
                            VStack(alignment: .leading, spacing: 4) {
                                NavigationLink("Lập kế hoạch hôm nay") { PlanView(span: .today) }.frame(minHeight: 44)
                                NavigationLink("Lập kế hoạch tuần này") { PlanView(span: .week) }.frame(minHeight: 44)
                            }
                            .buttonStyle(.plain).font(.title3.weight(.medium)).foregroundStyle(.secondary)
                        }
                        ForEach(adviser.turns) { turn in
                            row(turn).id(turn.id)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: adviser.turns.count) { withAnimation(.smooth) { reader.scrollTo("end", anchor: .bottom) } }
                .onChange(of: adviser.isThinking) { withAnimation(.smooth) { reader.scrollTo("end", anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom) { bar }
            .navigationTitle(mode == .ask ? "Hỏi" : "Tư vấn")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    Picker("Cách trò chuyện", selection: $mode.animation(.smooth)) {
                        Text("Hỏi").tag(Adviser.Mode.ask)
                        Text("Tư vấn").tag(Adviser.Mode.advise)
                    }
                    .pickerStyle(.segmented).fixedSize()
                }
                if mode == .advise, !adviser.turns.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Chốt thành ghi chú", systemImage: "square.and.arrow.down", action: save).disabled(!adviser.canSave)
                    }
                }
            }
        }
        .onAppear { for one in [asker, counsel] { one.open(notes, focus: focus) } }
        .onDisappear { asker.stop(); counsel.stop() }
        .sensoryFeedback(.impact(weight: .light), trigger: adviser.isThinking) { was, _ in was }
    }

    private func row(_ turn: Adviser.Turn) -> some View {
        let isLast = turn.id == adviser.turns.last?.id
        return VStack(alignment: .leading, spacing: 16) {
            Text(turn.said)
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(Color.card, in: .rect(cornerRadius: 22))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
            if !turn.reply.isEmpty {
                Text(turn.reply).textSelection(.enabled).contentTransition(.opacity).animation(.smooth, value: turn.reply)
            } else if turn.problem == nil {
                Text("Đang đọc ghi chú").foregroundStyle(.secondary)
            }
            if let problem = turn.problem { Text(problem).foregroundStyle(.secondary) }
            if !turn.sources.isEmpty, !turn.reply.isEmpty || turn.problem != nil {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(turn.sources) { note in
                            Button { dismiss(); router.show(note.id) } label: {
                                Label(note.displayTitle, systemImage: "doc.text").font(.footnote).lineLimit(1).frame(maxWidth: 200)
                                    .padding(.horizontal, 12).frame(minHeight: 44)
                                    .background(Color.card, in: .capsule)
                            }
                            .buttonStyle(SheetPress()).accessibilityIdentifier("nguon")
                        }
                    }
                }
                .scrollIndicators(.hidden).scrollClipDisabled()
            }
            if !turn.question.isEmpty { prompt(turn.question, turn.options, isLive: isLast && !adviser.isThinking) }
        }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// Câu hỏi của Pums. Các câu trả lời để chạm chỉ có ở câu hỏi mới nhất.
    private func prompt(_ question: String, _ options: [String], isLive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(question).font(.title2.bold()).contentTransition(.opacity).animation(.smooth, value: question)
            if isLive {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(options, id: \.self) { option in
                        Button { send(option) } label: {
                            Text(option).multilineTextAlignment(.leading).padding(.horizontal, 18).padding(.vertical, 12).frame(minHeight: 44)
                                .overlay { RoundedRectangle(cornerRadius: 22).stroke(.fore.opacity(0.35), lineWidth: 1) }
                                .contentShape(.rect(cornerRadius: 22))
                        }
                        .buttonStyle(SheetPress())
                        .accessibilityIdentifier("goi-y")
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    private var bar: some View {
        HStack {
            TextField(mode == .ask ? "Hỏi về ghi chú của bạn" : "Trả lời hoặc hỏi thêm", text: $draft).focused($focused).submitLabel(.send).onSubmit { send(draft) }
            Button("Gửi", systemImage: "arrow.up") { send(draft) }
                .labelStyle(.iconOnly).font(.headline).foregroundStyle(.back)
                .frame(width: 44, height: 44).background(.fore, in: .circle)
                .opacity(canSend ? 1 : 0.3).disabled(!canSend)
        }
        .padding(.leading, 18).padding(4)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    private var canSend: Bool { !adviser.isThinking && !adviser.isSaving && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send(_ text: String) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !adviser.isThinking, !adviser.isSaving else { return }
        draft = ""
        focused = false
        withAnimation(.smooth) { adviser.send(said, notes: notes, focus: focus) }
    }

    private func save() {
        Task {
            guard let result = await adviser.conclude() else { return }
            let note = Note(title: result.title, body: result.body)
            note.foldLocally()
            Library.context.insert(note)
            Library.sync()
            dismiss()
            router.show(note.id)
        }
    }
}
