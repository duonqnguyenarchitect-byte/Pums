import SwiftData
import SwiftUI

struct LibraryView: View {
    @Environment(Router.self) private var router
    @Environment(Pro.self) private var pro
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(filter: #Predicate<Note> { $0.trashedAt == nil }, sort: \Note.updated, order: .reverse) private var notes: [Note]
    @AppStorage("libraryFold") private var levelRaw = 0
    @State private var search = ""
    @State private var tag: String?
    @State private var limit = 60
    @State private var profile = SharedStore.shared.profile()

    private var level: FoldLevel { FoldLevel(rawValue: levelRaw) ?? .open }

    private var shown: [Note] {
        let query = search.trimmingCharacters(in: .whitespaces)
        let found = notes.filter { note in
            if let tag, !NoteText.tags(in: note.body).contains(tag) { return false }
            guard !query.isEmpty else { return true }
            return NoteText.plain(note.title + " " + (note.locked ? "" : note.body)).contains(NoteText.plain(query))
        }
        return found.filter(\.pinned) + found.filter { !$0.pinned }
    }

    private var tags: [String] {
        let all = notes.filter { !$0.locked }.flatMap { NoteText.tags(in: $0.body) }
        return Dictionary(grouping: all, by: \.self).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)
    }

    /// Màn hình thấp như iPhone SE: thu gọn trang trống để thanh tìm kiếm không che các nút.
    @State private var isShort = false
    @Environment(\.horizontalSizeClass) private var width
    /// iPad dựng đứng mặc định giấu cột bên, mở app ra chỉ thấy trang trống; nên luôn bắt đầu với thư viện.
    @State private var columns = NavigationSplitViewVisibility.all
    /// iPad và iPhone Duo dựng đứng không đủ chỗ cho hai cột: thư viện đè lên trang viết, nên mở ghi chú thì cất nó đi.
    @State private var isTight = false

    /// Màn hình rộng (iPhone Duo lúc mở, iPad) thì thư viện và trang viết nằm cạnh nhau; màn hẹp thì hệ thống tự xếp chồng.
    /// Cùng một khung cho cả hai, nên gập hay mở máy giữa chừng không mất trang đang viết.
    private var column: Binding<NavigationSplitViewColumn> {
        Binding { router.path.isEmpty ? .sidebar : .detail } set: { if $0 == .sidebar { router.path = [] } }
    }

    /// Các ghi chú mở tiếp qua liên kết, chồng lên ghi chú chọn từ thư viện.
    private var linked: Binding<[UUID]> {
        Binding { Array(router.path.dropFirst()) } set: { router.path = Array(router.path.prefix(1)) + $0 }
    }

