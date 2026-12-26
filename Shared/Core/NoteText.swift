import Foundation
import NaturalLanguage

/// Ba mức gấp dùng chung cho trang viết, thư viện và widget.
enum FoldLevel: Int, Codable, CaseIterable, Identifiable {
    case open, points, gist
    var id: Int { rawValue }

    var name: String {
        switch self {
        case .open: String(localized: "Toàn bài")
        case .points: String(localized: "Ý chính")
        case .gist: String(localized: "Một câu")
        }
    }

    var folded: FoldLevel { FoldLevel(rawValue: rawValue + 1) ?? .gist }
    var unfolded: FoldLevel { FoldLevel(rawValue: rawValue - 1) ?? .open }
    /// Vòng lặp cho nút gấp trên widget.
    var next: FoldLevel { FoldLevel(rawValue: (rawValue + 1) % 3) ?? .open }
}

struct NoteLine: Equatable, Identifiable {
    enum Kind: Equatable { case heading, todo(done: Bool), bullet, text }
    var index: Int
    var kind: Kind
    var text: String
    var id: Int { index }

    var isTodo: Bool { if case .todo = kind { true } else { false } }
    var isDone: Bool { kind == .todo(done: true) }
}

/// Nội dung ghi chú là chữ thuần; đầu dòng quyết định kiểu dòng.
enum NoteText {
    static let todo = "○ "
    static let done = "✓ "
    static let bullet = "• "
    static let heading = "# "

    // MARK: Đọc

    static func lines(_ body: String) -> [NoteLine] {
        body.components(separatedBy: "\n").enumerated().map { index, raw in
            for (prefix, kind) in [(todo, NoteLine.Kind.todo(done: false)), (done, .todo(done: true)),
                                   (bullet, .bullet), (heading, .heading)] where raw.hasPrefix(prefix) {
                return NoteLine(index: index, kind: kind, text: String(raw.dropFirst(prefix.count)))
            }
            return NoteLine(index: index, kind: .text, text: raw)
        }
    }

