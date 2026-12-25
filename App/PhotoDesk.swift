import CoreImage.CIFilterBuiltins
import PencilKit
import PhotosUI
import SwiftUI
import Vision
import VisionKit

// MARK: - Dữ liệu một trang ảnh

struct TextMark: Identifiable, Equatable {
    var id = UUID()
    var text = ""
    /// Vị trí và cỡ chữ tính theo tỉ lệ bề ngang ảnh, nên không lệch khi đổi kích thước.
    var center = CGPoint(x: 0.5, y: 0.5)
    var size = 0.06
    var color = Color.white
    var hasPlate = true

    var plate: Color { color == .black ? .white : .black }
}

struct ReadLine: Identifiable, Equatable, Sendable {
    var id: Int
    var text: String
    /// Khung chữ theo tỉ lệ ảnh, gốc ở góc trên bên trái.
    var box: CGRect
}

struct PhotoPage: Identifiable {
    enum Look: CaseIterable { case original, scan, mono }

    let id = UUID()
    var source: UIImage
    var look = Look.original
    /// Nét bút theo hệ toạ độ ảnh rộng 1000 điểm.
    var strokes = PKDrawing()
    var marks: [TextMark] = []

    static let unit: CGFloat = 1000
    var aspect: CGFloat { source.size.height / max(source.size.width, 1) }
    var isMarked: Bool { !strokes.strokes.isEmpty || !marks.isEmpty }

    init(_ image: UIImage) { source = image.upright(limit: 2600) }

    /// Ảnh cuối cùng, gồm bộ lọc, nét bút và chữ.
    @MainActor
    func flattened(look: Look? = nil) -> UIImage {
        let base = source.filtered(look ?? self.look)
        guard isMarked else { return base }
        let size = base.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            base.draw(in: CGRect(origin: .zero, size: size))
            if !strokes.strokes.isEmpty {
                strokes.image(in: CGRect(x: 0, y: 0, width: Self.unit, height: Self.unit * aspect), scale: size.width / Self.unit, style: .light)
                    .draw(in: CGRect(origin: .zero, size: size))
            }
            for mark in marks where !mark.text.isEmpty {
                let renderer = ImageRenderer(content: MarkLabel(mark: mark, width: size.width))
                renderer.scale = 1
                guard let label = renderer.uiImage else { continue }
                label.draw(at: CGPoint(x: mark.center.x * size.width - label.size.width / 2, y: mark.center.y * size.height - label.size.height / 2))
            }
        }
    }
}

struct MarkLabel: View {
    var mark: TextMark
    var width: CGFloat

    var body: some View {
        let size = mark.size * width
        Text(mark.text.isEmpty ? String(localized: "Chữ") : mark.text)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(mark.color)
            .multilineTextAlignment(.center)
            .padding(.horizontal, size * 0.4).padding(.vertical, size * 0.18)
            .background { if mark.hasPlate { RoundedRectangle(cornerRadius: size * 0.5).fill(mark.plate) } }
            .fixedSize()
    }
}

extension UIImage {
    private static let context = CIContext()

