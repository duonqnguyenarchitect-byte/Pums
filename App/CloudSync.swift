import CloudKit
import SwiftData
import SwiftUI
import UserNotifications

/// Đồng bộ ghi chú qua kho iCloud riêng của người dùng, thuộc Pro.
/// Kho trên máy luôn là bản chính. Không dùng cách đồng bộ có sẵn của SwiftData, vì cách đó xoá sạch ghi chú trên máy khi người dùng đăng xuất iCloud.
@MainActor @Observable
final class CloudSync: CKSyncEngineDelegate {
    static let shared = CloudSync()

    enum Status { case checking, ready, signedOut, unavailable, full, otherAccount }

    /// Lần gửi hoặc nhận gần nhất của một ghi chú, để biết ở máy này đã sửa gì từ đó.
    private struct Mark: Codable {
        var text: String
        var blobs: String
        /// Phần CloudKit cần để nhận ra bản ghi cũ.
        var system: Data
    }

    private struct Saved: Codable {
        var engine: CKSyncEngine.State.Serialization?
        var user: String?
        var marks: [String: Mark] = [:]
        /// Đã xoá hẳn ở máy này mà iCloud chưa biết.
        var gone: Set<String> = []
    }

    private(set) var status = Status.checking
    private(set) var lastSync: Date?
    var isOn = UserDefaults.standard.object(forKey: "cloudSync") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isOn, forKey: "cloudSync")
            if isOn, status == .otherAccount { status = .checking }
        }
    }

    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private var saved: Saved
    /// Nội dung đã đưa cho CloudKit mà chưa biết kết quả.
    @ObservationIgnored private var sending: [String: (text: String, blobs: String)] = [:]
    /// Chữ vừa nhận từ iCloud, để trang viết không tưởng là người dùng vừa gõ.
    @ObservationIgnored private var received: [UUID: String] = [:]

    private static let zone = CKRecordZone.ID(zoneName: "Notes")
    private static let file = URL.applicationSupportDirectory.appending(path: "cloud.json")
    private static let assets = URL.temporaryDirectory.appending(path: "cloud", directoryHint: .isDirectory)

    private init() {
        saved = (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    var text: String {
        guard Pro.shared.isActive else { return String(localized: "Ghi chú chỉ lưu trên máy này.") }
        return switch status {
        case .otherAccount: String(localized: "Tài khoản iCloud đã đổi nên đồng bộ tạm tắt. Bật lại để đưa ghi chú lên tài khoản này.")
        case _ where !isOn: String(localized: "Ghi chú chỉ lưu trên máy này.")
        case .checking: String(localized: "Đang kiểm tra iCloud")
        case .signedOut: String(localized: "Đăng nhập iCloud trong Cài đặt để đồng bộ. Ghi chú vẫn lưu trên máy này.")
        case .unavailable: String(localized: "iCloud tạm thời chưa dùng được. Ghi chú vẫn lưu trên máy này.")
        case .full: String(localized: "iCloud của bạn đã đầy nên chưa đồng bộ hết. Ghi chú vẫn lưu trên máy này.")
        case .ready:
            if let lastSync { String(localized: "Đồng bộ iCloud lúc \(lastSync.formatted(date: .omitted, time: .shortened))") }
            else { String(localized: "iCloud đang bật") }
        }
    }

    // MARK: Bật và tắt

    /// Gọi khi mở app, khi Pro hay nút bật tắt thay đổi. Hết Pro thì chỉ ngừng đồng bộ; ghi chú trên máy và trên iCloud giữ nguyên.
    func update() async {
        guard AppInfo.usesCloud else { return }
        guard Pro.shared.isActive, isOn else { stop(); return }
        if engine == nil {
            try? FileManager.default.removeItem(at: Self.assets)
            let isFirst = saved.engine == nil
            engine = CKSyncEngine(.init(database: CKContainer(identifier: AppInfo.cloudContainer).privateCloudDatabase,
                                        stateSerialization: saved.engine, delegate: self))
            if isFirst { engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))]) }
        }
        notice()
        let account = try? await CKContainer(identifier: AppInfo.cloudContainer).accountStatus()
        guard engine != nil else { return }
        switch account {
        case .available: if status != .full { status = .ready }
        case .noAccount, .restricted: status = .signedOut
        default: status = .unavailable
        }
    }

    /// Hỏi iCloud ngay khi mở app, không đợi thông báo ngầm.
    func fetch() async { try? await engine?.fetchChanges() }

    private func stop() {
        guard let old = engine else { return }
        engine = nil
        sending = [:]
        Task { await old.cancelOperations() }
    }

    /// Đổi tài khoản, hoặc người dùng xoá dữ liệu Pums trong iCloud: không tự đẩy ghi chú lên lại, chờ người dùng bật.
    private func pause(_ reason: Status) {
        stop()
        saved = Saved()
        isOn = false
        status = reason
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: Self.file, options: .atomic)
        } catch {
            NSLog("Pums: chưa lưu được trạng thái iCloud: %@", error.localizedDescription)
        }
    }

    // MARK: Thay đổi ở máy này

    /// So ghi chú với lần đồng bộ trước rồi xếp hàng những gì đã đổi. nil: xem mọi ghi chú.
    func notice(only names: Set<String>? = nil) {
        guard let engine, let notes = try? Library.context.fetch(FetchDescriptor<Note>()) else { return }
        var changes: [CKSyncEngine.PendingRecordZoneChange] = saved.gone.map { .deleteRecord(Self.record($0)) }
        for note in notes where names?.contains(note.id.uuidString) ?? true {
            let name = note.id.uuidString
            if !note.isBlank, isChanged(note) { changes.append(.saveRecord(Self.record(name))) }
        }
        let waiting = Set(engine.state.pendingRecordZoneChanges)
        changes.removeAll(where: waiting.contains)
        if !changes.isEmpty { engine.state.add(pendingRecordZoneChanges: changes) }
    }

    /// Ghi chú bị xoá hẳn ở máy này. Chỉ những lần xoá báo qua đây mới xoá trên iCloud, nên kho trên máy có hỏng cũng không kéo theo iCloud.
    func forget(_ id: UUID) {
        let name = id.uuidString
        guard saved.marks[name] != nil || sending[name] != nil else { return }
        saved.gone.insert(name)
        save()
    }

    /// Chữ đang có trong ghi chú là chữ vừa nhận từ iCloud, không phải người dùng gõ.
    func hasJustReceived(_ note: Note) -> Bool { received[note.id] == note.fingerprint }

    private func isChanged(_ note: Note) -> Bool {
        guard let mark = saved.marks[note.id.uuidString] else { return true }
        return mark.text != note.synced.mark || mark.blobs != note.blobs.mark
    }

    private static func record(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zone) }

    // MARK: Gửi

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard syncEngine === engine else { return nil }
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { [weak self] id in await self?.outgoing(id) }
    }

    private func outgoing(_ id: CKRecord.ID) -> CKRecord? {
        let name = id.recordName
        guard let key = UUID(uuidString: name), let note = Library.note(key), !note.isBlank, !saved.gone.contains(name) else {
            engine?.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
            return nil
        }
        let mark = saved.marks[name], content = note.synced, blobs = note.blobs
        let record = mark.flatMap { Self.restore($0.system) } ?? CKRecord(recordType: "Note", recordID: id)
        let data = content.data
        do {
            // Bản ghi CloudKit chỉ chứa được 1 MB, bài rất dài thì đi bằng tệp.
            if data.count < 500_000 {
                record.encryptedValues["content"] = data
                record["contentFile"] = nil as CKAsset?
            } else {
                record.encryptedValues["content"] = nil as Data?
                record["contentFile"] = try Self.asset(data, "\(name)-content")
            }
            // Ảnh nặng, nên chỉ gửi lại khi ảnh đổi.
            if mark?.blobs != blobs.mark {
                record["drawing"] = try blobs.drawing.map { try Self.asset($0, "\(name)-drawing") }
                let photos = try blobs.photos.enumerated().map { try Self.asset($1, "\(name)-photo-\($0)") }
                record["photos"] = photos.isEmpty ? nil : photos
            }
        } catch {
            NSLog("Pums: chưa chuẩn bị được ghi chú cho iCloud: %@", error.localizedDescription)
            engine?.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
            return nil
        }
        sending[name] = (content.mark, blobs.mark)
        return record
    }

    private static func asset(_ data: Data, _ name: String) throws -> CKAsset {
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let url = assets.appending(path: name)
        try data.write(to: url, options: .atomic)
        return CKAsset(fileURL: url)
    }

    // MARK: Nhận

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        // Bộ đồng bộ cũ có thể còn báo tin sau khi đã tắt.
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let event): saved.engine = event.stateSerialization
        case .accountChange(let event): changeAccount(event.changeType)
        case .fetchedDatabaseChanges(let event):
            for deletion in event.deletions where deletion.zoneID == Self.zone {
                if deletion.reason == .encryptedDataReset { rebuild(); notice() } else { pause(.ready) }
            }
        case .fetchedRecordZoneChanges(let event):
            for change in event.modifications { receive(change.record) }
            for change in event.deletions { remove(change.recordID.recordName) }
            if !event.modifications.isEmpty || !event.deletions.isEmpty { Library.sync() }
        case .sentRecordZoneChanges(let event): finish(event)
        case .didFetchChanges, .didSendChanges: lastSync = .now
        default: break
        }
        save()
    }

    private func changeAccount(_ change: CKSyncEngine.Event.AccountChange.ChangeType) {
        switch change {
        case .signIn(let user):
            guard saved.user == nil || saved.user == user.recordName else { pause(.otherAccount); return }
            saved.user = user.recordName
            status = .ready
            engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
            notice()
        case .signOut:
            // Ghi chú ở lại trên máy. Đăng nhập lại cùng tài khoản thì so lại từ đầu.
            saved.marks = [:]
            status = .signedOut
        case .switchAccounts: pause(.otherAccount)
        @unknown default: break
        }
    }

    private func rebuild() {
        saved.marks = [:]
        engine?.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zone))])
    }

    private func finish(_ event: CKSyncEngine.Event.SentRecordZoneChanges) {
        var again = Set<String>(), lostZone = false
        for record in event.savedRecords {
            let name = record.recordID.recordName
            guard let sent = sending.removeValue(forKey: name) else { continue }
            saved.marks[name] = Mark(text: sent.text, blobs: sent.blobs, system: Self.archive(record))
            // Trong lúc gửi, người dùng có thể đã viết thêm.
            again.insert(name)
        }
        if !event.savedRecords.isEmpty, status == .full { status = .ready }
        for failure in event.failedRecordSaves {
            let name = failure.record.recordID.recordName
            sending[name] = nil
            switch failure.error.code {
            case .serverRecordChanged:
                if let record = failure.error.serverRecord, receive(record) { again.insert(name) }
            case .zoneNotFound: lostZone = true
            case .userDeletedZone:
                pause(.ready)
                return
            case .unknownItem:
                // Máy khác đã xoá hẳn, nhưng ở đây còn sửa tiếp: giữ lại.
                saved.marks[name] = nil
                again.insert(name)
            case .quotaExceeded: status = .full
            default: NSLog("Pums: iCloud chưa nhận ghi chú: %@", failure.error.localizedDescription)
            }
        }
        for id in event.deletedRecordIDs { drop(id.recordName) }
        for (id, error) in event.failedRecordDeletes where [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code) { drop(id.recordName) }
        if event.failedRecordSaves.contains(where: { $0.error.code == .serverRecordChanged }) { Library.sync() }
        if lostZone {
            rebuild()
            notice()
        } else if !again.isEmpty {
            notice(only: again)
        }
    }

    private func drop(_ name: String) {
        saved.gone.remove(name)
        saved.marks[name] = nil
    }

    /// false khi chưa đọc được bản ghi.
    @discardableResult
    private func receive(_ record: CKRecord) -> Bool {
        let name = record.recordID.recordName
        guard record.recordType == "Note", let id = UUID(uuidString: name), !saved.gone.contains(name), let remote = Self.content(of: record) else { return false }
        guard let blobs = Blobs(record) else {
            NSLog("Pums: chưa đọc được ảnh từ iCloud")
            return false
        }
        if let note = Library.note(id) {
            let local = note.synced, mine = note.blobs, mark = saved.marks[name]
            if local != remote || mine.mark != blobs.mark {
                let choice = SyncChoice(local: local, remote: remote, isLocalChanged: isChanged(note))
                let isMineNew = mine.mark != mark?.blobs, isRemoteNew = blobs.mark != mark?.blobs
                // Chỉ một máy đổi ảnh thì lấy ảnh máy đó, dù chữ lấy của máy kia.
                let isBoth = isMineNew && isRemoteNew && mine.mark != blobs.mark
                let takesBlobs = isBoth ? choice.takesRemote : isRemoteNew
                let loser = choice.takesRemote ? mine : blobs
                if choice.keepsCopy || isBoth && !loser.isEmpty {
                    let copy = Note()
                    copy.take(choice.takesRemote ? local : remote)
                    (copy.drawing, copy.photos) = (loser.drawing, loser.photos)
                    copy.reminder = nil
                    Library.context.insert(copy)
                }
                if choice.takesRemote { note.take(remote) }
                if takesBlobs { (note.drawing, note.photos) = (blobs.drawing, blobs.photos) }
                // Một trong hai máy vừa khoá thì giữ khoá.
                if isLockedByConflict(local, remote, mark) { note.locked = true }
                received[id] = note.fingerprint
                remind(note)
            }
        } else {
            let note = Note()
            note.id = id
            note.take(remote)
            (note.drawing, note.photos) = (blobs.drawing, blobs.photos)
            Library.context.insert(note)
            remind(note)
        }
        saved.marks[name] = Mark(text: remote.mark, blobs: blobs.mark, system: Self.archive(record))
        return true
    }

    /// Máy này chưa sửa gì thì mở khoá ở máy kia được nhận như thường; cả hai cùng sửa thì khoá thắng.
    private func isLockedByConflict(_ local: SyncNote, _ remote: SyncNote, _ mark: Mark?) -> Bool {
        mark?.text != local.mark && (local.locked || remote.locked)
    }

    private func remove(_ name: String) {
        guard let id = UUID(uuidString: name), let note = Library.note(id) else { drop(name); return }
        // Đang mở hoặc còn sửa chưa gửi thì giữ lại, và sẽ được gửi lên như ghi chú mới.
        let keeps = isChanged(note) || Router.shared.path.contains(id)
        drop(name)
        guard !keeps else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [name])
        Library.context.delete(note)
    }

    /// Lời nhắc đặt ở máy kia cũng kêu ở đây, nhưng không tự hiện bảng xin quyền.
    private func remind(_ note: Note) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [note.id.uuidString])
        guard let date = note.reminder, date > .now, note.trashedAt == nil else { return }
        Task { if await DailyReminder.isAllowed() { _ = await Reminder.set(note, at: date) } }
    }

    // MARK: Đọc và cất bản ghi

    private static func content(of record: CKRecord) -> SyncNote? {
        if let data = record.encryptedValues["content"] as? Data { return SyncNote(data: data) }
        guard let url = (record["contentFile"] as? CKAsset)?.fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return SyncNote(data: data)
    }

    private static func archive(_ record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    private static func restore(_ data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }
}

