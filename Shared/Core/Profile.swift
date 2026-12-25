import Foundation

/// Câu trả lời khảo sát lần đầu. Mỗi câu đều đổi một điều cụ thể trong app; nằm trên máy và sửa lại được.
struct Profile: Codable, Equatable {
    enum Topic: String, Codable, CaseIterable, Identifiable {
        case work, study, todo, idea, journal
        var id: String { rawValue }

        var name: String {
            switch self {
            case .work: String(localized: "Công việc")
            case .study: String(localized: "Học tập")
            case .todo: String(localized: "Việc cần làm")
            case .idea: String(localized: "Ý tưởng")
            case .journal: String(localized: "Nhật ký")
            }
        }

        /// Trang có sẵn khung để bắt đầu nhanh.
        var templateTitle: String {
            switch self {
            case .work: String(localized: "Biên bản họp")
            case .study: String(localized: "Bài học")
            case .todo: String(localized: "Việc hôm nay")
            case .idea: String(localized: "Ý tưởng mới")
            case .journal: String(localized: "Nhật ký hôm nay")
            }
        }

        var templateBody: String {
            switch self {
            case .work: String(localized: "# Đã bàn\n• \n# Đã chốt\n• \n# Cần làm\n○ ")
            case .study: String(localized: "# Ý chính\n• \n# Chưa hiểu\n• \n# Ôn lại\n○ ")
            case .todo: Array(repeating: NoteText.todo, count: 3).joined(separator: "\n")
            case .idea: String(localized: "# Ý tưởng là gì\n• \n# Vì sao đáng làm\n• \n# Bước đầu tiên\n○ ")
            case .journal: String(localized: "# Hôm nay có gì\n• \n# Biết ơn điều gì\n• \n# Ngày mai\n○ ")
            }
        }
    }

    var topics: [Topic] = []
    /// Buổi hay ghi: 0 sáng, 1 chiều, 2 tối. nil là không cố định.
    var slot: Int?
    var reminds = false
    /// CaptureMode của nút ghi chú mới.
    var capture = "write"

    /// Phút trong ngày do người dùng tự chọn. nil: theo buổi hay ghi.
    var remindAt: Int?

    /// Phút trong ngày để nhắc xem lại việc.
    var reminderTime: Int {
        get { remindAt ?? [8, 13, 20][min(max(slot ?? 0, 0), 2)] * 60 }
        set { remindAt = newValue }
    }
}

extension Habits {
    /// Bắt đầu từ lời người dùng nói, để kế hoạch dùng được ngay ngày đầu. Thói quen thật sẽ dần thay thế.
    mutating func expect(slot: Int?) {
        guard isOn else { return }
        hours = [Double](repeating: 0, count: 24)
        guard let slot, (0...2).contains(slot) else { return }
        let hour = [9, 14, 20][slot]
        hours[hour] = 5
        hours[hour + 1] = 5
    }
}
