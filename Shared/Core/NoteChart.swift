import Foundation

/// Biểu đồ đọc thẳng từ chữ trong ghi chú, không qua AI, nên con số luôn đúng như người dùng viết.
/// Không chắc thì trả về nil: thà không có biểu đồ còn hơn vẽ sai.
struct NoteChart: Equatable {
    enum Kind: Equatable { case amounts, series, timeline, tasks }

    struct Item: Equatable, Identifiable {
        var id: Int
        var label: String
        var value: Decimal = 0
        /// Giá trị đúng như trong bài, ví dụ "42 triệu".
        var text = ""
        var date: Date?
        var done = false

        var number: Double { NSDecimalNumber(decimal: value).doubleValue }
    }

    var kind: Kind
    var items: [Item]
    /// Tổng các khoản. nil khi cộng lại không có nghĩa (phần trăm, nhiệt độ) hoặc lệch với tổng người dùng đã ghi.
    var total: String?
    var unit = Unit()

    static let least = 3, most = 8

    // MARK: Nhận ra

    /// `reference` là lúc ghi chú được sửa: ngày không ghi năm được hiểu là gần lúc đó.
    static func find(in body: String, reference: Date, locale: Locale = .current, calendar: Calendar = .current) -> NoteChart? {
        guard body.count < 20_000 else { return nil }
        let lines = NoteText.lines(body).filter { $0.kind != .heading && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        let dates = DateReader(lines: lines.map(\.text), reference: reference, locale: locale, calendar: calendar)
        return series(lines, dates) ?? amounts(lines, dates, locale) ?? timeline(lines, dates) ?? tasks(lines)
    }

    private static func tasks(_ lines: [NoteLine]) -> NoteChart? {
        let todos = lines.filter(\.isTodo)
        // Bài chủ yếu là chữ, chỉ kèm vài việc thì không cần biểu đồ.
        guard todos.count >= 5 || (todos.count >= least && todos.count * 3 >= lines.count * 2) else { return nil }
        return NoteChart(kind: .tasks, items: todos.map { Item(id: $0.index, label: clean($0.text), done: $0.isDone) })
    }

    // MARK: Chi phí

    private static func amounts(_ lines: [NoteLine], _ dates: DateReader, _ locale: Locale) -> NoteChart? {
        var found: [(line: NoteLine, label: String, amount: Amount)] = [], sums: [Amount] = []
        for line in lines {
            guard let (label, rest) = pair(line.text), let amount = Amount(rest) else { continue }
            if isSum(label) { sums.append(amount) } else { found.append((line, label, amount)) }
        }
        guard separatorsAgree(found.map(\.amount) + sums) else { return nil }

        // Tiền Việt ghi lẫn triệu, nghìn, đồng thì quy về đồng; còn lại chỉ gom các dòng cùng đơn vị.
        let money = found.filter { $0.amount.unit.isDong }
        let mixed = Set(money.map(\.amount.unit.key)).count > 1
        var group = money
        if !mixed || money.count < least {
            let groups = Dictionary(grouping: found) { $0.amount.unit.key }
            guard let key = groups.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) })?.key else { return nil }
            group = groups[key]!
        }
        guard group.count >= least, group.allSatisfy({ $0.amount.value > 0 }) else { return nil }
        let unit = group[0].amount.unit
        // Số trơn thường là mã, số phòng, năm sinh. Chỉ nhận khi có dấu ngăn hàng nghìn như 45.000.
        if unit.key.isEmpty, !group.allSatisfy({ $0.amount.grouped }) { return nil }

        let scaled = mixed && group.count == money.count
        func value(_ amount: Amount) -> Decimal { scaled ? amount.value * amount.unit.dong : amount.value }
        let items = group.map { Item(id: $0.line.index, label: $0.label, value: value($0.amount), text: $0.amount.text) }

        let sum = items.reduce(Decimal(0)) { $0 + $1.value }
        // Có dòng cùng dạng mà không đọc được ("1tr5", "10-12 triệu") thì tổng sẽ thiếu.
        let missed = lines.contains { line in
            guard let (label, rest) = pair(line.text), Amount(rest) == nil, !isSum(label), dates.leading(line.text) == nil else { return false }
            return rest.first(where: \.isNumber) != nil && (unit.key.isEmpty || scaled || NoteText.plain(rest).contains(NoteText.plain(unit.name)) || unit.isDong)
        }
        let stated = sums.filter { scaled ? $0.unit.isDong : $0.unit.key == unit.key }
        let agrees = stated.allSatisfy { value($0) == sum }
        let shown = unit.adds && !missed && agrees
        return NoteChart(kind: .amounts, items: items,
                         total: shown ? (scaled ? Unit.dong(sum, locale) : unit.write(sum, locale)) : nil, unit: unit)
    }

    /// Nhiều khoản quá thì giữ các khoản lớn, theo đúng thứ tự trong bài; phần nhỏ gom lại ở cuối.
    func rows(most: Int = NoteChart.most) -> (items: [Item], rest: [Item]) {
        guard items.count > most else { return (items, []) }
        let kept = Set(items.sorted { ($0.value, $1.id) > ($1.value, $0.id) }.prefix(most - 1).map(\.id))
        return (items.filter { kept.contains($0.id) }, items.filter { !kept.contains($0.id) })
    }

    var largest: Item? { items.max { $0.value < $1.value } }

    /// Phần của một khoản trong tổng, từ 0 đến 100.
    func share(of item: Item) -> Int {
        let sum = items.reduce(0) { $0 + $1.number }
        return sum > 0 ? Int((item.number / sum * 100).rounded()) : 0
    }

    // MARK: Số đo theo ngày

    private static func series(_ lines: [NoteLine], _ dates: DateReader) -> NoteChart? {
        var found: [(NoteLine, Date, Amount)] = []
        for line in lines {
            guard let (date, rest) = dates.leading(line.text), let amount = Amount(rest) else { continue }
            found.append((line, date, amount))
        }
        guard separatorsAgree(found.map(\.2)) else { return nil }
        let groups = Dictionary(grouping: found) { $0.2.unit.key }
        guard let group = groups.max(by: { ($0.value.count, $1.key) < ($1.value.count, $0.key) })?.value, group.count >= least,
              Set(group.map(\.1)).count == group.count, dates.fits(group.map(\.1)) else { return nil }
        let items = group.map { Item(id: $0.0.index, label: "", value: $0.2.value, text: $0.2.text, date: $0.1) }
        return NoteChart(kind: .series, items: items.sorted { $0.date! < $1.date! }, unit: group[0].2.unit)
    }

    /// Số cuối trừ số đầu.
    var change: Decimal { (items.last?.value ?? 0) - (items.first?.value ?? 0) }

    // MARK: Mốc thời gian

    private static func timeline(_ lines: [NoteLine], _ dates: DateReader) -> NoteChart? {
        guard !dates.looksLikeFractions else { return nil }
        let items = lines.compactMap { line -> Item? in
            if let (date, rest) = dates.leading(line.text), rest.contains(where: \.isLetter) {
                return Item(id: line.index, label: clean(rest), date: date, done: line.isDone)
            }
            if let (label, rest) = pair(line.text), let (date, tail) = dates.leading(rest), tail.isEmpty {
                return Item(id: line.index, label: label, date: date, done: line.isDone)
            }
            return nil
        }
        guard items.count >= least, Set(items.map(\.date)).count >= least, dates.fits(items.compactMap(\.date)) else { return nil }
        return NoteChart(kind: .timeline, items: items.sorted { ($0.date!, $0.id) < ($1.date!, $1.id) })
    }

    func days(_ calendar: Calendar = .current) -> Int {
        guard let first = items.first?.date, let last = items.last?.date else { return 0 }
        return calendar.dateComponents([.day], from: first, to: last).day ?? 0
    }

    // MARK: Ý chính

    /// Ý chính nào chỉ lặp lại một dòng đã vẽ thì bỏ.
    func remaining(_ points: [String]) -> [String] {
        points.filter { point in
            let text = NoteText.plain(point)
            return !items.contains { item in
                let label = NoteText.plain(item.label)
                switch kind {
                case .tasks: return text == label
                case .amounts: return text.contains(label) && text.contains(NoteText.plain(item.text)) && text.count < label.count + item.text.count + 6
                case .series: return !item.text.isEmpty && text.contains(NoteText.plain(item.text)) && text.count < item.text.count + 16
                case .timeline: return text.contains(label) && text.count < label.count + 16
                }
            }
        }
    }

    // MARK: Đọc dòng

    /// "Tủ bếp: 42 triệu", "Tủ bếp - 42 triệu", hay "Tủ bếp 42 triệu" khi đơn vị quen thuộc.
    private static func pair(_ line: String) -> (label: String, rest: String)? {
        let text = clean(line)
        for pattern in [#"^(.{1,60}?)\s*[:：=]\s*(.+)$"#, #"^(.{1,60}?)\s+[-–—]\s+(.+)$"#] {
            if let parts = text.groups(pattern), parts[0].contains(where: \.isLetter) { return (parts[0], parts[1]) }
        }
        if let parts = text.groups(#"^(.{1,60}?)\s+([$€£¥₩฿]?\d[\d.,]*\s*\S{1,6}(?:\s(?:đồng|đ))?)$"#), parts[0].contains(where: \.isLetter),
           !(parts[0].last?.isNumber ?? true), let amount = Amount(parts[1]), amount.unit.isKnown { return (parts[0], parts[1]) }
        return nil
    }

    private static func clean(_ text: String) -> String {
        (NoteText.readable(text) ?? text).trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^[-–—*▪◦]\s+"#, with: "", options: .regularExpression)
    }

    private static let sumWords = ["tong", "cong", "total", "sum", "subtotal", "suma", "합계", "총", "총액", "合計", "合计", "总计", "總計", "計", "รวม", "ยอดรวม"]
    private static func isSum(_ label: String) -> Bool {
        let text = NoteText.plain(label)
        return sumWords.contains { word in
            NoteText.plain(word) == text || text.hasPrefix(NoteText.plain(word) + " ") || (word.unicodeScalars.first!.value > 0xE00 && text.hasPrefix(NoteText.plain(word)))
        }
    }

    /// "66.5" cạnh "66.500": không biết dấu chấm là phần lẻ hay hàng nghìn.
    private static func separatorsAgree(_ amounts: [Amount]) -> Bool {
        Set(amounts.compactMap(\.decimalMark)).isDisjoint(with: Set(amounts.compactMap(\.groupMark)))
    }
}

