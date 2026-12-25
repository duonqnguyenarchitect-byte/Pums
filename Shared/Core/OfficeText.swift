import Compression
import Foundation

/// Lấy chữ từ Word (.docx) và PowerPoint (.pptx). iOS không đọc sẵn hai định dạng này,
/// nhưng bản chất chúng là ZIP chứa XML.
enum OfficeText {
    static func read(_ data: Data) -> String? {
        let zip = Zip(data)
        let names = zip.names
        let parts: [String]
        if names.contains("word/document.xml") {
            parts = ["word/document.xml"]
        } else {
            parts = names.filter { $0.hasPrefix("ppt/slides/slide") && $0.hasSuffix(".xml") }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        guard !parts.isEmpty else { return nil }
        let text = parts.compactMap { zip.file($0) }.map { ParagraphParser().parse($0) }.joined(separator: "\n\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// w: là Word, a: là PowerPoint; cả hai dùng p cho đoạn và t cho chữ.
private final class ParagraphParser: NSObject, XMLParserDelegate {
    private var result = ""
    private var isText = false

    func parse(_ data: Data) -> String {
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
        return result
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "w:t", "a:t": isText = true
        case "w:tab": result += "\t"
        case "w:br", "a:br": result += "\n"
        case "w:numPr": result += NoteText.bullet
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if isText { result += string } }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "w:t" || name == "a:t" { isText = false }
        if name == "w:p" || name == "a:p" { result += "\n" }
    }
}

/// Bộ đọc ZIP tối thiểu, chỉ đọc. Mọi vị trí đều được kiểm tra vì tệp đến từ bên ngoài.
struct Zip {
    private struct Entry { var method: Int, packed: Int, size: Int, offset: Int }
    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]
    /// Chặn tệp nén độc hại bung ra quá lớn.
    private static let limit = 64 << 20

    var names: [String] { Array(entries.keys) }

    init(_ data: Data) {
        bytes = [UInt8](data)
        guard bytes.count >= 22,
              let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1).first(where: { number($0, 4) == 0x0605_4b50 }),
              let count = number(end + 10, 2), var at = number(end + 16, 4) else { return }
        for _ in 0..<count {
            guard number(at, 4) == 0x0201_4b50, let method = number(at + 10, 2), let packed = number(at + 20, 4), let size = number(at + 24, 4),
                  let nameLength = number(at + 28, 2), let extra = number(at + 30, 2), let comment = number(at + 32, 2),
                  let offset = number(at + 42, 4), at + 46 + nameLength <= bytes.count else { return }
            let name = String(decoding: bytes[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            entries[name] = Entry(method: method, packed: packed, size: size, offset: offset)
            at += 46 + nameLength + extra + comment
        }
    }

    func file(_ name: String) -> Data? {
        guard let entry = entries[name], entry.size <= Self.limit, number(entry.offset, 4) == 0x0403_4b50,
              let nameLength = number(entry.offset + 26, 2), let extra = number(entry.offset + 28, 2) else { return nil }
        let start = entry.offset + 30 + nameLength + extra
        guard start + entry.packed <= bytes.count else { return nil }
        let packed = Array(bytes[start..<(start + entry.packed)])
        if entry.method == 0 { return Data(packed) }
        guard entry.method == 8, entry.size > 0, !packed.isEmpty else { return nil }
        var output = [UInt8](repeating: 0, count: entry.size)
        let written = compression_decode_buffer(&output, entry.size, packed, packed.count, nil, COMPRESSION_ZLIB)
        return written == entry.size ? Data(output) : nil
    }

    private func number(_ at: Int, _ length: Int) -> Int? {
        guard at >= 0, at + length <= bytes.count else { return nil }
        return (0..<length).reduce(0) { $0 | Int(bytes[at + $1]) << (8 * $1) }
    }
}
