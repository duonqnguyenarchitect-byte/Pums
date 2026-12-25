import Foundation
import FoundationModels

@Generable
struct FoldResult {
    @Guide(description: "The key points in the note's language, each one short sentence under 18 words, keeping names and numbers", .maximumCount(5))
    var points: [String]
    @Guide(description: "One sentence under 25 words in the note's language, stating what matters most")
    var gist: String
}

enum Rewrite: Hashable, Identifiable {
    case shorter, formal, friendly, continueWriting, todos, summary, translate(AppLanguage)
    var id: Self { self }

    /// Tóm tắt cả bài đã có cử chỉ gấp lo, nên chỉ dùng cho chữ lấy từ ảnh.
    static let forNotes: [Rewrite] = [.shorter, .formal, .friendly, .continueWriting, .todos]
    static let forPhotos: [Rewrite] = [.summary, .todos]

    var name: String {
        switch self {
        case .shorter: String(localized: "Viết gọn lại")
        case .formal: String(localized: "Trang trọng hơn")
        case .friendly: String(localized: "Thân mật hơn")
        case .continueWriting: String(localized: "Viết tiếp")
        case .todos: String(localized: "Rút việc cần làm")
        case .summary: String(localized: "Tóm tắt")
        case .translate(let language): language.name
        }
    }

    var symbol: String {
        switch self {
        case .shorter: "arrow.down.right.and.arrow.up.left"
        case .formal: "briefcase"
        case .friendly: "bubble"
        case .continueWriting: "text.append"
        case .todos: "checklist"
        case .summary: "text.line.3.summary"
        case .translate: "globe"
        }
    }

    /// Kết quả nối vào cuối bài thay vì thay cả bài.
    var appends: Bool { self == .continueWriting || self == .todos }

    var instruction: String {
        let marks = " Keep names, numbers and the line prefixes (○ ✓ • #). Return only the text, without comments."
        let same = " Write in the same language as the input." + marks
        return switch self {
        case .shorter: "Rewrite the note more concisely and remove repetition." + same
        case .formal: "Rewrite the note in a clear, formal tone." + same
        case .friendly: "Rewrite the note in a warm, natural tone." + same
        case .continueWriting: "Continue the note with two to four sentences in the same voice. Return only the new part." + same
        case .todos: "List the tasks found in the text, one per line, each starting with '○ '. Do not invent tasks." + same
        case .summary: "Summarise the text in three to five short sentences." + same
        case .translate(let language): "Translate the text into natural \(language.english)." + marks
        }
    }
}

/// AI chạy ngay trên máy bằng Foundation Models của Apple: không máy chủ, không khoá API, không phí.
@MainActor
enum Intelligence {
    private static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    /// Cửa sổ ngữ cảnh nhỏ, nên bài dài được chia khúc.
    private static let chunk = 4_500

    /// nil khi sẵn sàng; nếu không, lý do và cách khắc phục.
    static var problem: String? {
        switch model.availability {
        case .available: nil
        case .unavailable(.appleIntelligenceNotEnabled): String(localized: "Bật Apple Intelligence trong Cài đặt để dùng phần này.")
        case .unavailable(.modelNotReady): String(localized: "Máy đang tải mô hình AI. Thử lại sau ít phút.")
        case .unavailable(.deviceNotEligible): String(localized: "Máy này không có Apple Intelligence. Gấp ghi chú vẫn chạy bằng cách chọn câu có sẵn.")
        case .unavailable: String(localized: "Apple Intelligence hiện chưa dùng được.")
        }
    }

    static func message(for error: Error) -> String {
        guard let error = error as? LanguageModelSession.GenerationError else { return String(localized: "Chưa làm được. Thử lại nhé.") }
        return switch error {
        case .exceededContextWindowSize: String(localized: "Ghi chú dài quá. Thử với một đoạn ngắn hơn.")
        case .unsupportedLanguageOrLocale: String(localized: "Apple Intelligence chưa hỗ trợ ngôn ngữ này trên máy. Kiểm tra ngôn ngữ trong Cài đặt.")
        case .guardrailViolation, .refusal: String(localized: "Apple Intelligence từ chối nội dung này.")
        case .rateLimited: String(localized: "Máy đang bận. Thử lại sau giây lát.")
        default: String(localized: "Chưa làm được. Thử lại nhé.")
        }
    }

