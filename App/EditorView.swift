import LocalAuthentication
import StoreKit
import SwiftData
import SwiftUI
import UserNotifications

/// Lúc hợp để xin đánh giá: ngày thứ ba, rồi ngày thứ hai mươi, mà người dùng có gấp ghi chú. Apple tự giới hạn số lần bảng này hiện ra.
private enum ReviewMoment {
    static func isDue(now: Date = .now, store: UserDefaults = .standard) -> Bool {
        let last = store.object(forKey: "lastFoldDay") as? Date
        if let last, Calendar.current.isDate(last, inSameDayAs: now) { return false }
        let days = store.integer(forKey: "foldDays") + 1
        store.set(now, forKey: "lastFoldDay")
        store.set(days, forKey: "foldDays")
        return days == 3 || days == 20
    }
}

struct EditorView: View {
    @Bindable var note: Note
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Note> { $0.trashedAt == nil }) private var notes: [Note]

    @State private var controller = TextController()
    @State private var level = FoldLevel.open
    /// Ảnh của trang, chỉ tồn tại khi giấy đang gấp dở.
    @State private var page: UIImage?
    @State private var lastPage: UIImage?
    @State private var progress = 0.0
    @State private var pinchStart: FoldLevel?
    @State private var sheet: Panel?
    @State private var isOpen = false
    @State private var original = ""
    @FocusState private var titleFocused: Bool
    @Namespace private var space
    @AppStorage(Lock.shakeKey) private var shakeLocks = true
    @State private var folder = LetterFolder()
    @State private var area = CGRect.zero
    /// Vừa khoá xong thì chờ người dùng bấm, không hỏi Face ID ngay rồi tự mở lại.
    @State private var justLocked = false
    @State private var needsPasscode = false
    /// Đã biết tóm tắt nằm ở đâu, qua gợi ý hoặc tự gấp.
    @AppStorage("knowsSummary") private var knowsSummary = false
    @Environment(Pro.self) private var pro
    @Environment(\.requestReview) private var requestReview
    @AppStorage(ChartStyle.key) private var chartStyle = ChartStyle.mono
    /// Có khi nội dung đủ số liệu để vẽ. Đọc bằng mã, không qua AI.
    @State private var chart: NoteChart?

    enum Panel: Identifiable {
        case speak, scan, draw, file, link, reminder, advise, rewrite(Rewrite), photo(Int), chart
        var id: String { String(describing: self) }
    }

    private var ink: Color { note.paper.ink }
    private var isSettled: Bool { page == nil }

    var body: some View {
        Group {
            if note.locked && !isOpen {
                LockedView(note: note, size: area.size, asks: !justLocked, opened: opened)
            } else {
                content
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { area = $0 }
        .overlay {
            if folder.isShowing {
                ZStack {
                    note.paper.page.ignoresSafeArea()
                    LetterFold(progress: folder.progress, size: area.size, paper: note.paper, page: folder.page)
                }
                .transition(.opacity)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .shaken)) { _ in if shakeLocks { lockByShaking() } }
        .alert("Đặt mật mã cho iPhone trước", isPresented: $needsPasscode) {} message: {
            Text("Pums dùng Face ID hoặc mật mã của máy để mở lại ghi chú đã khoá.")
        }
        .onChange(of: note.locked) { _, isLocked in if isLocked { justLocked = true } }
        .background(note.paper.page.ignoresSafeArea())
        .environment(\.colorScheme, note.paper.scheme)
        .toolbarColorScheme(note.paper.scheme, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !note.locked || isOpen, !folder.isShowing {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    ShareLink(item: NoteText.markdown(title: note.title, body: note.body)) {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up")
                    }
                    Menu("Thêm", systemImage: "ellipsis") {
                        Button("Nhắc tôi", systemImage: "bell") { sheet = .reminder }
                        Button("Chụp hoặc thêm ảnh", systemImage: "camera") { sheet = .scan }
                        Button("Nhập tệp", systemImage: "tray.and.arrow.down") { sheet = .file }
                        Button("Vẽ", systemImage: "scribble") { sheet = .draw }
                        NoteActions(note: note)
                    }
                }
            }
        }
        .tint(ink)
        .sheet(item: $sheet) { panel($0).presentationBackground(.back) }
        .onAppear(perform: start)
        .onDisappear(perform: close)
        .task { await focusTitle() }
        .onChange(of: phase) { _, phase in if phase == .background, note.locked { isOpen = false; justLocked = false } }
        .onChange(of: note.body) { note.updated = .now }
        .onChange(of: note.title) { note.updated = .now }
        // Đang gõ thì chờ một nhịp rồi mới đọc lại số.
        .task(id: note.body) {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { withAnimation(.snappy) { readChart() } }
        }
    }

    // MARK: Trang giấy

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Tiêu đề", text: $note.title, axis: .vertical)
                .font(.system(.title, weight: .bold))
                .focused($titleFocused)
                .submitLabel(.next)
                .onChange(of: note.title) { _, new in
                    // Return ở tiêu đề thì nhảy xuống bài.
                    if new.contains("\n") {
                        note.title = new.replacingOccurrences(of: "\n", with: "")
                        controller.focus()
                    }
                }
                .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 6)

            if let data = note.drawing, level == .open {
                Button { sheet = .draw } label: {
                    DrawingPreview(data: data, dark: note.paper.scheme == .dark).frame(maxHeight: 220).frame(maxWidth: .infinity)
                }
                .buttonStyle(SheetPress()).padding(.horizontal, 24).padding(.bottom, 8)
            }

            if !note.photos.isEmpty, level == .open { photoStrip }

            GeometryReader { area in
                ZStack(alignment: .top) {
                    NoteTextView(text: $note.body, ink: UIColor(ink), controller: controller, openLink: follow)
                        .opacity(isSettled && level == .open ? 1 : 0)
                        .allowsHitTesting(level == .open)
                        .accessibilityHidden(level != .open)

                    if page != nil || level != .open {
                        VStack(alignment: .leading, spacing: 0) {
                            if let page {
                                PleatedSheet(progress: progress, size: area.size, paper: note.paper == .den ? note.paper.color : note.paper.page) {
                                    Image(uiImage: page).resizable()
                                }
                            }
                            folded.opacity(page == nil ? 1 : progress)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
            }
        }
        .frame(maxWidth: 720).frame(maxWidth: .infinity)
        .foregroundStyle(ink)
        .sensoryFeedback(.impact(weight: .medium), trigger: level)
        .safeAreaInset(edge: .bottom) { bar }
        // Nhận cả ngón tay đặt lên vùng thanh dưới, vì khi chụm rộng một ngón hay rơi vào đó.
        .contentShape(.rect)
        .simultaneousGesture(pinch)
    }

    private var photoStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(Array(note.photos.enumerated()), id: \.offset) { index, data in
                    Button { sheet = .photo(index) } label: { PhotoThumb(data: data).frame(height: 130) }
                        .buttonStyle(SheetPress())
                        .contextMenu {
                            Button("Xoá ảnh", systemImage: "trash", role: .destructive) {
                                withAnimation(.smooth) { _ = note.photos.remove(at: index) }
                            }
                        }
                }
            }
            .padding(.horizontal, 24)
        }
        .scrollIndicators(.hidden)
        .padding(.bottom, 8)
    }

    private var folded: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let chart {
                    if level == .gist {
                        VStack(alignment: .leading, spacing: 10) {
                            ChartStrip(chart: chart, ink: chartInk)
                            Text("\(chart.headline). \(chart.caption())").font(.subheadline).foregroundStyle(chartInk.quiet)
                        }
                        .accessibilityElement(children: .combine)
                        .padding(.bottom, 8)
                    } else {
                        NoteChartView(chart: chart, ink: chartInk)
                            .overlay(alignment: .topTrailing) {
                                Button("Xuất ảnh biểu đồ", systemImage: "photo") {
                                    if pro.isActive { sheet = .chart } else { router.sheet = .pro }
                                }
                                .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(chartInk.quiet)
                                .frame(width: 44, height: 44).contentShape(.rect).offset(x: 12)
                            }
                            .padding(.bottom, 10)
                    }
                }
                if chart == nil && note.points.isEmpty && note.gist.isEmpty {
                    Text("Chưa có gì để gấp. Mở ra và viết vài dòng nhé.").foregroundStyle(ink.opacity(0.65))
                } else if level == .gist {
                    // Câu chỉ lặp lại một dòng của biểu đồ thì thôi.
                    Text((chart?.remaining([note.gist]) ?? [note.gist]).joined()).font(.system(.largeTitle, weight: .semibold)).lineSpacing(4)
                } else {
                    ForEach(Array((chart?.remaining(note.points) ?? note.points).enumerated()), id: \.offset) { _, point in
                        Text(point).font(.system(.title3, weight: .medium)).lineSpacing(3)
                    }
                }
            }
            .id("\(level.rawValue)\(note.foldedFrom)\(note.foldedByAI)")
            .transition(.blurReplace)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.top, 16)
            .textSelection(.enabled)
        }
        .animation(.smooth, value: note.foldedByAI)
    }

    // MARK: Gấp

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if pinchStart == nil { pinchStart = level }
                if pinchStart == .open, value.magnification < 1 {
                    guard prepare() else { return }
                    progress = min((1 - value.magnification) * 1.5, 1)
                } else if pinchStart == .points, value.magnification > 1, let lastPage {
                    if page == nil { page = lastPage; progress = 1 }
                    progress = max(1 - (value.magnification - 1) * 0.9, 0)
                }
            }
            .onEnded { value in
                defer { pinchStart = nil }
                switch pinchStart {
                case .open where page != nil: finish(progress > 0.3 ? .points : .open)
                case .points where value.magnification > 1: finish(value.magnification > 1.25 ? .open : .points)
                case .points where value.magnification < 0.82: go(to: .gist)
                case .gist where value.magnification > 1.2: go(to: .points)
                case .points where page != nil: finish(.points)
                default: break
                }
            }
    }

    private func go(to target: FoldLevel) {
        guard target != level else { return }
        if level == .open {
            guard prepare() else { return }
            finish(target)
        } else if target == .open {
            page = lastPage
            progress = 1
            finish(.open)
        } else {
            // Đầu cú chụm, hai ngón có thể nhích ra làm tờ giấy bung hé; dọn nó trước khi đổi mức.
            page = nil
            progress = 1
            withAnimation(.spring(duration: 0.45, bounce: 0.2)) { level = target }
        }
    }

    /// Chụp trang và gấp nội dung trước khi giấy bắt đầu chuyển động.
    private func prepare() -> Bool {
        guard page == nil else { return true }
        titleFocused = false
        controller.resign()
        guard let image = controller.image() else { return false }
        note.foldLocally()
        readChart()
        page = image
        lastPage = image
        progress = 0
        Task { await Intelligence.fold(note) }
        return true
    }

    private var chartInk: ChartInk { ChartInk(paper: note.paper, colored: chartStyle == .color && pro.isActive) }

    private func readChart() { chart = NoteChart.find(in: note.body, reference: note.updated) }

    private func finish(_ target: FoldLevel) {
        let end = target == .open ? 0.0 : 1.0
        let motion: Animation = reduceMotion ? .linear(duration: 0.15) : .spring(duration: 0.6, bounce: 0.14)
        if target != .open { level = target; knowsSummary = true }
        withAnimation(motion, completionCriteria: .logicallyComplete) {
            progress = end
        } completion: {
            level = target
            page = nil
            if target != .open, ReviewMoment.isDue() { Task { await askForReview() } }
        }
    }

    /// Đợi người dùng đọc xong bản tóm tắt. Đã mở bài ra lại hay đang mở bảng khác thì thôi, không chen ngang.
    private func askForReview() async {
        try? await Task.sleep(for: .seconds(4))
        guard level != .open, sheet == nil, router.sheet == nil, router.path.last == note.id, phase == .active else { return }
        requestReview()
    }

    // MARK: Thanh dưới

    /// Gợi ý một lần, khi bài đủ dài để đáng tóm tắt.
    private var suggestsSummary: Bool {
        !knowsSummary && level == .open && isSettled && !controller.isEditing && !titleFocused && note.body.count > 200
    }

    private var summaryHint: some View {
        HStack(spacing: 0) {
            Button { go(to: .points) } label: {
                Label(Intelligence.problem == nil ? "AI tóm tắt được bài này" : "Thu bài này còn ý chính", systemImage: "sparkles")
                    .font(.subheadline.weight(.medium)).padding(.leading, 16).frame(minHeight: 44).contentShape(.rect)
            }
            .accessibilityIdentifier("goi-y-tom-tat")
            Button("Đóng", systemImage: "xmark") { withAnimation(.smooth) { knowsSummary = true } }
                .labelStyle(.iconOnly).font(.footnote.weight(.semibold)).frame(width: 44, height: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(ink)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    @ViewBuilder private var bar: some View {
        VStack(spacing: 10) {
            if suggestsSummary { summaryHint.transition(.move(edge: .bottom).combined(with: .opacity)) }
            tools
        }
        .animation(.smooth, value: suggestsSummary)
    }

    @ViewBuilder private var tools: some View {
        GlassEffectContainer(spacing: 10) {
            if controller.isEditing {
                HStack(spacing: 0) {
                    tool("Việc cần làm", "checklist") { controller.togglePrefix(NoteText.todo) }
                    tool("Gạch đầu dòng", "list.bullet") { controller.togglePrefix(NoteText.bullet) }
                    tool("Tiêu đề mục", "textformat.size") { controller.togglePrefix(NoteText.heading) }
                    tool("Liên kết", "link") { sheet = .link }
                    tool("Nói", "waveform") { sheet = .speak }
                    tool("Quét thành chữ", "doc.viewfinder") { sheet = .scan }
                    tool("Ẩn bàn phím", "keyboard.chevron.compact.down") { controller.resign() }
                }
                .glassEffect(.regular.interactive(), in: .capsule)
                .glassEffectID("bar", in: space)
            } else {
                HStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ForEach(FoldLevel.allCases) { item in
                            Button { go(to: item) } label: {
                                FoldGlyph(level: item)
                                    .stroke(ink.opacity(item == level ? 1 : 0.45),
                                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                                    .frame(width: 22, height: 15)
                                    .frame(width: 60, height: 48)
                                    .background { if item == level { Capsule().fill(ink.opacity(0.14)).padding(4).matchedGeometryEffect(id: "level", in: space) } }
                                    .contentShape(.rect)
                            }
                            .accessibilityLabel(item.name)
                            .accessibilityAddTraits(item == level ? .isSelected : [])
                        }
                    }
                    .buttonStyle(.plain)
                    .animation(Motion.quick, value: level)
                    .disabled(!isSettled)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .glassEffectID("bar", in: space)

                    if chart != nil, level != .points {
                        Button("Xem biểu đồ", systemImage: "chart.bar.fill") { go(to: .points) }
                            .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 18))
                            .frame(width: 48, height: 48).contentShape(.circle)
                            .disabled(!isSettled)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .glassEffectID("chart", in: space)
                    }

                    Menu {
                        Section("Tóm tắt") {
                            Button("Ý chính", systemImage: "list.bullet") { go(to: .points) }
                            Button("Một câu", systemImage: "text.line.first.and.arrowtriangle.forward") { go(to: .gist) }
                        }
                        // Tư vấn chỉ đọc ghi chú không khoá.
                        if !note.locked { Button("Tư vấn về ghi chú này", systemImage: "sparkles") { sheet = .advise } }
                        ForEach(Rewrite.forNotes) { kind in
                            Button(kind.name, systemImage: kind.symbol) { sheet = .rewrite(kind) }
                        }
                        TranslateMenu { sheet = .rewrite($0) }
                    } label: {
                        Image(systemName: "wand.and.sparkles").font(.system(size: 19)).frame(width: 48, height: 48)
                    }
                    .accessibilityLabel("Nhờ AI sửa")
                    .disabled(note.body.isEmpty)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .glassEffectID("ai", in: space)
                }
            }
        }
        .foregroundStyle(ink)
        .padding(.bottom, 8)
        .animation(.snappy, value: controller.isEditing)
    }

    private func tool(_ name: LocalizedStringKey, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18)).frame(width: 46, height: 48).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    @ViewBuilder private func panel(_ panel: Panel) -> some View {
        switch panel {
        case .speak: SpeakView(insert: insert)
        case .scan: PhotoDesk(insert: insert) { note.photos += $0 }
        case .photo(let index):
            PhotoDesk(insert: insert, open: note.photos.indices.contains(index) ? UIImage(data: note.photos[index]) : nil) { edited in
                if let photo = edited.first, note.photos.indices.contains(index) { note.photos[index] = photo }
            }
        case .draw: DrawView(data: $note.drawing)
        case .file: ImportView(finish: imported)
        case .reminder: ReminderView(note: note)
        case .advise: AskView(focus: note.id)
        case .rewrite(let kind): RewriteView(note: note, kind: kind)
        case .chart: if let chart { ChartExportView(title: note.title, chart: chart, ink: chartInk) }
        case .link:
            LinkPicker(notes: notes.filter { $0.id != note.id && !$0.title.isEmpty }) { controller.insert("[[\($0)]] ") }
        }
    }

    // MARK: Lắc để khoá

    private func lockByShaking() {
        guard !folder.isShowing, sheet == nil, router.sheet == nil, router.path.last == note.id, !note.isBlank, !note.locked || isOpen else { return }
        guard Lock.isAvailable else { needsPasscode = true; return }
        Task {
            if titleFocused || controller.isEditing {
                titleFocused = false
                controller.resign()
                // Chờ bàn phím hạ xuống để gấp trọn cả trang.
                try? await Task.sleep(for: .seconds(0.35))
            }
            guard !folder.isShowing else { return }
            if !reduceMotion {
                let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
                await folder.fold(window?.picture(of: area))
            }
            justLocked = true
            isOpen = false
            Lock.close(note)
            folder.hide()
            UIAccessibility.post(notification: .announcement, argument: String(localized: "Ghi chú đã khoá"))
        }
    }

    private func opened() {
        justLocked = false
        if reduceMotion {
            withAnimation(.smooth) { isOpen = true }
        } else {
            Task { await folder.unfold() }
            isOpen = true
        }
    }

    // MARK: Việc nhỏ

    /// Chữ từ tệp vào bài, rồi trang tự gấp thành ý chính.
    private func imported(_ file: ImportedText) {
        if note.title.isEmpty { note.title = file.title }
        insert(file.text)
        Task {
            try? await Task.sleep(for: .seconds(0.9))
            go(to: .points)
        }
    }

    /// Trang mới đặt sẵn con trỏ vào tiêu đề. SwiftUI có thể bỏ qua lần đặt mà `titleFocused` vẫn là true,
    /// nên hỏi thẳng UIKit xem đã có ô nào nhận chữ chưa; chưa có thì đặt lại, tối đa khoảng mười giây.
    /// Trang bị dựng lại giữa chừng thì việc này dừng, và trang mới làm tiếp.
    private func focusTitle() async {
        Self.log("task wants=\(router.wantsTitle(note.id))")
        guard router.wantsTitle(note.id) else { return }
        var seen = 0
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(450))
            Self.log("vong huy=\(Task.isCancelled) typing=\(Self.isTyping) flag=\(titleFocused) edit=\(controller.isEditing) sheet=\(sheet != nil) rs=\(router.sheet != nil) path=\(router.path.last == note.id) app=\(UIApplication.shared.applicationState.rawValue)")
            if Task.isCancelled { return }
            guard !controller.isEditing, sheet == nil, router.sheet == nil, router.path.last == note.id else { break }
            // Thấy con trỏ hai lần liền mới coi là xong, phòng khi trang sắp bị dựng lại.
            if Self.isTyping {
                seen += 1
                if seen == 2 { break }
                continue
            }
            seen = 0
            if titleFocused {
                titleFocused = false
                try? await Task.sleep(for: .milliseconds(350))
                if Task.isCancelled { return }
                guard !controller.isEditing, sheet == nil, !Self.isTyping else { break }
            }
            titleFocused = true
        }
        router.titleDone(note.id)
    }

    static func log(_ text: String) {
        guard let path = UserDefaults.standard.string(forKey: "testLog") else { return }
        let old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        try? (old + "\(Int(Date.now.timeIntervalSince1970 * 10) % 100000) " + text + " | ").write(toFile: path, atomically: true, encoding: .utf8)
    }

    private static var isTyping: Bool {
        func search(_ view: UIView) -> Bool { (view.isFirstResponder && view is UITextInput) || view.subviews.contains(where: search) }
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        return window.map(search) ?? false
    }

    private func start() {
        Self.log("start")
        // Lắc máy vốn là hoàn tác của iOS; ở đây lắc để khoá, hoàn tác vẫn còn cử chỉ vuốt ba ngón.
        UIApplication.shared.applicationSupportsShakeToEdit = !shakeLocks
        let tags = note.locked ? [] : NoteText.tags(in: note.body)
        SharedStore.shared.learn { $0.opened(note: note.id, tags: tags) }
        original = note.fingerprint
        switch router.takeCapture(for: note.id) {
        case .speak: sheet = .speak
        case .scan: sheet = .scan
        case .draw: sheet = .draw
        case .file: sheet = .file
        case .write, nil: break
        }
    }

    private func close() {
        Self.log("close")
        if !router.path.contains(note.id) { router.titleDone(note.id) }
        UIApplication.shared.applicationSupportsShakeToEdit = true
        if note.fingerprint != original { SharedStore.shared.learn { $0.worked() } }
        // Khi mở một liên kết, trang này vẫn nằm trong đường dẫn.
        guard !router.path.contains(note.id), note.trashedAt == nil else { return }
        if note.isBlank {
            Library.context.delete(note)
        } else {
            note.foldLocally()
            Task {
                await Intelligence.fold(note)
                Library.sync()
            }
        }
        Library.sync()
    }

    private func insert(_ text: String) {
        note.body += note.body.isEmpty || note.body.hasSuffix("\n") ? text : "\n" + text
    }

    private func follow(_ title: String) {
        if let target = notes.first(where: { NoteText.plain($0.title) == NoteText.plain(title) }) {
            if target.id != note.id { router.path.append(target.id) }
        } else {
            router.create(title: title, linked: true)
        }
    }
}

