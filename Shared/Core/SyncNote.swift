import Foundation

/// Nội dung một ghi chú khi đi qua iCloud. Mọi trường nằm chung trong một gói mã hoá, nên thêm trường mới không phải sửa lược đồ CloudKit.
/// Trường thêm về sau phải để tuỳ chọn, vì máy khác có thể còn chạy bản cũ.
struct SyncNote: Codable, Equatable {
    var title: String
    var body: String
    var created: Date
    var updated: Date
    var paper: String
    var pinned: Bool
    var locked: Bool
    var trashedAt: Date?
    var reminder: Date?
    var points: [String]
    var gist: String
    var foldedFrom: String
    var foldedByAI: Bool

    /// Khoá xếp theo thứ tự cố định, để cùng nội dung luôn ra cùng dấu vân tay.
    var data: Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)) ?? Data()
    }

    var mark: String { NoteText.fingerprint(String(decoding: data, as: UTF8.self)) }

    init?(data: Data) {
        guard let note = try? JSONDecoder().decode(SyncNote.self, from: data) else { return nil }
        self = note
    }

    init(title: String, body: String, created: Date, updated: Date, paper: String, pinned: Bool, locked: Bool, trashedAt: Date?, reminder: Date?,
         points: [String], gist: String, foldedFrom: String, foldedByAI: Bool) {
        self.title = title
        self.body = body
        self.created = created
        self.updated = updated
        self.paper = paper
        self.pinned = pinned
        self.locked = locked
        self.trashedAt = trashedAt
        self.reminder = reminder
        self.points = points
        self.gist = gist
        self.foldedFrom = foldedFrom
        self.foldedByAI = foldedByAI
    }
}

/// Hai máy cùng sửa một ghi chú thì giữ bản nào.
struct SyncChoice: Equatable {
    var takesRemote: Bool
    /// Bản thua còn chữ mà bản thắng không có thì cất thành ghi chú riêng, để không bao giờ mất chữ.
    var keepsCopy: Bool

    init(local: SyncNote, remote: SyncNote, isLocalChanged: Bool) {
        guard isLocalChanged else {
            takesRemote = true
            keepsCopy = false
            return
        }
        takesRemote = remote.updated > local.updated
        let (winner, loser) = takesRemote ? (remote, local) : (local, remote)
        keepsCopy = !winner.body.contains(loser.body.trimmingCharacters(in: .whitespacesAndNewlines))
            && !loser.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