    /// Dựng thẳng theo hướng chụp và giới hạn cỡ để thao tác mượt.
    func upright(limit: CGFloat) -> UIImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let ratio = min(1, limit / max(pixels.width, pixels.height, 1))
        let target = CGSize(width: (pixels.width * ratio).rounded(), height: (pixels.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }

    func rotated() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: size.height, height: size.width), format: format).image { context in
            context.cgContext.translateBy(x: size.height, y: 0)
            context.cgContext.rotate(by: .pi / 2)
            draw(at: .zero)
        }
    }

    func filtered(_ look: PhotoPage.Look) -> UIImage {
        guard look != .original, let input = CIImage(image: self) else { return self }
        let output: CIImage?
        switch look {
        case .original: output = input
        case .scan:
            let filter = CIFilter.documentEnhancer()
            filter.inputImage = input
            filter.amount = 1.5
            output = filter.outputImage
        case .mono:
            let filter = CIFilter.colorControls()
            filter.inputImage = input
            filter.saturation = 0
            filter.contrast = 1.5
            filter.brightness = 0.08
            output = filter.outputImage
        }
        return rendered(output, extent: input.extent)
    }

    /// Nắn bốn góc (theo tỉ lệ, gốc trên trái) thành hình chữ nhật.
    func straightened(_ corners: [CGPoint]) -> UIImage {
        guard corners.count == 4, let input = CIImage(image: self) else { return self }
        let points = corners.map { CGPoint(x: $0.x * input.extent.width, y: (1 - $0.y) * input.extent.height) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = input
        (filter.topLeft, filter.topRight, filter.bottomRight, filter.bottomLeft) = (points[0], points[1], points[2], points[3])
        return rendered(filter.outputImage, extent: filter.outputImage?.extent ?? input.extent)
    }

    private func rendered(_ output: CIImage?, extent: CGRect) -> UIImage {
        guard let output, let image = Self.context.createCGImage(output, from: extent) else { return self }
        return UIImage(cgImage: image)
    }
}

/// Đọc ảnh ngay trên máy bằng Vision. Ảnh không rời khỏi điện thoại.
enum PhotoReader {
    /// Vision dùng mã "vi-VT" cho tiếng Việt.
    private static let languages = ["vi-VT", "en-US", "ko-KR", "ja-JP", "zh-Hans", "es-ES", "th-TH"]