// MARK: Đơn vị

struct Unit: Equatable {
    /// Để so sánh, ví dụ "tr" và "triệu" là một.
    var key = ""
    /// Để hiển thị, đúng như người dùng viết.
    var name = ""
    var isPrefix = false
    /// Một đơn vị bằng bao nhiêu đồng. 0 nếu không phải tiền Việt.
    var dong: Decimal = 0

    var isDong: Bool { dong > 0 }
    var isKnown: Bool { isDong || isPrefix || Self.additive.contains(key) || Self.measures.contains(key) }
    /// Cộng lại có nghĩa: tiền, thời gian, quãng đường, khối lượng.
    var adds: Bool { isDong || isPrefix || key.isEmpty || Self.additive.contains(key) || "円元원万만บ".contains { key.contains($0) } }

    static let additive: Set<String> = ["€", "$", "£", "¥", "฿", "usd", "eur", "vnd", "phut", "gio", "ngay", "min", "mins", "minutes", "h", "hr", "hrs", "hours", "days", "minutos", "horas",
                                        "dias", "km", "mi", "miles", "m", "m2", "kg", "g", "lb", "lbs", "l", "lit", "ml", "kcal", "calo", "cal", "trang", "pages", "分", "時間", "小时", "分钟", "분", "시간"]
    static let measures: Set<String> = ["%", "cm", "mm", "°c", "°f", "bpm", "mmhg", "diem"]

