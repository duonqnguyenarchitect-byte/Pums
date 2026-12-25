import Observation
import SwiftUI

/// Giao diện đen hoặc trắng. Đen là mặc định.
@Observable
final class Theme: @unchecked Sendable {
    enum Choice: String, CaseIterable, Identifiable {
        case dark, light, system
        var id: String { rawValue }

        var name: String {
            switch self {
            case .dark: String(localized: "Đen")
            case .light: String(localized: "Trắng")
            case .system: String(localized: "Theo máy")
            }
        }

        var scheme: ColorScheme? {
            switch self {
            case .dark: .dark
            case .light: .light
            case .system: nil
            }
        }
    }

    static let shared = Theme()
    private static let key = "theme"
    private static let isWidget = Bundle.main.bundlePath.hasSuffix(".appex")

    var choice = Choice(rawValue: UserDefaults.standard.string(forKey: Theme.key) ?? "") ?? .dark {
        didSet { UserDefaults.standard.set(choice.rawValue, forKey: Self.key) }
    }
    /// Giao diện của máy, chỉ dùng khi chọn "Theo máy".
    var system = ColorScheme.dark

    /// Widget chạy ở tiến trình khác nên đọc lựa chọn mà app đã ghi lại.
    static var isLight: Bool { isWidget ? SharedStore.shared.isLight : (shared.choice.scheme ?? shared.system) == .light }
    static var scheme: ColorScheme { isLight ? .light : .dark }
}

extension ShapeStyle where Self == Color {
    /// Nền: đen, hoặc trắng ở giao diện trắng.
    static var back: Color { Theme.isLight ? .white : .black }
    /// Chữ và icon: ngược với nền.
    static var fore: Color { Theme.isLight ? .black : .white }
    /// Ô nổi trên nền.
    static var card: Color { Paper.den.color }
    /// Nền của danh sách, để các nhóm màu trắng vẫn nổi lên ở giao diện trắng.
    static var group: Color { Theme.isLight ? Color(red: 0.95, green: 0.95, blue: 0.97) : .black }
}

extension Paper {
    /// Màu của tờ giấy khi nằm trên nền. Giấy mặc định đổi theo giao diện.
    var color: Color {
        switch self {
        case .den: Theme.isLight ? Color(red: 0.945, green: 0.945, blue: 0.955) : Color(red: 0.11, green: 0.11, blue: 0.115)
        case .trang: Color(red: 0.96, green: 0.96, blue: 0.965)
        case .cam: Color(red: 1.0, green: 0.55, blue: 0.33)
        case .vang: Color(red: 1.0, green: 0.83, blue: 0.33)
        case .luc: Color(red: 0.62, green: 0.84, blue: 0.51)
        case .lam: Color(red: 0.58, green: 0.72, blue: 1.0)
        }
    }

    /// Màu khi giấy mở ra kín màn hình. Giấy mặc định hoà hẳn vào nền.
    var page: Color { self == .den ? .back : color }
    var ink: Color { self == .den ? .fore : .black }
    var scheme: ColorScheme { self == .den ? Theme.scheme : .light }
    /// Giấy mặc định và giấy trắng miễn phí; giấy màu thuộc Pro.
    var isPro: Bool { self != .den && self != .trang }
}

/// Tờ giấy. Khi ghim, góc trên bên phải được gấp xuống.
struct SheetShape: Shape {
    var ear: CGFloat = 0
    var radius: CGFloat = 20
    var animatableData: CGFloat {
        get { ear }
        set { ear = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var corners = [CGPoint(x: rect.minX, y: rect.minY)]
        var radii = [radius]
        if ear > 1 {
            corners += [CGPoint(x: rect.maxX - ear, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY + ear)]
            radii += [min(ear * 0.6, radius), min(ear * 0.6, radius)]
        } else {
            corners.append(CGPoint(x: rect.maxX, y: rect.minY))
            radii.append(radius)
        }
        corners += [CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
        radii += [radius, radius]
        return Path(rounding: corners, radii: radii)
    }
}

extension Path {
    /// Đa giác khép kín với mọi góc bo tròn. Cạnh ngắn thì tự giảm độ bo để các góc không đè nhau.
    init(rounding points: [CGPoint], radii: [CGFloat]) {
        self.init()
        let count = points.count
        guard count > 2 else { return }
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        move(to: middle(points[count - 1], points[0]))
        for index in 0..<count {
            let radius = Path.fit(radii[index], at: points[index], from: points[(index + count - 1) % count], to: points[(index + 1) % count])
            if radius > 0.1 {
                addArc(tangent1End: points[index], tangent2End: points[(index + 1) % count], radius: radius)
            } else {
                addLine(to: points[index])
            }
        }
        closeSubpath()
    }

    /// Độ bo lớn nhất không vượt quá nửa cạnh kề.
    static func fit(_ radius: CGFloat, at corner: CGPoint, from: CGPoint, to: CGPoint) -> CGFloat {
        let a = CGVector(dx: from.x - corner.x, dy: from.y - corner.y), b = CGVector(dx: to.x - corner.x, dy: to.y - corner.y)
        let lengthA = hypot(a.dx, a.dy), lengthB = hypot(b.dx, b.dy)
        guard lengthA > 0.1, lengthB > 0.1 else { return 0 }
        let cosine = min(max((a.dx * b.dx + a.dy * b.dy) / (lengthA * lengthB), -1), 1)
        return min(radius, min(lengthA, lengthB) / 2 * tan(acos(cosine) / 2))
    }
}

/// Phần giấy gập xuống ở góc ghi chú đã ghim.
struct EarShape: Shape {
    var ear: CGFloat
    var animatableData: CGFloat {
        get { ear }
        set { ear = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let soft = min(ear * 0.45, 12)
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX - ear, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + ear))
        path.addLine(to: CGPoint(x: rect.maxX - ear + soft, y: rect.minY + ear))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - ear, y: rect.minY + ear - soft),
                          control: CGPoint(x: rect.maxX - ear, y: rect.minY + ear))
        path.closeSubpath()
        return path
    }
}