    static func lines(in image: UIImage) async -> [ReadLine] {
        guard let cgImage = image.cgImage else { return [] }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let current = AppLanguage.current.rawValue
        // Ngôn ngữ của app đứng đầu để được ưu tiên khi chữ khó đọc.
        request.recognitionLanguages = (languages.filter { $0.hasPrefix(current) } + languages.filter { !$0.hasPrefix(current) })
            .map { Locale.Language(identifier: $0) }
        let found = (try? await request.perform(on: cgImage)) ?? []
        return found.enumerated().compactMap { index, item in
            guard let best = item.topCandidates(1).first else { return nil }
            let box = item.boundingBox.cgRect
            return ReadLine(id: index, text: best.string, box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
        }
    }

    /// Tìm bốn góc tờ giấy.
    static func corners(in image: UIImage) async -> [CGPoint]? {
        guard let cgImage = image.cgImage,
              let found = try? await DetectDocumentSegmentationRequest().perform(on: cgImage), found.confidence > 0.6 else { return nil }
        return [found.topLeft, found.topRight, found.bottomRight, found.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
    }

    /// Ghép dòng thành đoạn: khoảng trống lớn thì ngắt đoạn, dòng ngắn hoặc có dấu đầu dòng thì xuống dòng.
    static func text(from lines: [ReadLine]) -> String {
        var result = ""
        for (index, line) in lines.enumerated() {
            let isItem = ["-", "•", "*"].contains(where: line.text.hasPrefix) || line.text.first?.isNumber == true
            let clean = line.text.hasPrefix("- ") ? NoteText.bullet + line.text.dropFirst(2) : line.text
            if index > 0 {
                let last = lines[index - 1].box
                let gap = line.box.minY - last.maxY
                result += gap > line.box.height * 0.9 ? "\n\n" : (isItem || last.width < 0.6 ? "\n" : " ")
            }
            result += clean
        }
        return result
    }
}

// MARK: - Bàn ảnh

/// Chụp hoặc chọn ảnh, rồi cắt, xoay, làm nét, viết, vẽ và lấy chữ ra.
struct PhotoDesk: View {
    var insert: (String) -> Void
    var open: UIImage?
    /// Nhận ảnh đã hoàn thiện (JPEG) để giữ trong ghi chú.
    var keep: ([Data]) -> Void

    enum Mode: CaseIterable, Identifiable {
        case select, crop, draw, type
        var id: Self { self }
        var name: LocalizedStringKey {
            switch self {
            case .select: "Chọn chữ"
            case .crop: "Cắt"
            case .draw: "Bút"
            case .type: "Thêm chữ"
            }
        }
        var symbol: String {
            switch self {
            case .select: "text.viewfinder"
            case .crop: "crop"
            case .draw: "pencil.tip.crop.circle"
            case .type: "character.textbox"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var pages: [PhotoPage] = []
    @State private var index = 0
    @State private var history: [[PhotoPage]] = []
    @State private var revision = 0
    @State private var mode = Mode.select
    @State private var preview: UIImage?
    @State private var lines: [ReadLine] = []
    @State private var selected: Set<Int> = []
    @State private var isReading = false
    @State private var corners: [CGPoint] = []
    @State private var pen = PenChoice(color: PenChoice.colors[2])
    @State private var activeMark: UUID?
    @State private var showsCamera = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var taken: TakenText?
    @Namespace private var space

    struct TakenText: Identifiable { let id = UUID(); var text: String }

    init(insert: @escaping (String) -> Void, open: UIImage? = nil, keep: @escaping ([Data]) -> Void) {
        self.insert = insert
        self.open = open
        self.keep = keep
    }

    private var page: PhotoPage? { pages.indices.contains(index) ? pages[index] : nil }

    var body: some View {
        NavigationStack {
            Group {
                if let page { desk(page) } else { chooser }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled(!history.isEmpty)
        // Bàn ảnh luôn đen, để nhìn màu ảnh cho đúng.
        .tint(.white)
        .preferredColorScheme(.dark)
        #if DEBUG
        // Bảng chọn ảnh của hệ thống hay treo trên iPhone ảo, nên bài thử đưa ảnh vào thẳng.
        .task {
            if pages.isEmpty, let path = UserDefaults.standard.string(forKey: "testPhoto"), let image = UIImage(contentsOfFile: path) { load([image]) }
        }
        #endif
        .fullScreenCover(isPresented: $showsCamera) {
            DocumentCamera { found in
                showsCamera = false
                load(found)
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task {
                var found: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { found.append(image) }
                }
                picked = []
                load(found)
            }
        }
        .sheet(item: $taken) { taken in
            TakenTextView(text: taken.text) { insert($0); dismiss() }
        }
        .task {
            if let open { load([open]) } else if VNDocumentCameraViewController.isSupported { showsCamera = true }
        }
    }

    static let radius: CGFloat = 24

    // MARK: Chọn ảnh

    private var chooser: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.viewfinder").font(.system(size: 64, weight: .light)).padding(.bottom, 16)
            if VNDocumentCameraViewController.isSupported {
                Button("Chụp giấy tờ", systemImage: "camera") { showsCamera = true }
                    .buttonStyle(.glassProminent).foregroundStyle(.black)
            }
            PhotosPicker("Chọn từ Ảnh", selection: $picked, maxSelectionCount: 10, matching: .images).buttonStyle(.glass)
        }
        .controlSize(.extraLarge)
    }

    private func load(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        pages = images.map(PhotoPage.init)
        index = 0
        history = []
        refresh()
    }

    // MARK: Mặt bàn

    private func desk(_ page: PhotoPage) -> some View {
        VStack(spacing: 12) {
            GeometryReader { area in
                let width = min(area.size.width - 32, (area.size.height - 8) / page.aspect)
                let size = CGSize(width: max(width, 1), height: max(width, 1) * page.aspect)
                ZStack {
                    if let preview {
                        Image(uiImage: preview).resizable()
                    }
                    if isReading { ReadingLine() }
                    layers(page, size)
                }
                .frame(width: size.width, height: size.height)
                .clipShape(.rect(cornerRadius: Self.radius))
                .overlay { if mode == .crop { CropFrame(corners: $corners) } }
                .position(x: area.size.width / 2, y: area.size.height / 2)
                .animation(.spring(duration: 0.45, bounce: 0.15), value: page.aspect)
            }
            controls(page)
        }
        .padding(.bottom, 8)
        .animation(.smooth(duration: 0.3), value: mode)
    }

    @ViewBuilder private func layers(_ page: PhotoPage, _ size: CGSize) -> some View {
        let scale = size.width / PhotoPage.unit
        if mode == .draw {
            PenCanvas(initial: page.strokes.transformed(using: .init(scaleX: scale, y: scale)), choice: pen, style: .light) { drawing in
                change(rereads: false) { $0.strokes = drawing.transformed(using: .init(scaleX: 1 / scale, y: 1 / scale)) }
            }
            .id("\(page.id)\(revision)\(size.width)")
        } else if !page.strokes.strokes.isEmpty {
            Image(uiImage: page.strokes.image(in: CGRect(x: 0, y: 0, width: PhotoPage.unit, height: PhotoPage.unit * page.aspect), scale: 2, style: .light))
                .resizable().allowsHitTesting(false)
        }
        if mode == .select { SelectionLayer(lines: lines, selected: $selected) }
        if mode == .type {
            Color.clear.contentShape(.rect).onTapGesture { point in
                let mark = TextMark(center: CGPoint(x: point.x / size.width, y: point.y / size.height))
                change(rereads: false) { $0.marks.append(mark) }
                activeMark = mark.id
            }
        }
        ForEach(page.marks) { mark in
            MarkHandle(mark: mark, canvas: size, isActive: mode == .type && activeMark == mark.id) { activeMark = mark.id } changed: { new in
                change(rereads: false) { page in
                    if let i = page.marks.firstIndex(where: { $0.id == new.id }) { page.marks[i] = new }
                }
            }
            .allowsHitTesting(mode == .type)
        }
    }

    // MARK: Điều khiển

    @ViewBuilder private func controls(_ page: PhotoPage) -> some View {
        VStack(spacing: 12) {
            switch mode {
            case .select:
                Button(selected.isEmpty ? "Lấy tất cả chữ" : "Lấy chữ đã chọn") {
                    let used = selected.isEmpty ? lines : lines.filter { selected.contains($0.id) }
                    taken = TakenText(text: PhotoReader.text(from: used))
                }
                .buttonStyle(.glassProminent).foregroundStyle(.black).controlSize(.large)
                .disabled(lines.isEmpty)
                .overlay(alignment: .top) {
                    if lines.isEmpty && !isReading {
                        Text("Không thấy chữ trong ảnh").font(.footnote).foregroundStyle(.secondary).offset(y: -24)
                    }
                }
            case .crop:
                HStack(spacing: 12) {
                    Button("Xoay", systemImage: "rotate.right") {
                        change { $0 = $0.reshaped { $0.rotated() } }
                        resetCorners()
                    }
                    .buttonStyle(.glass)
                    Button("Cắt theo khung", systemImage: "crop") {
                        let area = corners
                        change { $0 = $0.reshaped { $0.straightened(area) } }
                        mode = .select
                    }
                    .buttonStyle(.glassProminent).foregroundStyle(.black)
                }
                .controlSize(.large)
            case .draw:
                PenTray(choice: $pen)
            case .type:
                if let mark = page.marks.first(where: { $0.id == activeMark }) {
                    MarkEditor(mark: mark) { new in
                        change(rereads: false) { page in
                            if let i = page.marks.firstIndex(where: { $0.id == new.id }) { page.marks[i] = new }
                        }
                    } delete: {
                        change(rereads: false) { $0.marks.removeAll { $0.id == mark.id } }
                        activeMark = nil
                    }
                    .id(mark.id)
                } else {
                    Text("Chạm vào ảnh để đặt chữ").foregroundStyle(.secondary).frame(minHeight: 44)
                }
            }

            HStack(spacing: 0) {
                ForEach(Mode.allCases) { item in
                    Button {
                        mode = item
                        if item == .crop { resetCorners() }
                    } label: {
                        Image(systemName: item.symbol).font(.system(size: 20))
                            .foregroundStyle(mode == item ? .black : .white)
                            .frame(width: 58, height: 46)
                            .background { if mode == item { Capsule().fill(.white).matchedGeometryEffect(id: "mode", in: space) } }
                            .contentShape(.capsule)
                    }
                    .accessibilityLabel(item.name)
                    .accessibilityAddTraits(mode == item ? .isSelected : [])
                }
                Button {
                    change { page in
                        let all = PhotoPage.Look.allCases
                        page.look = all[(all.firstIndex(of: page.look)! + 1) % all.count]
                    }
                } label: {
                    Image(systemName: page.look == .original ? "camera.filters" : (page.look == .scan ? "doc.text" : "circle.lefthalf.filled"))
                        .font(.system(size: 20)).contentTransition(.symbolEffect(.replace))
                        .frame(width: 58, height: 46).contentShape(.capsule)
                }
                .accessibilityLabel("Làm nét")
            }
            .buttonStyle(.plain)
            .padding(4)
            .glassEffect(.regular, in: .capsule)
            .sensoryFeedback(.selection, trigger: mode)
        }
        .padding(.horizontal, 12)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } }
        if !pages.isEmpty {
            if pages.count > 1 {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 4) {
                        Button("Trang trước", systemImage: "chevron.left") { turn(-1) }.disabled(index == 0)
                        Text("\(index + 1)/\(pages.count)").monospacedDigit().contentTransition(.numericText())
                        Button("Trang sau", systemImage: "chevron.right") { turn(1) }.disabled(index == pages.count - 1)
                    }
                }
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Hoàn tác", systemImage: "arrow.uturn.backward", action: undo).disabled(history.isEmpty)
                Button("Giữ ảnh trong ghi chú", systemImage: "checkmark") {
                    keep(pages.compactMap { $0.flattened().jpegData(compressionQuality: 0.82) })
                    dismiss()
                }
            }
        }
    }

    // MARK: Thay đổi

    private func change(rereads: Bool = true, _ edit: (inout PhotoPage) -> Void) {
        guard pages.indices.contains(index) else { return }
        history.append(pages)
        if history.count > 40 { history.removeFirst() }
        edit(&pages[index])
        if rereads { refresh() }
    }

    private func undo() {
        guard let last = history.popLast() else { return }
        pages = last
        index = min(index, pages.count - 1)
        revision += 1
        refresh()
        if mode == .crop { resetCorners() }
    }

    private func turn(_ step: Int) {
        withAnimation(.smooth) { index = min(max(index + step, 0), pages.count - 1) }
        activeMark = nil
        refresh()
        if mode == .crop { resetCorners() }
    }

    private func refresh() {
        guard let page else { return }
        let image = page.source.filtered(page.look)
        withAnimation(.smooth) { preview = image; lines = []; selected = []; isReading = true }
        let ticket = revision &+ history.count, current = page.id
        Task {
            let found = await PhotoReader.lines(in: image)
            // Bỏ kết quả của ảnh cũ nếu người dùng đã sửa tiếp hoặc lật trang.
            guard self.page?.id == current, preview === image, ticket <= revision &+ history.count else { return }
            withAnimation(.smooth) { lines = found; isReading = false }
        }
    }

    private func resetCorners() {
        let full = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        corners = full
        guard let source = page?.source else { return }
        Task {
            guard let found = await PhotoReader.corners(in: source), corners == full, page?.source === source else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.25)) { corners = found }
        }
    }
}