    static func tags(in body: String) -> [String] {
        unique(matches(#"(?<![\p{L}\p{N}#])#([\p{L}\p{N}_-]+)"#, in: body).map { $0.lowercased() })
    }

    static func links(in body: String) -> [String] {
        unique(matches(#"\[\[([^\[\]\n]+)\]\]"#, in: body).map { $0.trimmingCharacters(in: .whitespaces) })
    }

    // MARK: Sửa

    /// Đặt trạng thái một việc. Ưu tiên đúng vị trí; nếu bài đã đổi thì tìm việc cùng nội dung.
    static func setDone(_ body: String, index: Int, text: String, done isDone: Bool) -> String {
        var raw = body.components(separatedBy: "\n")
        let parsed = lines(body)
        let target = parsed.first { $0.index == index && $0.isTodo && $0.text == text }
            ?? parsed.first { $0.isTodo && $0.text == text }
        guard let target else { return body }
        raw[target.index] = (isDone ? done : todo) + target.text
        return raw.joined(separator: "\n")
    }

    // MARK: Xuất

    static func markdown(title: String, body: String) -> String {
        let content = lines(body).map { line in
            switch line.kind {
            case .heading: "## " + line.text
            case .todo(let done): (done ? "- [x] " : "- [ ] ") + line.text
            case .bullet: "- " + line.text
            case .text: line.text
            }
        }.joined(separator: "\n")
        return title.isEmpty ? content : "# \(title)\n\n\(content)"
    }

    // MARK: Gấp không cần AI

    /// Chọn các câu tiêu biểu có sẵn trong bài. Dùng khi máy không có Apple Intelligence.
    static func extract(_ body: String, limit: Int) -> [String] {
        let sentences = lines(body).filter { $0.kind != .heading }.compactMap { readable($0.text) }.flatMap(split)
        guard sentences.count > limit else { return sentences }

        var frequency: [String: Int] = [:]
        for word in sentences.flatMap(words) { frequency[word, default: 0] += 1 }
        let scored = sentences.enumerated().map { index, sentence -> (Int, Double) in
            let list = words(sentence)
            guard !list.isEmpty else { return (index, 0) }
            let weight = list.reduce(0.0) { $0 + Double(frequency[$1] ?? 0) } / pow(Double(list.count), 0.6)
            return (index, weight * (index == 0 ? 1.5 : 1))
        }
        return scored.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0).sorted().map { sentences[$0] }
    }

    /// Bỏ thẻ ở cuối dòng và dấu ngoặc liên kết. Dòng chỉ có thẻ, hay nhãn kèm liên kết như "Liên quan: [[A]]", không phải là ý nên trả về nil.
    static func readable(_ line: String) -> String? {
        let text = line.replacingOccurrences(of: #"(\s*(?<![\p{L}\p{N}#])#[\p{L}\p{N}_-]+)+\s*$"#, with: "", options: .regularExpression)
        let rest = text.replacingOccurrences(of: #"\[\[[^\[\]\n]+\]\][\s,;.]*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if rest.isEmpty || (rest != text.trimmingCharacters(in: .whitespaces) && rest.hasSuffix(":")) { return nil }
        return text.replacingOccurrences(of: #"\[\[([^\[\]\n]+)\]\]"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Thái, Hán, Nhật. Tiếng Hàn có dấu cách; chữ Việt có dấu nằm ở 1E00–1EFF nên không tính.
    private static func isSolid(_ character: Character?) -> Bool {
        guard let value = character?.unicodeScalars.first?.value else { return false }
        return (0x0E00...0x0E7F).contains(value) || (0x3040...0x30FF).contains(value) || (0x3400...0x9FFF).contains(value)
    }

    /// PDF ngắt dòng theo bề rộng trang, nên câu bị cắt đôi. Nối lại dòng chưa hết câu; giữ dòng ngắn, mục và gạch đầu dòng.
    static func unwrapped(_ text: String) -> String {
        let rows = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let full = rows.map(\.count).max() ?? 0
        var result: [String] = []
        var continues = false
        for row in rows {
            let startsItem = row.range(of: #"^([•○✓▪◦*–—-]|\d+[.)]|\p{L}[.)])\s"#, options: .regularExpression) != nil
            if continues, !row.isEmpty, !startsItem {
                // Chữ Hán, Nhật, Thái viết liền, không thêm dấu cách.
                let joint = isSolid(result[result.count - 1].last) && isSolid(row.first) ? "" : " "
                result[result.count - 1] += joint + row
            } else {
                result.append(row)
            }
            let ends = row.last.map { ".!?:;。！？…".contains($0) } ?? true
            continues = !ends && Double(row.count) >= Double(full) * 0.6
        }
        return result.joined(separator: "\n")
    }

    // MARK: Tìm

    /// Điểm khớp giữa câu hỏi và ghi chú, không phân biệt dấu.
    static func score(query: String, title: String, body: String) -> Double {
        let wanted = Set(words(query))
        guard !wanted.isEmpty else { return 0 }
        let inTitle = matcher(title), inBody = matcher(body)
        let hits = wanted.reduce(0.0) { $0 + (inTitle($1) ? 2 : 0) + (inBody($1) ? 1 : 0) }
        return hits / Double(wanted.count)
    }

    /// Điểm khớp của từng ghi chú khi so cả thư viện. Chữ có ở khắp nơi như "gì", "chị" gần như không tính, chữ hiếm thì tính nhiều.
    static func scores(query: String, in notes: [(title: String, body: String)]) -> [Double] {
        let wanted = Set(words(query))
        guard !wanted.isEmpty else { return notes.map { _ in 0 } }
        let hits = notes.map { note -> [String: Double] in
            let inTitle = matcher(note.title), inBody = matcher(note.body)
            return wanted.reduce(into: [:]) { result, word in
                let weight = (inTitle(word) ? 2.0 : 0) + (inBody(word) ? 1 : 0)
                if weight > 0 { result[word] = weight }
            }
        }
        var spread: [String: Double] = [:]
        for word in hits.flatMap(\.keys) { spread[word, default: 0] += 1 }
        return hits.map { $0.reduce(0) { $0 + $1.value * log(Double(notes.count + 1) / (spread[$1.key]! + 0.5)) } }
    }

    /// Bao nhiêu phần chữ của câu trích có trong bài, từ 0 đến 1.
    static func overlap(of quote: String, with text: String) -> Double {
        let wanted = Set(words(quote))
        guard !wanted.isEmpty else { return 0 }
        let has = matcher(text)
        return Double(wanted.filter(has).count) / Double(wanted.count)
    }

    /// Phần của bài liên quan tới câu hỏi nhất, giữ nguyên thứ tự và nằm trong giới hạn. Bài ngắn thì trả về cả bài.
    static func excerpt(_ body: String, for query: String, limit: Int) -> String {
        guard body.count > limit else { return body }
        let pieces = body.components(separatedBy: "\n").flatMap { $0.count > 200 ? split($0) : [$0] }
        let points = scores(query: query, in: pieces.map { ("", $0) })
        var chosen = Set<Int>(), left = limit
        func take(_ index: Int) {
            guard pieces.indices.contains(index), !chosen.contains(index), pieces[index].count + 3 <= left else { return }
            chosen.insert(index)
            left -= pieces[index].count + 3
        }
        // Câu khớp trước, rồi tới câu liền kề để đủ ý.
        for (index, _) in points.enumerated().filter({ $0.element > 0 }).sorted(by: { ($0.element, $1.offset) > ($1.element, $0.offset) }) {
            take(index); take(index + 1); take(index - 1)
        }
        guard !chosen.isEmpty else { return String(body.prefix(limit)) }
        var result = "", last = -1
        for index in chosen.sorted() {
            result += (index == last + 1 ? (last < 0 ? "" : "\n") : "\n…\n") + pieces[index]
            last = index
        }
        return result.trimmingCharacters(in: .newlines)
    }

    /// Có số nào không nằm trong nguồn không. Mô hình nhỏ hay tự cộng, tự nhân rồi ra số sai.
    static func inventsNumbers(_ text: String, from source: String) -> Bool {
        let pattern = #"(\d+(?:[.,:/]\d+)*)"#
        return !Set(matches(pattern, in: text)).isSubset(of: Set(matches(pattern, in: source)))
    }

    /// Cắt bài thành các khúc không quá giới hạn, ưu tiên cắt ở cuối dòng.
    static func pieces(_ body: String, limit: Int) -> [String] {
        var result: [String] = [], current = ""
        for line in body.components(separatedBy: "\n") {
            var rest = Substring(line)
            repeat {
                let part = rest.prefix(limit)
                rest = rest.dropFirst(part.count)
                if !current.isEmpty, current.count + part.count + 1 > limit { result.append(current); current = "" }
                current += (current.isEmpty ? "" : "\n") + part
            } while !rest.isEmpty
        }
        return current.isEmpty ? result : result + [current]
    }

    /// Chữ viết liền có thể bị tách khác nhau tuỳ câu, nên với chúng chỉ cần chuỗi xuất hiện trong bài.
    private static func matcher(_ text: String) -> (String) -> Bool {
        let list = Set(words(text)), whole = plain(text)
        return { word in list.contains(word) || (isUnspaced(word) && whole.contains(word)) }
    }

    private static func isUnspaced(_ text: String) -> Bool { text.unicodeScalars.contains { $0.value >= 0x0E00 } }

    /// Dấu vân tay ổn định giữa các lần chạy, để biết bản gấp còn khớp nội dung không.
    static func fingerprint(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }

    static func plain(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "d")
    }

    static func words(_ text: String) -> [String] {
        plain(text).components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(.nonBaseCharacters)).flatMap { run -> [String] in
            // Trung, Nhật, Thái viết liền nên phải nhờ hệ thống tách từ.
            guard isUnspaced(run) else { return run.count > 1 ? [run] : [] }
            let tokenizer = NLTokenizer(unit: .word)
            tokenizer.string = run
            return tokenizer.tokens(for: run.startIndex..<run.endIndex).map { String(run[$0]) }
        }
    }

    private static func split(_ text: String) -> [String] {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        return tokenizer.tokens(for: text.startIndex..<text.endIndex)
            .map { text[$0].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func matches(_ pattern: String, in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    private static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }
}