    var body: some View {
        @Bindable var router = router
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: column) {
            ScrollView {
                VStack(spacing: 14) {
                    if !tags.isEmpty { tagRow }
                    if notes.isEmpty {
                        empty
                    } else if shown.isEmpty {
                        ContentUnavailableView("Không thấy ghi chú nào", systemImage: "magnifyingglass",
                                               description: Text("Thử từ khác, hoặc hỏi AI bằng một câu.")).padding(.top, 80)
                    } else {
                        sheets
                    }
                }
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: Bool.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom < 700 } action: { isShort = $0 }
            .background(.back)
            .modifier(PinchToFold { scale in
                if scale < 0.82 { set(level.folded) }
                if scale > 1.2 { set(level.unfolded) }
            })
            .sensoryFeedback(.impact(weight: .medium), trigger: levelRaw)
            .navigationTitle(AppInfo.name)
            .searchable(text: $search, prompt: "Tìm ghi chú")
            .toolbar { toolbar }
            // Màn dựng đứng chưa mở ghi chú nào thì thư viện chiếm hết chỗ.
            .navigationSplitViewColumnWidth(min: 320, ideal: isTight && router.path.isEmpty ? 900 : 380)
        } detail: {
            NavigationStack(path: linked) {
                Group {
                    if let id = router.path.first { editor(id) } else { nothingOpen }
                }
                .navigationDestination(for: UUID.self) { editor($0) }
            }
        }
        .navigationSplitViewStyle(.balanced)
        // Cộng lề an toàn, vì iPhone Duo lúc mở dành một dải bên phải cho thanh nút.
        .onGeometryChange(for: Bool.self) { $0.size.width + $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing < 900 } action: { isTight = $0; arrange() }
        .onChange(of: router.path.first) { withAnimation(.smooth) { arrange() } }
        .sheet(item: $router.sheet) { sheet in
            Group {
                switch sheet {
                case .ai(let start): AskView(start: start)
                case .settings: SettingsView()
                case .studio: WidgetStudioView()
                case .pro: ProView()
                }
            }
            .presentationBackground(.back)
        }
        .onChange(of: router.sheet) { profile = SharedStore.shared.profile() }
        #if DEBUG
        .task { if notes.isEmpty, ProcessInfo.processInfo.arguments.contains("-samples") { Library.addSamples() } }
        #endif
    }

    private func arrange() { columns = isTight && !router.path.isEmpty ? .detailOnly : .all }

    @ViewBuilder private func editor(_ id: UUID) -> some View {
        if let note = notes.first(where: { $0.id == id }) {
            // Không dùng chuyển cảnh .zoom: nó giành cử chỉ chụm hai ngón để đóng trang, đè lên thao tác gấp giấy.
            EditorView(note: note).id(id)
        }
    }

    /// Nửa bên phải khi chưa mở ghi chú nào. Màn hẹp không bao giờ hiện trang này.
    private var nothingOpen: some View {
        VStack(spacing: 18) {
            FoldGlyph(closed: 0)
                .stroke(.fore.opacity(0.35), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: 72, height: 56)
            if !notes.isEmpty, !isTight || columns == .detailOnly { Text("Chọn một ghi chú để đọc").foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.back)
    }

    // MARK: Các tờ giấy

    private var sheets: some View {
        VStack(spacing: 16) {
            Masonry(minimum: level == .open ? 160 : 320, spacing: level == .gist ? 6 : 10) {
                ForEach(Array(shown.prefix(limit).enumerated()), id: \.element.id) { index, note in
                    Button {
                        // Chạm lại ghi chú đang mở thì chỉ cất thư viện đi, nếu nó đang đè lên trang viết.
                        if router.path == [note.id] { withAnimation(.smooth) { arrange() } } else { router.path = [note.id] }
                    } label: { NoteCard(note: note, level: level) }
                        .buttonStyle(SheetPress())
                        .contextMenu { NoteActions(note: note) }
                        .overlay {
                            if width == .regular, router.path.first == note.id {
                                SheetShape(ear: note.pinned ? 26 : 0).stroke(.fore.opacity(0.7), lineWidth: 2)
                            }
                        }
                        .accessibilityAddTraits(width == .regular && router.path.first == note.id ? .isSelected : [])
                        // Chụm tay tới đâu, giấy ép xuống tới đó.
                        .modifier(Squash())
                        .arrive(index)
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            if shown.count > limit {
                Button("Hiện thêm") { limit += 60 }.buttonStyle(.glass)
            }
        }
        .padding(.horizontal, 14)
        .animation(Motion.fold, value: levelRaw)
        .animation(.smooth, value: shown.map(\.id))
    }

    private func set(_ new: FoldLevel) {
        withAnimation(reduceMotion ? .smooth(duration: 0.2) : Motion.fold) { levelRaw = new.rawValue }
    }

    private var tagRow: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { name in
                    Button("#" + name) { withAnimation(.smooth) { tag = tag == name ? nil : name } }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(tag == name ? .back : .fore)
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .background(tag == name ? AnyShapeStyle(.fore) : AnyShapeStyle(.card), in: .capsule)
                        .contentShape(.capsule)
                        .accessibilityAddTraits(tag == name ? .isSelected : [])
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
        }
        .scrollIndicators(.hidden)
    }

    private var empty: some View {
        VStack(spacing: isShort ? 10 : 14) {
            FoldGlyph(closed: 0)
                .stroke(.fore, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                .frame(width: isShort ? 54 : 72, height: isShort ? 42 : 56)
                .padding(.bottom, isShort ? 4 : 14)
            Text("Chưa có ghi chú nào").font(.title2.bold())
            Text("Viết điều đầu tiên bạn đang nghĩ. Khi bài dài ra, chụm hai ngón để gấp lại.")
                .foregroundStyle(.fore.opacity(0.6)).multilineTextAlignment(.center)
            Button("Viết ghi chú") { router.create() }
                .buttonStyle(.glassProminent).foregroundStyle(.back).controlSize(.large).padding(.top, isShort ? 0 : 8)
            ForEach(profile.topics.prefix(3)) { topic in
                Button(topic.templateTitle) { router.create(topic) }.buttonStyle(.glass).controlSize(.large)
            }
            Button("Xem vài ghi chú mẫu") { withAnimation(.smooth) { Library.addSamples() } }
                .buttonStyle(.plain).foregroundStyle(.fore.opacity(0.6)).frame(minHeight: 44)
        }
        .padding(.horizontal, 40).padding(.top, isShort ? (profile.topics.isEmpty ? 40 : 0) : 110)
    }

    // MARK: Thanh công cụ

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { set(level.next) } label: {
                FoldGlyph(level: level)
                    .stroke(.fore, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .frame(width: 20, height: 14)
            }
            .accessibilityLabel("Gấp tất cả, đang ở mức \(level.name)")
            Button("Cài đặt", systemImage: "ellipsis") { router.sheet = .settings }
        }
        .onSideBar()
        ToolbarItem(placement: .bottomBar) {
            // Chạm để mở như thường, nhấn giữ để vào thẳng một phần.
            Menu {
                Button("Hỏi về ghi chú", systemImage: "questionmark.bubble") { router.sheet = .ai(.ask) }
                Button("Hỏi bằng giọng nói", systemImage: "mic") { router.sheet = .ai(.voice) }
                Button(pro.isActive ? "Đọc sâu" : "Đọc sâu (Pro)", systemImage: "text.magnifyingglass") { router.sheet = pro.isActive ? .ai(.deep) : .pro }
                Button("Tư vấn", systemImage: "text.bubble") { router.sheet = .ask }
                Section {
                    Button("Lập kế hoạch hôm nay", systemImage: "sun.max") { router.sheet = .ai(.plan(.today)) }
                    Button("Lập kế hoạch tuần này", systemImage: "calendar") { router.sheet = .ai(.plan(.week)) }
                }
            } label: {
                Label("Tư vấn", systemImage: "sparkles")
            } primaryAction: {
                router.sheet = .ask
            }
        }
        ToolbarSpacer(.fixed, placement: .bottomBar)
        DefaultToolbarItem(kind: .search, placement: .bottomBar)
        ToolbarSpacer(.fixed, placement: .bottomBar)
        ToolbarItem(placement: .bottomBar) {
            Menu {
                ForEach(CaptureMode.allCases.reversed()) { mode in
                    Button(mode.name, systemImage: mode.symbol) { router.create(mode) }
                }
                if !profile.topics.isEmpty {
                    Section { ForEach(profile.topics) { topic in Button(topic.templateTitle, systemImage: "doc.text") { router.create(topic) } } }
                }
            } label: {
                Label("Ghi chú mới", systemImage: "plus")
            } primaryAction: {
                router.create(CaptureMode(rawValue: profile.capture) ?? .write)
            }
        }
    }
}

private extension ToolbarContent {
    /// Trên iPhone Duo, thanh nút nằm dọc bên cạnh. Nút có hình tự vẽ phải xin vào cột đó, nếu không sẽ đứng lẻ ở trên.
    @ToolbarContentBuilder func onSideBar() -> some ToolbarContent {
        #if compiler(>=6.4.4)
        if #available(iOS 27.1, *) { axisBehavior(.verticalPreferred) } else { self }
        #else
        self
        #endif
    }
}

// MARK: - Thẻ

struct NoteCard: View {
    var note: Note
    var level: FoldLevel

    var body: some View {
        let snapshot = note.snapshot
        Group {
            if note.locked {
                HStack {
                    Text(note.title.isEmpty ? String(localized: "Ghi chú đã khoá") : note.title).font(.system(size: 17, weight: .semibold)).lineLimit(2)
                    Spacer()
                    Image(systemName: "lock.fill")
                }
                .foregroundStyle(note.paper.ink)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if level == .open, let data = note.drawing {
                        DrawingPreview(data: data, dark: note.paper.scheme == .dark).frame(maxHeight: 140)
                    }
                    if level == .open, let data = note.photos.first {
                        PhotoThumb(data: data).frame(maxHeight: 160)
                    }
                    FoldedContent(note: snapshot, level: level)
                }
            }
        }
        .padding(.trailing, note.pinned ? 14 : 0)
        .padding(level == .gist ? 14 : 16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background { SheetBackground(paper: note.paper, pinned: note.pinned) }
        .contentShape(.contextMenuPreview, SheetShape(ear: note.pinned ? 26 : 0))
    }
}

struct DrawingPreview: View {
    var data: Data
    var dark: Bool
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
        }
        .task(id: "\(NoteText.fingerprint(data.base64EncodedString()))\(dark)") { image = DrawView.image(data, dark: dark) }
        .accessibilityLabel("Hình vẽ")
    }
}