    init() {}

    init(prefix: String, suffix: String) {
        name = prefix.isEmpty ? suffix : prefix
        if !prefix.isEmpty { key = prefix + suffix; isPrefix = suffix.isEmpty; if !suffix.isEmpty { name = suffix; key = "?" + key }; return }
        let text = NoteText.plain(suffix).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        let word = text.hasSuffix(" dong") ? String(text.dropLast(5)) : text.hasSuffix(" d") ? String(text.dropLast(2)) : text
        let scales: [String: Decimal] = ["ty": 1_000_000_000, "ti": 1_000_000_000, "trieu": 1_000_000, "tr": 1_000_000,
                                         "nghin": 1_000, "ngan": 1_000, "k": 1_000, "dong": 1, "vnd": 1, "₫": 1]
        if suffix == "đ" { dong = 1 } else if let scale = scales[word], suffix != "d" { dong = scale }
        key = dong > 0 ? "₫\(dong)" : text
    }

    func write(_ value: Decimal, _ locale: Locale = .current) -> String {
        // $1,560.50 chứ không phải $1,560.5.
        var whole = Decimal(), copy = value
        NSDecimalRound(&whole, &copy, 0, .plain)
        let digits = isPrefix && whole != value ? 2...6 : 0...6
        let number = value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
        if name.isEmpty { return number }
        if isPrefix { return name + number }
        return number + (name.hasPrefix("%") || name.hasPrefix("°") || name == "đ" || name == "₫" ? "" : " ") + name
    }