private extension PhotoPage {
    /// Đổi hình dạng ảnh. Nét bút và chữ được in vào ảnh trước để không bị lệch.
    @MainActor
    func reshaped(_ transform: (UIImage) -> UIImage) -> PhotoPage {
        var copy = self
        copy.source = transform(flattened(look: .original))
        copy.strokes = PKDrawing()
        copy.marks = []
        return copy
    }
}

// MARK: - Các lớp trên ảnh

private struct ReadingLine: View {
    @State private var sweep = false

    var body: some View {
        GeometryReader { area in
            LinearGradient(colors: [.clear, .white.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                .frame(height: 70)
                .overlay(alignment: .bottom) { Capsule().fill(.white).frame(height: 3) }
                .offset(y: sweep ? area.size.height - 70 : -70)
        }
        .allowsHitTesting(false)
        .accessibilityLabel("Đang đọc chữ")
        .onAppear { withAnimation(.easeInOut(duration: 1.1).repeatForever()) { sweep = true } }
    }
}

/// Chạm một dòng hoặc quẹt qua nhiều dòng để chọn chữ.
private struct SelectionLayer: View {
    var lines: [ReadLine]
    @Binding var selected: Set<Int>
    @State private var isAdding: Bool?

    var body: some View {
        GeometryReader { area in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(lines) { line in
                    let isOn = selected.contains(line.id)
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isOn ? Paper.vang.color.opacity(0.45) : .white.opacity(0.14))
                        .stroke(isOn ? Paper.vang.color : .white.opacity(0.5), lineWidth: 1)
                        .frame(width: line.box.width * area.size.width + 6, height: line.box.height * area.size.height + 4)
                        .offset(x: line.box.minX * area.size.width - 3, y: line.box.minY * area.size.height - 2)
                        .accessibilityElement()
                        .accessibilityLabel(line.text)
                        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { selected.formSymmetricDifference([line.id]) }
                }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { touch($0.location, area.size) }.onEnded { _ in isAdding = nil })
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    private func touch(_ point: CGPoint, _ size: CGSize) {
        let spot = CGPoint(x: point.x / size.width, y: point.y / size.height)
        guard let line = lines.first(where: { $0.box.insetBy(dx: -0.02, dy: -0.006).contains(spot) }) else { return }
        // Dòng đầu tiên quyết định cú quẹt này là chọn hay bỏ chọn.
        let adding = isAdding ?? !selected.contains(line.id)
        isAdding = adding
        if adding { selected.insert(line.id) } else { selected.remove(line.id) }
    }
}

private struct CropFrame: View {
    @Binding var corners: [CGPoint]

    var body: some View {
        GeometryReader { area in
            if corners.count == 4 {
                let points = corners.map { CGPoint(x: $0.x * area.size.width, y: $0.y * area.size.height) }
                let radii = [CGFloat](repeating: Self.radius, count: 4)
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: area.size))
                    path.addPath(Path(rounding: points, radii: radii))
                }
                .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
                .clipShape(.rect(cornerRadius: PhotoDesk.radius))
                .allowsHitTesting(false)
                Path(rounding: points, radii: radii).stroke(.white, lineWidth: 2).allowsHitTesting(false)
                ForEach(0..<4, id: \.self) { i in
                    bend(points, i).stroke(.white, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)).allowsHitTesting(false)
                    Color.clear.frame(width: 56, height: 56).contentShape(.circle)
                        .position(points[i])
                        .gesture(DragGesture(coordinateSpace: .named("crop")).onChanged { value in
                            corners[i] = CGPoint(x: min(max(value.location.x / area.size.width, 0), 1),
                                                 y: min(max(value.location.y / area.size.height, 0), 1))
                        })
                        .accessibilityLabel("Góc cắt \(i + 1)")
                }
            }
        }
        .coordinateSpace(.named("crop"))
    }

    private static let radius: CGFloat = 24

    /// Nét đậm ôm theo góc bo, để biết chỗ nắm kéo.
    private func bend(_ points: [CGPoint], _ i: Int) -> Path {
        let corner = points[i], from = points[(i + 3) % 4], to = points[(i + 1) % 4]
        let radius = Path.fit(Self.radius, at: corner, from: from, to: to)
        func toward(_ end: CGPoint) -> CGPoint {
            let length = max(hypot(end.x - corner.x, end.y - corner.y), 1), reach = min(34, length / 2)
            return CGPoint(x: corner.x + (end.x - corner.x) * reach / length, y: corner.y + (end.y - corner.y) * reach / length)
        }
        return Path { path in
            path.move(to: toward(from))
            path.addArc(tangent1End: corner, tangent2End: to, radius: radius)
            path.addLine(to: toward(to))
        }
    }
}