struct SheetPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.4), value: configuration.isPressed)
    }
}

/// Các thao tác dùng chung cho thẻ và trang viết.
struct NoteActions: View {
    @Environment(Router.self) private var router
    @Environment(Pro.self) private var pro
    var note: Note

    var body: some View {
        Button(note.pinned ? "Bỏ ghim" : "Ghim", systemImage: note.pinned ? "pin.slash" : "pin") {
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { note.pinned.toggle() }
            Library.sync()
        }
        Menu("Giấy", systemImage: "swatchpalette") {
            Picker("Giấy", selection: Binding(get: { note.paper }, set: { choose($0) })) {
                ForEach(Paper.allCases) { paper in
                    Text(paper.isPro && !pro.isActive ? "\(paper.name) (Pro)" : paper.name).tag(paper)
                }
            }
        }
        Button(note.locked ? "Bỏ khoá" : "Khoá", systemImage: note.locked ? "lock.open" : "lock") {
            Task {
                // Bỏ khoá phải xác thực, nếu không ai cầm máy cũng mở được.
                if note.locked {
                    guard await Lock.unlock() else { return }
                    withAnimation(.smooth) { note.locked = false }
                    Library.sync()
                } else {
                    withAnimation(.smooth) { Lock.close(note) }
                }
            }
        }
        // Máy chưa đặt mật mã thì khoá xong không mở lại được.
        .disabled(!note.locked && !Lock.isAvailable)
        Divider()
        Button("Xoá", systemImage: "trash", role: .destructive) {
            router.path.removeAll { $0 == note.id }
            withAnimation(.smooth) { note.trashedAt = .now }
            Reminder.cancel(note)
            Library.sync()
        }
    }