// MARK: - Khoá

enum Lock {
    static let shakeKey = "shakeLocks"

    #if DEBUG
    /// Máy ảo không có mật mã, nên bài thử tự động bỏ qua bước xác thực. Không có trong bản phát hành.
    private static var isTest: Bool { UserDefaults.standard.bool(forKey: "testUnlocks") }
    #else
    private static let isTest = false
    #endif

    static var isAvailable: Bool { isTest || LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    @MainActor
    static func close(_ note: Note) {
        note.locked = true
        // Lời nhắc đặt từ trước còn mang nội dung, nên đặt lại để không lộ ra màn hình khoá.
        if let date = note.reminder, date > .now { Task { await Reminder.set(note, at: date) } }
        Library.sync()
    }

    @MainActor
    static func unlock(_ reason: String = String(localized: "Mở ghi chú đã khoá")) async -> Bool {
        guard isAvailable else { return false }
        if isTest { return true }
        return (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

private struct LockedView: View {
    var note: Note
    var size: CGSize
    var asks: Bool
    var opened: () -> Void

    var body: some View {
        ZStack {
            // Đúng chỗ và đúng cỡ lá thư vừa gấp xong, nên hai màn liền nhau.
            LetterFold(progress: 4, size: size, paper: note.paper)
            caption.offset(y: size.height * LetterFold.lifted / 6 + 92)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { if asks { await unlock() } }
    }

    private var caption: some View {
        VStack(spacing: 18) {
            Text(note.title.isEmpty ? String(localized: "Ghi chú đã khoá") : note.title).font(.title2.bold()).multilineTextAlignment(.center)
            Button("Mở khoá") { Task { await unlock() } }.buttonStyle(.glass).controlSize(.large)
        }
        .foregroundStyle(note.paper.ink)
        .padding(.horizontal, 40)
    }

    private func unlock() async { if await Lock.unlock() { opened() } }
}

// MARK: - Nhắc

enum Reminder {
    static func cancel(_ note: Note) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [note.id.uuidString])
        note.reminder = nil
    }

    /// false khi người dùng chưa cho phép thông báo.
    @MainActor
    static func set(_ note: Note, at date: Date) async -> Bool {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return false }
        let content = UNMutableNotificationContent()
        // Ghi chú khoá thì không để lộ nội dung ra màn hình chính.
        content.title = note.locked ? AppInfo.name : note.snapshot.displayTitle
        content.body = note.locked ? String(localized: "Bạn có một lời nhắc.") : note.gist
        content.sound = .default
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        guard (try? await center.add(UNNotificationRequest(identifier: note.id.uuidString, content: content, trigger: trigger))) != nil
        else { return false }
        note.reminder = date
        return true
    }
}

private struct ReminderView: View {
    var note: Note
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date.now.addingTimeInterval(3_600)
    @State private var denied = false

    var body: some View {
        NavigationStack {
            VStack {
                DatePicker("Thời điểm", selection: $date, in: Date.now...).datePickerStyle(.graphical).labelsHidden()
                if denied {
                    Text("Cho phép thông báo trong Cài đặt để nhận lời nhắc.").foregroundStyle(.secondary)
                }
                if note.reminder != nil {
                    Button("Bỏ lời nhắc", role: .destructive) { Reminder.cancel(note); dismiss() }.frame(minHeight: 44)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .navigationTitle("Nhắc tôi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Đặt nhắc", systemImage: "checkmark") {
                        Task { if await Reminder.set(note, at: date) { dismiss() } else { withAnimation { denied = true } } }
                    }
                }
            }
        }
        .presentationDetents([.large])
        .onAppear { if let old = note.reminder, old > .now { date = old } }
    }
}

// MARK: - Liên kết

private struct LinkPicker: View {
    var notes: [Note]
    var pick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List(notes.filter { search.isEmpty || NoteText.plain($0.title).contains(NoteText.plain(search)) }) { note in
                Button(note.title) { pick(note.title); dismiss() }.foregroundStyle(.primary)
            }
            .overlay {
                if notes.isEmpty {
                    ContentUnavailableView("Chưa có ghi chú khác", systemImage: "link", description: Text("Cần một ghi chú có tiêu đề để liên kết tới."))
                }
            }
            .searchable(text: $search, prompt: "Tìm ghi chú")
            .navigationTitle("Liên kết tới")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Nhờ AI sửa

private struct RewriteView: View {
    var note: Note
    var kind: Rewrite
    @Environment(\.dismiss) private var dismiss
    @State private var result = ""
    @State private var problem: String?
    @State private var isDone = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(problem ?? (result.isEmpty ? String(localized: "Đang viết") : result))
                    .foregroundStyle(result.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(24)
                    .contentTransition(.opacity)
                    .animation(.smooth, value: result)
            }
            .navigationTitle(kind.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Bỏ", systemImage: "xmark") { dismiss() } }
                if isDone {
                    ToolbarItemGroup(placement: .confirmationAction) {
                        if !kind.appends { Button("Chèn xuống dưới", systemImage: "text.append") { append() } }
                        Button(kind.appends ? "Thêm vào bài" : "Thay cả bài", systemImage: "checkmark") {
                            if kind.appends { append() } else { note.body = result; dismiss() }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            if let reason = Intelligence.problem { problem = reason; return }
            do {
                for try await part in Intelligence.rewrite(note.body, as: kind) { result = part.content }
                isDone = !result.isEmpty
            } catch {
                problem = Intelligence.message(for: error)
                result = ""
            }
        }
    }

    private func append() {
        note.body += "\n" + result
        dismiss()
    }
}