private struct MarkHandle: View {
    var mark: TextMark
    var canvas: CGSize
    var isActive: Bool
    var select: () -> Void
    var changed: (TextMark) -> Void
    @GestureState private var drag = CGSize.zero
    @GestureState private var zoom = 1.0

    var body: some View {
        MarkLabel(mark: mark, width: canvas.width)
            .overlay { if isActive { RoundedRectangle(cornerRadius: 16).stroke(.white, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [5, 5])).padding(-6) } }
            .scaleEffect(zoom)
            .position(x: mark.center.x * canvas.width, y: mark.center.y * canvas.height)
            .offset(drag)
            .gesture(DragGesture(minimumDistance: 2)
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in
                    var new = mark
                    new.center.x = min(max(mark.center.x + value.translation.width / canvas.width, 0), 1)
                    new.center.y = min(max(mark.center.y + value.translation.height / canvas.height, 0), 1)
                    changed(new)
                    select()
                })
            .simultaneousGesture(MagnifyGesture()
                .updating($zoom) { value, state, _ in state = value.magnification }
                .onEnded { value in
                    var new = mark
                    new.size = min(max(mark.size * value.magnification, 0.02), 0.3)
                    changed(new)
                })
            .onTapGesture(perform: select)
    }
}

private struct MarkEditor: View {
    @State var mark: TextMark
    var changed: (TextMark) -> Void
    var delete: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                TextField("Viết lên ảnh", text: $mark.text, axis: .vertical).focused($focused).lineLimit(1...3)
                Button("Nền chữ", systemImage: mark.hasPlate ? "a.square.fill" : "a.square") { mark.hasPlate.toggle() }
                    .frame(width: 44, height: 44)
                Button("Xoá chữ", systemImage: "trash", action: delete).frame(width: 44, height: 44)
            }
            .labelStyle(.iconOnly)
            HStack(spacing: 14) {
                ColorDots(color: $mark.color)
                Slider(value: $mark.size, in: 0.02...0.3).tint(.white).accessibilityLabel("Cỡ chữ")
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .onChange(of: mark) { _, new in changed(new) }
        .onAppear { focused = mark.text.isEmpty }
    }
}

