import SwiftUI

/// Kiểu biểu đồ. Trắng đen miễn phí, màu sắc thuộc Pro. Widget đọc cùng một chỗ.
enum ChartStyle: String, CaseIterable, Identifiable {
    case mono, color
    var id: String { rawValue }
    static let key = "chartStyle"

    var name: String {
        switch self {
        case .mono: String(localized: "Trắng đen")
        case .color: String(localized: "Màu sắc")
        }
    }
}

/// Mực vẽ biểu đồ. Trên giấy màu luôn dùng mực đen cho dễ đọc.
struct ChartInk {
    var paper: Paper
    var colored: Bool

    /// Thứ tự cố định, đã kiểm tra độ tương phản và khả năng phân biệt của người mù màu trên nền đen và trắng.
    private static let onDark = [0xE8703A, 0x5B8DEF, 0xBD8D12, 0xB06FD6, 0x4FA35A].map(Color.init(hex:))
    private static let onLight = [0xE0602A, 0x3F73DD, 0xC08A00, 0x9C56C8, 0x3C9149].map(Color.init(hex:))

    private var hues: [Color]? {
        guard colored, paper == .den || paper == .trang else { return nil }
        return paper.scheme == .dark ? Self.onDark : Self.onLight
    }

    /// Năm khoản đầu có màu riêng, từ khoản thứ sáu dùng màu xám thay vì lặp lại màu.
    func bar(_ index: Int, isMain: Bool) -> Color {
        if let hues { return index < hues.count ? hues[index] : paper.ink.opacity(0.4) }
        return paper.ink.opacity(isMain ? 1 : 0.38)
    }
    var line: Color { hues?[1] ?? paper.ink }
    var done: Color { hues?[4] ?? paper.ink }
    var goal: Color { hues?[0] ?? paper.ink }
    var quiet: Color { paper.ink.opacity(0.68) }
    var empty: Color { paper.ink.opacity(0.2) }
}

private extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

// MARK: Lời

extension NoteChart {
    /// Con số lớn ở đầu biểu đồ.
    var headline: String {
        switch kind {
        case .amounts: return total ?? largest?.text ?? ""
        case .series: return items.last?.text ?? ""
        case .tasks: let part = "\(items.filter(\.done).count)/\(items.count)"; return String(localized: "\(part) việc")
        case .timeline: let count = days(); return String(localized: "\(count) ngày")
        }
    }

    func caption(picked: Item? = nil) -> String {
        switch kind {
        case .amounts:
            let count = items.count
            guard total != nil, let item = picked ?? largest else {
                return (picked ?? largest).map { $0.id == largest?.id ? String(localized: "Nhiều nhất là \($0.label)") : "\($0.label), \($0.text)" } ?? ""
            }
            let part = share(of: item).formatted(.percent)
            return String(localized: "Tổng \(count) khoản") + ". " + String(localized: "\(item.label) chiếm \(part)")
        case .series:
            guard let first = items.first?.date else { return "" }
            let day = Self.day(first), amount = unit.write(abs(change))
            if change == 0 { return String(localized: "Không đổi từ ngày \(day)") }
            return change < 0 ? String(localized: "Giảm \(amount) từ ngày \(day)") : String(localized: "Tăng \(amount) từ ngày \(day)")
        case .tasks:
            let count = items.filter { !$0.done }.count
            return count == 0 ? String(localized: "Xong hết rồi") : String(localized: "Còn \(count) việc")
        case .timeline:
            guard let first = items.first?.date, let last = items.last?.date else { return "" }
            return String(localized: "Từ \(Self.day(first)) đến \(Self.day(last))")
        }
    }

    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.defaultDigits)) }
}

// MARK: Biểu đồ đầy đủ

struct NoteChartView: View {
    var chart: NoteChart
    var ink: ChartInk
    /// Ảnh xuất ra đứng yên và không bấm được.
    var isStill = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Int?
    @State private var grown = false