struct SheetBackground: View {
    var paper: Paper
    var pinned = false
    var radius: CGFloat = 20

    var body: some View {
        let ear: CGFloat = pinned ? 26 : 0
        SheetShape(ear: ear, radius: radius)
            .fill(paper.color)
            .overlay { EarShape(ear: ear).fill(paper.ink.opacity(0.22)).clipShape(SheetShape(ear: ear, radius: radius)) }
    }
}

/// Ký hiệu nếp gấp: tờ phẳng, gấp chữ Z, rồi khép lại thành một vạch.
struct FoldGlyph: Shape {
    var closed: CGFloat

    init(level: FoldLevel) { closed = CGFloat(level.rawValue) / 2 }
    init(closed: CGFloat) { self.closed = closed }

    var animatableData: CGFloat {
        get { closed }
        set { closed = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let half = rect.height / 2 * (1 - closed)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY - half))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY - half))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY + half))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY + half))
        return path
    }
}

/// Nội dung một ghi chú ở mức gấp cho trước. Thẻ trong app và widget dùng chung.
struct FoldedContent: View {
    var note: NoteSnapshot
    var level: FoldLevel
    var limit = 8
    var scale = 1.0
    var showsTitle = true
    /// Widget: chạm được vào từng việc.
    var interactive = false

    private var lines: [NoteLine] {
        let all = NoteText.lines(note.body).filter { !$0.text.isEmpty }
        // Không lặp lại dòng đầu khi nó đang làm tiêu đề.
        return Array((note.title.isEmpty && showsTitle ? all.dropFirst() : all[...]).prefix(limit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * scale) {
            if showsTitle, level != .gist || note.gist.isEmpty {
                Text(note.displayTitle)
                    .font(.system(size: 17 * scale, weight: .semibold))
                    .lineLimit(level == .gist ? 2 : 3)
            }
            switch level {
            case .open:
                ForEach(lines) { line($0) }
            case .points:
                ForEach(Array(note.points.prefix(limit).enumerated()), id: \.offset) { _, point in
                    Text(point)
                        .font(.system(size: 15 * scale))
                        .foregroundStyle(note.paper.ink.opacity(0.78))
                        .lineLimit(3)
                }
            case .gist:
                if !note.gist.isEmpty {
                    Text(note.gist)
                        .font(.system(size: 17 * scale, weight: .medium))
                        .lineLimit(interactive ? 6 : 2)
                }
            }
        }
        .foregroundStyle(note.paper.ink)
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private func line(_ line: NoteLine) -> some View {
        let faded = note.paper.ink.opacity(0.78)
        switch line.kind {
        case .todo(let done):
            if interactive {
                Button(intent: ToggleTodoIntent(note: note.id, line: line)) { todo(line, done: done) }
                    .buttonStyle(.plain)
            } else {
                todo(line, done: done)
            }
        case .heading:
            Text(line.text).font(.system(size: 15 * scale, weight: .semibold)).lineLimit(1)
        case .bullet:
            HStack(alignment: .firstTextBaseline, spacing: 7 * scale) {
                Circle().frame(width: 4 * scale, height: 4 * scale).offset(y: -4 * scale)
                Text(line.text).lineLimit(2)
            }
            .font(.system(size: 15 * scale)).foregroundStyle(faded)
        case .text:
            Text(line.text).font(.system(size: 15 * scale)).foregroundStyle(faded).lineLimit(4)
        }
    }

    private func todo(_ line: NoteLine, done: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8 * scale) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .contentTransition(.symbolEffect(.replace))
            Text(line.text).strikethrough(done).lineLimit(2)
        }
        .font(.system(size: 15 * scale))
        .foregroundStyle(note.paper.ink.opacity(done ? 0.55 : 0.9))
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Đã xong" : "Chưa xong")
    }
}