    /// Gấp bằng AI. Nếu ghi chú đổi trong lúc chờ thì bỏ kết quả.
    static func fold(_ note: Note) async {
        let source = note.fingerprint
        guard problem == nil, note.body.count > 80, !(note.foldedByAI && note.foldedFrom == source) else { return }
        do {
            let text = try await condensed(note.body)
            let session = LanguageModelSession(model: model, instructions:
                "You summarise personal notes. Write in the same language as the note. Use only what the note says.")
            let result = try await session.respond(to: "Title: \(note.title)\n\n\(text)", generating: FoldResult.self).content
            guard note.fingerprint == source, !result.gist.isEmpty else { return }
            note.points = result.points.compactMap(NoteText.readable)
            note.gist = result.gist
            note.foldedFrom = source
            note.foldedByAI = true
        } catch {
            // Bản gấp bằng câu có sẵn vẫn đang hiển thị, nên không cần báo lỗi.
            NSLog("Pums: AI chưa gấp được: %@", error.localizedDescription)
        }
    }

    static func rewrite(_ text: String, as kind: Rewrite) -> LanguageModelSession.ResponseStream<String> {
        LanguageModelSession(model: model, instructions: kind.instruction).streamResponse(to: text)
    }

    static func answer(_ question: String, from notes: [NoteSnapshot]) -> LanguageModelSession.ResponseStream<String> {
        let share = max(600, chunk / max(notes.count, 1))
        let context = notes.map { "[\($0.displayTitle)]\n\($0.body.prefix(share))" }.joined(separator: "\n\n")
        let session = LanguageModelSession(model: model, instructions:
            "Answer the question using only the notes given. Be brief and answer in the language of the question. If the notes do not contain the answer, say so.")
        return session.streamResponse(to: "Notes:\n\(context)\n\nQuestion: \(question)")
    }

    static func plan(_ tasks: [PlanTask], slots: [(Int, String)], habits: Habits) async throws -> PlanResult {
        let list = tasks.map { task in
            let due = task.due.map { ", due " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""
            return "\(task.id). \(task.line.text.prefix(120)) (note: \(task.noteTitle.prefix(40))\(due))"
        }.joined(separator: "\n")
        var habit = habits.peak.map { "Most active from \($0):00 to \(($0 + 2) % 24):00." } ?? "No habits known yet."
        if !habits.favouriteTags.isEmpty { habit += " Often works on: \(habits.favouriteTags.joined(separator: ", "))." }
        let topics = SharedStore.shared.profile().topics
        if !topics.isEmpty { habit += " Mostly writes about: \(topics.map(\.rawValue).joined(separator: ", "))." }
        let session = LanguageModelSession(model: model, instructions:
            "You arrange a person's existing tasks into time slots. Put demanding work when they are most active, group related tasks, keep the load balanced and respect due times. Never invent tasks. Write the note in \(AppLanguage.current.english).")
        return try await session.respond(to: """
            Habits: \(habit)
            Slots:
            \(slots.map { "\($0.0). \($0.1)" }.joined(separator: "\n"))
            Tasks:
            \(list)
            """, generating: PlanResult.self).content
    }

    private static func condensed(_ text: String) async throws -> String {
        guard text.count > chunk else { return text }
        var parts: [String] = []
        var rest = Substring(text)
        while !rest.isEmpty {
            let piece = rest.prefix(chunk)
            rest = rest.dropFirst(piece.count)
            let session = LanguageModelSession(model: model, instructions: "Summarise this passage in at most three sentences, in the same language. Keep names and numbers.")
            parts.append(try await session.respond(to: String(piece)).content)
        }
        return String(parts.joined(separator: "\n").prefix(chunk))
    }
}