struct PhotoThumb: View {
    var data: Data
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 18))
            } else {
                Color.clear.frame(width: 90)
            }
        }
        .task(id: data) { image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 700, height: 700)) }
        .accessibilityLabel("Ảnh trong ghi chú")
    }
}

// MARK: - Chữ vừa lấy

/// Xem và sửa chữ trước khi đưa vào ghi chú.
private struct TakenTextView: View {
    @State var text: String
    var insert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var before: String?
    @State private var problem: String?
    @State private var isWorking = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 8) {
                if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 24) }
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 19)
                    .disabled(isWorking)
                    .accessibilityLabel("Chữ nhận được, có thể sửa")
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button(copied ? "Đã chép" : "Sao chép", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = text
                        withAnimation { copied = true }
                    }
                    Menu("Nhờ AI", systemImage: "wand.and.sparkles") {
                        ForEach(Rewrite.forPhotos) { kind in Button(kind.name, systemImage: kind.symbol) { run(kind) } }
                        TranslateMenu(pick: run)
                    }
                    .disabled(isWorking)
                    if let before {
                        Button("Hoàn tác", systemImage: "arrow.uturn.backward") { text = before; self.before = nil }.labelStyle(.iconOnly)
                    }
                }
                .buttonStyle(.glass).controlSize(.large).padding(.bottom, 8)
            }
            .navigationTitle("Chữ trong ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Chèn vào ghi chú", systemImage: "checkmark") { insert(text) }.disabled(isWorking || text.isEmpty)
                }
            }
        }
    }

    private func run(_ kind: Rewrite) {
        if let reason = Intelligence.problem { problem = reason; return }
        problem = nil
        let source = text
        isWorking = true
        Task {
            do {
                for try await part in Intelligence.rewrite(source, as: kind) { text = part.content }
                before = source
            } catch {
                text = source
                problem = Intelligence.message(for: error)
            }
            isWorking = false
        }
    }
}

struct TranslateMenu: View {
    var pick: (Rewrite) -> Void

    var body: some View {
        Menu("Dịch sang", systemImage: "globe") {
            ForEach(AppLanguage.allCases) { language in Button(language.name) { pick(.translate(language)) } }
        }
    }
}
