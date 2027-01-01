import XCTest
@testable import PumsCore

final class SyncTests: XCTestCase {
    private func note(_ body: String, at seconds: Double = 0) -> SyncNote {
        SyncNote(title: "Nhà", body: body, created: Date(timeIntervalSinceReferenceDate: 0.1), updated: Date(timeIntervalSinceReferenceDate: seconds),
                 paper: "den", pinned: false, locked: false, trashedAt: nil, reminder: nil, points: [], gist: "", foldedFrom: "", foldedByAI: false)
    }

    /// Dấu vân tay phải y nguyên sau khi đi qua iCloud, nếu không hai máy cứ gửi qua gửi lại mãi.
    func testMarkSurvivesRoundTrip() throws {
        var one = note("○ Hỏi giá đá\n“Bếp” 42 triệu 🪨", at: 820_000_000.123_456)
        one.reminder = Date(timeIntervalSinceReferenceDate: 820_000_000.1)
        let back = try XCTUnwrap(SyncNote(data: one.data))
        XCTAssertEqual(back, one)
        XCTAssertEqual(back.mark, one.mark)
        one.pinned = true
        XCTAssertNotEqual(back.mark, one.mark)
        XCTAssertNil(SyncNote(data: Data("hỏng".utf8)))
    }

    func testChoice() {
        // Máy này không sửa gì thì cứ nhận, dù giờ ghi cũ hơn.
        XCTAssertEqual(choice(note("cũ", at: 5), note("mới", at: 1), changed: false), [true, false])
        // Cả hai cùng sửa: bản sau cùng thắng, bản kia được cất lại.
        XCTAssertEqual(choice(note("mua đá", at: 1), note("mua gỗ", at: 2)), [true, true])
        XCTAssertEqual(choice(note("mua đá", at: 2), note("mua gỗ", at: 1)), [false, true])
        // Bản thắng đã có đủ chữ của bản thua thì không cất thêm.
        XCTAssertEqual(choice(note("mua đá", at: 1), note("mua đá và gỗ", at: 2)), [true, false])
        XCTAssertEqual(choice(note(" \n", at: 1), note("mua gỗ", at: 2)), [true, false])
    }

    private func choice(_ local: SyncNote, _ remote: SyncNote, changed: Bool = true) -> [Bool] {
        let choice = SyncChoice(local: local, remote: remote, isLocalChanged: changed)
        return [choice.takesRemote, choice.keepsCopy]
    }
}