    static func dong(_ value: Decimal, _ locale: Locale) -> String {
        for (scale, name) in [(Decimal(1_000_000_000), "tỷ"), (1_000_000, "triệu"), (1_000, "nghìn")] where value >= scale {
            return (value / scale).formatted(.number.precision(.fractionLength(0...9)).locale(locale)) + " " + name
        }
        return value.formatted(.number.locale(locale)) + "đ"
    }
}

/// Một con số kèm đơn vị, chiếm trọn phần chữ được đưa vào.
struct Amount: Equatable {
    var value: Decimal
    var unit: Unit
    var text: String
    var grouped = false
    var decimalMark: Character?
    var groupMark: Character?

    init?(_ source: String) {
        let trimmed = source.trimmingCharacters(in: .whitespaces)
        // Phần trong ngoặc ở cuối là chú thích: "42 triệu (đã cọc)".
        let bare = trimmed.replacingOccurrences(of: #"\s*[(（][^()（）]*[)）]\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ;,.。"))
        guard let parts = bare.groups(#"^([$€£¥₩฿]?)\s?(\d{1,3}(?:[ \x{00A0}]\d{3})+|\d+(?:[.,]\d+)*)\s*([^\d\s.,:;/+~–-][^\d:;+~–]{0,13}[23²³]?)?$"#) else { return nil }
        let suffix = parts[2].trimmingCharacters(in: .whitespaces)
        guard suffix.split(separator: " ").count <= 2 else { return nil }
        value = 0
        unit = Unit(prefix: parts[0], suffix: suffix)
        text = bare
        guard let number = read(parts[1]) else { return nil }
        value = number

        func read(_ digits: String) -> Decimal? {
            // Số 0 đứng đầu là số điện thoại hoặc mã.
            if digits.count > 1, digits.first == "0", digits.dropFirst().first?.isNumber == true { return nil }
            let marks = digits.filter { !$0.isNumber }
            guard let last = marks.last else { return Decimal(string: digits) }
            let pieces = digits.split { !$0.isNumber }
            let tail = pieces.last!
            let same = marks.allSatisfy { $0 == last }
            let threes = pieces.dropFirst().allSatisfy { $0.count == 3 } && pieces[0].count <= 3 && pieces[0] != "0"
            if same, threes {
                grouped = true; groupMark = last
                return Decimal(string: pieces.joined())
            }
            if marks.count == 1 { decimalMark = last }
            else {
                guard !same, marks.dropLast().allSatisfy({ $0 == marks.first }), marks.first != last,
                      pieces.dropFirst().dropLast().allSatisfy({ $0.count == 3 }), pieces[0].count <= 3 else { return nil }
                grouped = true; groupMark = marks.first; decimalMark = last
            }
            return Decimal(string: pieces.dropLast().joined() + "." + tail)
        }
    }
}

// MARK: Ngày

/// Đọc ngày ở đầu dòng. Thứ tự ngày, tháng theo vùng của máy, trừ khi chính ghi chú cho thấy ngược lại (25/12).
private struct DateReader {
    let calendar: Calendar
    let reference: Date
    /// nil: các dòng mâu thuẫn nhau, không đọc ngày dạng 5/1.
    let dayFirst: Bool?
    let looksLikeFractions: Bool
    private static let slash = #"^(?:ngày\s+)?(\d{1,2})[/.](\d{1,2})(?:[/.](\d{4}|\d{2}))?(?![\d/.,%]|\s*[-–]\s*\d)"#
    private static let iso = #"^(\d{4})-(\d{1,2})-(\d{1,2})(?!\d)"#
    private static let asian = #"^(?:(\d{4})[年년]\s?)?(\d{1,2})[月월]\s?(\d{1,2})[日일]"#

    init(lines: [String], reference: Date, locale: Locale, calendar: Calendar) {
        self.calendar = calendar
        self.reference = reference
        let pairs = lines.compactMap { line -> (Int, Int)? in
            let text = Self.strip(line)
            let tail = text.components(separatedBy: CharacterSet(charactersIn: ":：")).last!.trimmingCharacters(in: .whitespaces)
            guard let parts = text.groups(Self.slash) ?? tail.groups(Self.slash), parts[2].isEmpty || parts[2].count != 1 else { return nil }
            return (Int(parts[0])!, Int(parts[1])!)
        }
        let first = pairs.contains { $0.0 > 12 }, second = pairs.contains { $0.1 > 12 }
        let format = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: locale) ?? "d/M"
        let usual = (format.firstIndex(of: "d") ?? format.startIndex) < (format.firstIndex(of: "M") ?? format.endIndex)
        dayFirst = first && second ? nil : first ? true : second ? false : usual
        // "1/2 chén đường, 3/4 thìa muối" là công thức nấu ăn.
        looksLikeFractions = !pairs.isEmpty && pairs.allSatisfy { [2, 3, 4, 5, 6, 8].contains($0.1) && $0.0 < $0.1 } && lines.allSatisfy { !$0.lowercased().hasPrefix("ngày") }
    }

    private static func strip(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^[-–—*▪◦]\s+"#, with: "", options: .regularExpression)
    }

    /// Ngày ở đầu dòng và phần còn lại sau dấu ngăn.
    func leading(_ line: String) -> (Date, String)? {
        let text = Self.strip(line)
        var found: (year: Int?, month: Int, day: Int, length: Int)?
        if let parts = text.groups(Self.iso, whole: true) {
            found = (Int(parts[1]), Int(parts[2])!, Int(parts[3])!, parts[0].count)
        } else if let parts = text.groups(Self.asian, whole: true) {
            found = (Int(parts[1]), Int(parts[2])!, Int(parts[3])!, parts[0].count)
        } else if let dayFirst, let parts = text.groups(Self.slash, whole: true) {
            let a = Int(parts[1])!, b = Int(parts[2])!
            // "5.1" có thể là số lẻ; dấu chấm chỉ là ngày khi có đủ năm.
            if parts[0].contains("."), parts[3].isEmpty { return nil }
            let year = Int(parts[3]).map { $0 < 100 ? 2000 + $0 : $0 }
            found = (year, dayFirst ? b : a, dayFirst ? a : b, parts[0].count)
        }
        guard let found, let date = date(found.year, found.month, found.day) else { return nil }
        let rest = String(text.dropFirst(found.length)).replacingOccurrences(of: #"^\s*[:：=,–—-]?\s*"#, with: "", options: .regularExpression)
        return (date, rest)
    }

    private func date(_ year: Int?, _ month: Int, _ day: Int) -> Date? {
        func make(_ year: Int) -> Date? {
            let parts = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: parts), calendar.dateComponents([.month, .day], from: date) == DateComponents(month: month, day: day) else { return nil }
            return date
        }
        if let year { return make(year) }
        let now = calendar.component(.year, from: reference)
        return (now - 1...now + 1).compactMap(make).min { abs($0.timeIntervalSince(reference)) < abs($1.timeIntervalSince(reference)) }
    }

    /// Ngày thiếu năm trải quá rộng thì dễ đoán sai năm.
    func fits(_ dates: [Date]) -> Bool {
        guard let first = dates.min(), let last = dates.max() else { return false }
        let ordered = dates == dates.sorted() || dates == dates.sorted(by: >)
        return ordered || last.timeIntervalSince(first) < 180 * 86_400
    }
}

private extension String {
    /// Các nhóm khớp; nhóm vắng mặt là chuỗi rỗng. `whole` thêm cả đoạn khớp ở đầu.
    func groups(_ pattern: String, whole: Bool = false) -> [String]? {
        guard let regex = Patterns.regex(pattern),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)) else { return nil }
        return ((whole ? 0 : 1)..<match.numberOfRanges).map { Range(match.range(at: $0), in: self).map { String(self[$0]) } ?? "" }
    }
}

/// Mẫu tìm được dựng một lần rồi dùng lại, vì mỗi dòng của ghi chú phải so với nhiều mẫu.
private enum Patterns {
    nonisolated(unsafe) private static let cache = NSCache<NSString, NSRegularExpression>()
    static func regex(_ pattern: String) -> NSRegularExpression? {
        if let regex = cache.object(forKey: pattern as NSString) { return regex }
        let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        assert(regex != nil, "Mẫu sai: \(pattern)")
        if let regex { cache.setObject(regex, forKey: pattern as NSString) }
        return regex
    }
}