    private func choose(_ paper: Paper) {
        guard !paper.isPro || pro.isActive else { router.sheet = .pro; return }
        withAnimation(.smooth) { note.paper = paper }
        Library.sync()
    }
}

/// Xếp thẻ so le: thẻ kế tiếp vào cột đang ngắn nhất. Đổi số cột thì thẻ trượt tới chỗ mới.
struct Masonry: Layout {
    var minimum: CGFloat
    var spacing: CGFloat

    /// Đo mỗi thẻ một lần cho mỗi bề rộng; hệ thống tự xoá khi thẻ thay đổi.
    struct Cache { var width: CGFloat = -1; var frames: [CGRect] = [] }
    func makeCache(subviews: Subviews) -> Cache { Cache() }
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = Cache() }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.width ?? 360
        return CGSize(width: width, height: measured(width, subviews, &cache).map(\.maxY).max() ?? 0)
    }

    private func measured(_ width: CGFloat, _ subviews: Subviews, _ cache: inout Cache) -> [CGRect] {
        if cache.width != width || cache.frames.count != subviews.count { cache = Cache(width: width, frames: frames(width, subviews)) }
        return cache.frames
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        for (view, frame) in zip(subviews, measured(bounds.width, subviews, &cache)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let count = max(1, Int((width + spacing) / (minimum + spacing)))
        let column = (width - spacing * CGFloat(count - 1)) / CGFloat(count)
        var heights = [CGFloat](repeating: 0, count: count)
        return subviews.map { view in
            let index = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            let height = view.sizeThatFits(ProposedViewSize(width: column, height: nil)).height
            defer { heights[index] += height + spacing }
            return CGRect(x: CGFloat(index) * (column + spacing), y: heights[index], width: column, height: height)
        }
    }
}
