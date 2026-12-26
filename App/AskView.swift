import SwiftData
import SwiftUI

/// Trò chuyện với AI về ghi chú. Hỏi: gõ hoặc nói, đáp thẳng bằng chữ chạy kèm ghi chú nguồn. Tư vấn: Pums hỏi trước, khuyên ngắn, rồi hỏi tiếp cho tới khi chốt được việc.
struct AskView: View {
    /// Vào thẳng phần nào khi mở.
    enum Start: Hashable { case advise, ask, voice, deep, plan(PlanSpan) }

    /// Ghi chú đang được bàn tới. nil: cả thư viện.
    var focus: UUID?
    var start = Start.advise
    @Environment(Pro.self) private var pro
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Note> { $0.trashedAt == nil && !$0.locked }, sort: \Note.updated, order: .reverse) private var notes: [Note]
    @State private var asker = Adviser(.ask)
    @State private var counsel = Adviser(.advise)
    @State private var mode = Adviser.Mode.advise
    @State private var draft = ""
    @State private var path: [PlanSpan] = []
    @State private var dictation = Dictation()
    @State private var isListening = false
    /// Đọc sâu: đọc nhiều ghi chú qua nhiều lượt, thuộc Pro.
    @State private var isDeep = false
    @State private var showsPro = false
    @State private var hasStarted = false
    @AppStorage("speechLanguage") private var language = AppLanguage.current
    @FocusState private var focused: Bool

    private var adviser: Adviser { mode == .ask ? asker : counsel }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        prompt(adviser.opening, adviser.openingOptions, isLive: adviser.turns.isEmpty)
                        if mode == .advise, adviser.turns.isEmpty, focus == nil {
                            VStack(alignment: .leading, spacing: 4) {
                                NavigationLink("Lập kế hoạch hôm nay", value: PlanSpan.today).frame(minHeight: 44)
                                NavigationLink("Lập kế hoạch tuần này", value: PlanSpan.week).frame(minHeight: 44)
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
                // Chữ chạy tới đâu, màn hình theo tới đó.
                .defaultScrollAnchor(.bottom, for: .sizeChanges)
                .onChange(of: adviser.turns.count) { withAnimation(.smooth) { reader.scrollTo("end", anchor: .bottom) } }
                .onChange(of: adviser.isThinking) { withAnimation(.smooth) { reader.scrollTo("end", anchor: .bottom) } }
            }
            .safeAreaInset(edge: .bottom) { bar }
            .navigationDestination(for: PlanSpan.self) { PlanView(span: $0) }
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
                if mode == .advise ? !adviser.turns.isEmpty : adviser.canSave {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Chốt thành ghi chú", systemImage: "square.and.arrow.down", action: save).disabled(!adviser.canSave)
                    }
                }
            }
        }
        .onAppear(perform: begin)
        .onDisappear { asker.stop(); counsel.stop(); hush() }
        .sheet(isPresented: $showsPro) { ProView().presentationBackground(.back) }
        // Ngừng nói một nhịp là gửi, không phải bấm thêm.
        .task(id: dictation.text) {
            guard isListening, !dictation.text.isEmpty else { return }
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { sendSpoken() }
        }
        .onChange(of: dictation.isRunning) { _, isRunning in
            guard isListening, !isRunning else { return }
            if dictation.text.isEmpty { isListening = false } else { sendSpoken() }
        }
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
                RunningText(turn.reply, isWriting: isLast && adviser.isThinking, hasRun: turn.hasRun) {
                    withAnimation(.smooth) { adviser.finishRunning(turn.id) }
                }
            } else if turn.problem == nil {
                Text(turn.progress ?? String(localized: "Đang đọc ghi chú")).foregroundStyle(.secondary).monospacedDigit().contentTransition(.numericText())
            }
            if let problem = turn.problem { Text(problem).foregroundStyle(.secondary) }
            if !turn.sources.isEmpty, turn.hasRun || turn.problem != nil {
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
            if !turn.question.isEmpty, turn.hasRun || turn.reply.isEmpty { prompt(turn.question, turn.options, isLive: isLast && !adviser.isThinking) }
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
        VStack(alignment: .leading, spacing: 10) {
            if let problem = dictation.problem, !isListening {
                Text(problem).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 18)
            }
            if mode == .ask, !isListening { deepSwitch }
            HStack {
                if isListening { listening } else { typing }
            }
            .padding(4)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        }
        .padding(.horizontal, 16).padding(.bottom, 8)
        .animation(.smooth, value: isListening)
    }

    private var deepSwitch: some View {
        Button {
            if pro.isActive { withAnimation(.snappy) { isDeep.toggle() } } else { showsPro = true }
        } label: {
            Label(pro.isActive ? "Đọc sâu" : "Đọc sâu (Pro)", systemImage: "text.magnifyingglass")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isDeep ? .back : .fore)
                .padding(.horizontal, 14).frame(minHeight: 44)
                .background(isDeep ? AnyShapeStyle(.fore) : AnyShapeStyle(.card), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(SheetPress())
        .accessibilityAddTraits(isDeep ? .isSelected : [])
        .accessibilityHint("Đọc nhiều ghi chú qua nhiều lượt rồi tổng hợp. Mất lâu hơn.")
    }

    @ViewBuilder private var typing: some View {
        TextField(mode == .ask ? "Hỏi về ghi chú của bạn" : "Trả lời hoặc hỏi thêm", text: $draft).focused($focused).submitLabel(.send).onSubmit { send(draft) }
            .padding(.leading, 14)
        if draft.isEmpty {
            // Chạm để nói, nhấn giữ để đổi ngôn ngữ nói.
            Menu {
                Picker("Ngôn ngữ nói", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text(verbatim: $0.name).tag($0) }
                }
            } label: {
                Image(systemName: "mic").font(.headline).foregroundStyle(.fore).frame(width: 44, height: 44).contentShape(.circle)
            } primaryAction: {
                listen()
            }
            .accessibilityLabel("Hỏi bằng giọng nói")
            .disabled(adviser.isThinking || adviser.isSaving)
        } else {
            arrow(enabled: canSend) { send(draft) }
        }
    }

    @ViewBuilder private var listening: some View {
        Button("Huỷ", systemImage: "xmark") { hush() }
            .labelStyle(.iconOnly).font(.headline).foregroundStyle(.fore).frame(width: 44, height: 44)
        Text(dictation.text.isEmpty ? String(localized: "Bạn cứ nói") : dictation.text)
            .foregroundStyle(dictation.text.isEmpty ? .secondary : .primary)
            .lineLimit(4).truncationMode(.head)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentTransition(.opacity).animation(.smooth, value: dictation.text)
        // Tờ giấy phập phồng theo giọng nói.
        FoldGlyph(closed: 1 - dictation.level)
            .stroke(.fore, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            .frame(width: 26, height: 18).padding(.horizontal, 6)
            .accessibilityHidden(true)
        arrow(enabled: !dictation.text.isEmpty) { sendSpoken() }
    }

    private func arrow(enabled: Bool, action: @escaping () -> Void) -> some View {
        Button("Gửi", systemImage: "arrow.up", action: action)
            .labelStyle(.iconOnly).font(.headline).foregroundStyle(.back)
            .frame(width: 44, height: 44).background(.fore, in: .circle)
            .opacity(enabled ? 1 : 0.3).disabled(!enabled)
    }

    private func begin() {
        for one in [asker, counsel] { one.open(notes, focus: focus) }
        guard !hasStarted else { return }
        hasStarted = true
        switch start {
        case .advise: break
        case .ask: mode = .ask
        case .voice: mode = .ask; listen()
        case .deep: mode = .ask; isDeep = pro.isActive
        case .plan(let span): path = [span]
        }
    }

    private func listen() {
        guard !isListening, !adviser.isThinking, !adviser.isSaving else { return }
        focused = false
        isListening = true
        Task {
            await dictation.start(language)
            // Đã huỷ trong lúc chờ xin quyền thì tắt micrô ngay; không mở được micrô thì về lại ô chữ.
            if !isListening { dictation.stop() } else if dictation.problem != nil { isListening = false }
        }
    }

    private func hush() {
        isListening = false
        dictation.stop()
    }

    private func sendSpoken() {
        guard isListening else { return }
        let said = dictation.text
        hush()
        send(said)
    }

    private var canSend: Bool { !adviser.isThinking && !adviser.isSaving && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func send(_ text: String) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty, !adviser.isThinking, !adviser.isSaving else { return }
        draft = ""
        focused = false
        withAnimation(.smooth) { adviser.send(said, notes: notes, focus: focus, deep: isDeep && pro.isActive) }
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