/// Ảnh và hình vẽ của một ghi chú.
private struct Blobs {
    var drawing: Data?
    var photos: [Data]
    var isEmpty: Bool { drawing == nil && photos.isEmpty }

    /// Ảnh sửa xong gần như luôn đổi số byte, nên so kích thước là đủ và không phải đọc hết ảnh.
    var mark: String { "\(drawing?.count ?? -1);" + photos.map { String($0.count) }.joined(separator: ",") }

    init(drawing: Data?, photos: [Data]) {
        self.drawing = drawing
        self.photos = photos
    }

    /// nil khi có tệp chưa tải được, để không nhầm thành ghi chú không còn ảnh.
    init?(_ record: CKRecord) {
        do {
            drawing = try (record["drawing"] as? CKAsset).map(Self.read)
            photos = try (record["photos"] as? [CKAsset] ?? []).map(Self.read)
        } catch {
            return nil
        }
    }

    private static func read(_ asset: CKAsset) throws -> Data {
        guard let url = asset.fileURL else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: url)
    }
}

private extension Note {
    var blobs: Blobs { Blobs(drawing: drawing, photos: photos) }

    var synced: SyncNote {
        SyncNote(title: title, body: body, created: created, updated: updated, paper: paperRaw, pinned: pinned, locked: locked,
                 trashedAt: trashedAt, reminder: reminder, points: points, gist: gist, foldedFrom: foldedFrom, foldedByAI: foldedByAI)
    }

    func take(_ content: SyncNote) {
        title = content.title
        body = content.body
        created = content.created
        updated = content.updated
        paperRaw = content.paper
        pinned = content.pinned
        locked = content.locked
        trashedAt = content.trashedAt
        reminder = content.reminder
        points = content.points
        gist = content.gist
        foldedFrom = content.foldedFrom
        foldedByAI = content.foldedByAI
    }
}