    private var isGrown: Bool { grown || isStill || reduceMotion }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(chart.headline)
                .font(.system(size: 52, weight: .bold)).tracking(-1.5)
                .lineLimit(1).minimumScaleFactor(0.5)
            Text(chart.caption(picked: chart.items.first { $0.id == picked }))
                .font(.subheadline).foregroundStyle(ink.quiet)
                .contentTransition(.opacity)
                .padding(.bottom, 20)
            switch chart.kind {
            case .amounts: bars
            case .series: SeriesPlot(chart: chart, ink: ink, progress: isGrown ? 1 : 0).frame(height: 200)
            case .tasks: tasks
            case .timeline: timeline
            }
        }
        .foregroundStyle(ink.paper.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { withAnimation(.spring(duration: 0.7, bounce: 0.12).delay(0.1)) { grown = true } }
    }

    // MARK: Chi phí

    private var bars: some View {
        let rows = chart.rows()
        let rest = rows.rest.reduce(Decimal(0)) { $0 + $1.value }
        let top = max(chart.largest?.number ?? 1, NSDecimalNumber(decimal: rest).doubleValue)
        let main = picked ?? chart.largest?.id
        return VStack(spacing: 10) {
            ForEach(Array(rows.items.enumerated()), id: \.element.id) { index, item in
                Button { withAnimation(.snappy) { picked = item.id } } label: {
                    bar(item.label, item.text, item.number / top, ink.bar(index, isMain: item.id == main), bold: item.id == main)
                }
                .buttonStyle(.plain)
                .allowsHitTesting(!isStill)
            }
            if !rows.rest.isEmpty {
                let count = rows.rest.count
                bar(String(localized: "Khác (\(count))"), "", NSDecimalNumber(decimal: rest).doubleValue / top, ink.paper.ink.opacity(0.25), bold: false)
            }
        }
    }

    private func bar(_ label: String, _ value: String, _ part: Double, _ color: Color, bold: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).fontWeight(bold ? .semibold : .regular).lineLimit(2)
                Spacer(minLength: 0)
                Text(value).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
            }
            .font(.callout)
            GeometryReader { area in
                UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 3, bottomTrailingRadius: 7, topTrailingRadius: 7)
                    .fill(color)
                    .frame(width: max(area.size.width * part * (isGrown ? 1 : 0), isGrown ? 6 : 0))
            }
            .frame(height: 14)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    // MARK: Việc

    private var tasks: some View {
        let left = chart.items.filter { !$0.done }
        return VStack(alignment: .leading, spacing: 16) {
            TaskStrip(chart: chart, ink: ink).frame(height: 44)
                .accessibilityHidden(true)
            ForEach(left.prefix(NoteChart.most)) { item in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: "circle").foregroundStyle(ink.quiet).accessibilityHidden(true)
                    Text(item.label)
                }
                .font(.system(.title3, weight: .medium))
            }
        }
    }

    // MARK: Mốc thời gian

    /// Khoảng cách theo số ngày, nhưng không khít quá để chữ khỏi chồng nhau và không thưa quá một màn hình.
    private var gaps: [CGFloat] {
        let days = zip(chart.items, chart.items.dropFirst()).map { $1.date!.timeIntervalSince($0.date!) / 86_400 }
        let total = max(days.reduce(0, +), 1)
        return days.map { min(max(CGFloat($0 / total) * CGFloat(days.count) * 62, 38), 150) }
    }

    private var timeline: some View {
        let gaps = gaps, last = chart.items.count - 1
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(chart.items.enumerated()), id: \.element.id) { index, item in
                HStack(alignment: .top, spacing: 12) {
                    Text(NoteChart.day(item.date!)).font(.subheadline).monospacedDigit().foregroundStyle(ink.quiet)
                        .frame(width: 48, height: 24, alignment: .leading)
                    Circle().fill(index == last ? ink.goal : ink.line)
                        .frame(width: index == last ? 20 : 12, height: index == last ? 20 : 12)
                        .frame(width: 20, height: 24)
                    Text(item.label).font(.body.weight(index == last ? .bold : .medium)).frame(minHeight: 24)
                }
                .frame(minHeight: index < last ? gaps[index] : 24, alignment: .top)
                .background(alignment: .topLeading) {
                    if index < last {
                        Rectangle().fill(ink.paper.ink.opacity(0.28)).frame(width: 2).padding(.leading, 69).offset(y: 12)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .opacity(isGrown ? 1 : 0)
    }
}

/// Đường số đo, trục ngang đúng theo ngày.
private struct SeriesPlot: View {
    var chart: NoteChart
    var ink: ChartInk
    var progress: Double
    var isBare = false

    /// Các vạch tròn số bao trọn dữ liệu.
    static func ticks(_ low: Double, _ high: Double) -> [Double] {
        let span = max(high - low, abs(high) * 0.02, 0.000_001)
        let power = pow(10, floor(log10(span / 2)))
        let step = [1, 2, 5, 10].map { $0 * power }.first { span / $0 <= 3 } ?? span
        let start = (low / step).rounded(.down)
        return (0...4).map { (start + Double($0)) * step }.filter { $0 <= high + step * 0.999 }
    }

    var body: some View {
        let values = chart.items.map(\.number), low = values.min() ?? 0, high = values.max() ?? 1
        let ticks = Self.ticks(low, high)
        let bottom = min(ticks.first ?? low, low), top = max(ticks.last ?? high, high)
        GeometryReader { area in
            let plot = CGRect(x: 6, y: 8, width: area.size.width - (isBare ? 12 : 50), height: area.size.height - (isBare ? 16 : 36))
            let first = chart.items.first?.date ?? .now
            let span = max((chart.items.last?.date ?? .now).timeIntervalSince(first), 1)
            let points = chart.items.map { item in
                CGPoint(x: plot.minX + plot.width * item.date!.timeIntervalSince(first) / span,
                        y: plot.maxY - plot.height * (item.number - bottom) / max(top - bottom, 0.000_001))
            }
            if !isBare {
                ForEach(ticks, id: \.self) { tick in
                    let y = plot.maxY - plot.height * (tick - bottom) / max(top - bottom, 0.000_001)
                    Rectangle().fill(ink.paper.ink.opacity(0.12)).frame(width: plot.width + 12, height: 1).position(x: plot.midX, y: y)
                    Text(tick.formatted(.number.precision(.fractionLength(0...3)))).font(.footnote).monospacedDigit().foregroundStyle(ink.quiet)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(width: 34, alignment: .trailing)
                        .position(x: area.size.width - 17, y: y)
                }
            }
            Path { path in
                guard let start = points.first, let end = points.last else { return }
                path.move(to: CGPoint(x: start.x, y: plot.maxY))
                points.forEach { path.addLine(to: $0) }
                path.addLine(to: CGPoint(x: end.x, y: plot.maxY))
            }
            .fill(ink.line.opacity(0.1)).opacity(progress)
            Path { $0.addLines(points) }.trim(to: progress)
                .stroke(ink.line, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            ForEach(Array(points.enumerated()), id: \.offset) { index, point in
                let isLast = index == points.count - 1
                if isLast || (points.count <= 14 && !isBare) {
                    Circle().fill(ink.line).frame(width: isLast ? 14 : 9, height: isLast ? 14 : 9)
                        .background { Circle().fill(ink.paper.page).padding(-2) }
                        .position(point).opacity(progress)
                }
            }
            if !isBare {
                ForEach(Self.labels(points.map(\.x)), id: \.self) { index in
                    Text(NoteChart.day(chart.items[index].date!)).font(.footnote).monospacedDigit().foregroundStyle(ink.quiet).fixedSize()
                        .position(x: max(points[index].x, 16), y: area.size.height - 8)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(chart.items.map { "\(NoteChart.day($0.date!)): \($0.text)" }.joined(separator: ", "))
    }

    /// Ngày đầu và cuối luôn có nhãn; ngày ở giữa chỉ có khi đủ chỗ.
    private static func labels(_ xs: [CGFloat]) -> [Int] {
        guard let end = xs.last else { return [] }
        var result = [0], edge = max(xs[0], 16)
        for index in xs.indices.dropFirst().dropLast() where xs[index] - edge >= 44 && end - xs[index] >= 44 {
            result.append(index); edge = xs[index]
        }
        return xs.count > 1 ? result + [xs.count - 1] : result
    }
}

private struct TaskStrip: View {
    var chart: NoteChart
    var ink: ChartInk

    var body: some View {
        let done = chart.items.filter(\.done).count
        HStack(spacing: chart.items.count > 20 ? 1 : 4) {
            ForEach(0..<chart.items.count, id: \.self) { index in
                RoundedRectangle(cornerRadius: chart.items.count > 20 ? 2 : 8).fill(index < done ? ink.done : ink.empty)
            }
        }
    }
}

// MARK: Bản thu nhỏ

/// Dải nhỏ cạnh câu ở mức Một câu và trên widget.
struct ChartStrip: View {
    var chart: NoteChart
    var ink: ChartInk
    var height: CGFloat = 14

    var body: some View {
        Group {
            switch chart.kind {
            case .amounts:
                let rows = chart.rows(), sum = chart.items.reduce(0) { $0 + $1.number }
                GeometryReader { area in
                    let count = rows.items.count + (rows.rest.isEmpty ? 0 : 1)
                    let width = area.size.width - CGFloat(count - 1) * 2
                    HStack(spacing: 2) {
                        ForEach(Array(rows.items.enumerated()), id: \.element.id) { index, item in
                            RoundedRectangle(cornerRadius: min(height / 3, 4)).fill(ink.bar(index, isMain: item.id == chart.largest?.id))
                                .frame(width: max(width * item.number / sum, 1))
                        }
                        if !rows.rest.isEmpty { RoundedRectangle(cornerRadius: min(height / 3, 4)).fill(ink.paper.ink.opacity(0.25)) }
                    }
                }
                .frame(height: height)
            case .series: SeriesPlot(chart: chart, ink: ink, progress: 1, isBare: true).frame(height: height * 4)
            case .tasks: TaskStrip(chart: chart, ink: ink).frame(height: height * 1.4)
            case .timeline:
                GeometryReader { area in
                    let first = chart.items[0].date!, span = max(chart.items.last!.date!.timeIntervalSince(first), 1)
                    Rectangle().fill(ink.paper.ink.opacity(0.28)).frame(height: 2).position(x: area.size.width / 2, y: height / 2)
                    ForEach(Array(chart.items.enumerated()), id: \.element.id) { index, item in
                        let isLast = index == chart.items.count - 1, size = isLast ? height : height * 0.65
                        Circle().fill(isLast ? ink.goal : ink.line).frame(width: size, height: size)
                            .position(x: height / 2 + (area.size.width - height) * item.date!.timeIntervalSince(first) / span, y: height / 2)
                    }
                }
                .frame(height: height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Biểu đồ trên widget: cỡ nhỏ chỉ có con số và một dải, cỡ vừa trở lên có từng khoản.
struct ChartWidgetContent: View {
    var chart: NoteChart
    var title: String
    var ink: ChartInk
    var isSmall: Bool
    var isLarge = false
    var scale = 1.0

    var body: some View {
        if isSmall || isLarge {
            VStack(alignment: .leading, spacing: 8 * scale) {
                heading
                ChartStrip(chart: chart, ink: ink, height: (isLarge ? 18 : 12) * scale)
                if isLarge { rows(limit: 7).padding(.top, 6) }
            }
        } else {
            HStack(alignment: .top, spacing: 14) {
                heading.frame(width: 112 * scale, alignment: .leading)
                if chart.kind == .series { ChartStrip(chart: chart, ink: ink, height: 20 * scale) } else { rows(limit: 3) }
            }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !title.isEmpty { Text(title).font(.system(size: 15 * scale, weight: .semibold)).lineLimit(1) }
            Text(chart.headline).font(.system(size: 30 * scale, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5)
            Text(chart.caption()).font(.system(size: 12 * scale)).foregroundStyle(ink.quiet).lineLimit(2)
        }
    }

    @ViewBuilder private func rows(limit: Int) -> some View {
        let top = chart.largest?.number ?? 1
        VStack(alignment: .leading, spacing: 8 * scale) {
            switch chart.kind {
            case .amounts:
                ForEach(Array(chart.rows().items.prefix(limit).enumerated()), id: \.element.id) { index, item in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(item.label); Spacer(minLength: 4); Text(item.text).fontWeight(.semibold).layoutPriority(1) }.lineLimit(1)
                        GeometryReader { area in
                            Capsule().fill(ink.bar(index, isMain: item.id == chart.largest?.id)).frame(width: max(area.size.width * item.number / top, 5))
                        }
                        .frame(height: 6 * scale)
                    }
                }
            case .tasks:
                ForEach(chart.items.filter { !$0.done }.prefix(limit)) { item in
                    HStack(spacing: 6) { Image(systemName: "circle"); Text(item.label).lineLimit(1) }
                }
            case .timeline, .series:
                ForEach(chart.items.suffix(limit)) { item in
                    HStack(spacing: 8) {
                        Text(NoteChart.day(item.date!)).monospacedDigit().foregroundStyle(ink.quiet)
                        Text(item.label.isEmpty ? item.text : item.label).lineLimit(1)
                    }
                }
            }
        }
        .font(.system(size: 13 * scale))
    }
}
