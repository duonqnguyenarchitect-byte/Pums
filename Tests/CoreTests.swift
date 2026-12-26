import XCTest
@testable import PumsCore

final class CoreTests: XCTestCase {
    let body = "# Đi chợ\n○ Mua gạo nếp #tet\n✓ Lá dong\n• Đậu xanh\nXem [[Công thức]] nhé"

    func testLinesHaveKinds() {
        XCTAssertEqual(NoteText.lines(body).map(\.kind),
                       [.heading, .todo(done: false), .todo(done: true), .bullet, .text])
    }

    func testTagsIgnoreHeadingsAndKeepVietnamese() {
        XCTAssertEqual(NoteText.tags(in: "# Tiêu đề\n#Tết và #công-việc, a#b, #tết"), ["tết", "công-việc"])
    }

    func testLinks() { XCTAssertEqual(NoteText.links(in: body), ["Công thức"]) }

    func testSetDoneAtIndex() {
        let changed = NoteText.setDone(body, index: 1, text: "Mua gạo nếp #tet", done: true)
        XCTAssertTrue(changed.contains("✓ Mua gạo nếp"))
        XCTAssertEqual(NoteText.setDone(changed, index: 1, text: "Mua gạo nếp #tet", done: false), body)
    }

    func testSetDoneFollowsMovedLineAndIgnoresMissing() {
        XCTAssertTrue(NoteText.setDone("mới\n" + body, index: 1, text: "Mua gạo nếp #tet", done: true).contains("✓ Mua gạo"))
        XCTAssertEqual(NoteText.setDone(body, index: 1, text: "không có", done: true), body)
    }

    func testMarkdown() {
        XCTAssertEqual(NoteText.markdown(title: "T", body: "○ a\n✓ b\n• c\n# d"), "# T\n\n- [ ] a\n- [x] b\n- c\n## d")
    }

    func testExtractKeepsOrderAndLimit() {
        let text = "Bếp mở về phía đông. Trời đẹp. Bếp cần cửa sổ phía đông. Tôi đi ngủ. Bếp phía đông có nắng sớm."
        let result = NoteText.extract(text, limit: 2)
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result.first, "Bếp mở về phía đông.")
        XCTAssertEqual(NoteText.extract("", limit: 3), [])
    }

    func testKeyPointsSkipTagsAndRelatedLinks() {
        XCTAssertEqual(NoteText.extract("○ Mua gạo nếp #tet\nXem [[Công thức]] nhé\nLiên quan: [[Ý tưởng]], [[Tết]]\n#đọc #dự-án", limit: 9),
                       ["Mua gạo nếp", "Xem Công thức nhé"])
        XCTAssertEqual(NoteText.readable("Gặp #linh lúc 9 giờ"), "Gặp #linh lúc 9 giờ")
        XCTAssertEqual(NoteText.readable("Cần mua:"), "Cần mua:")
        XCTAssertNil(NoteText.readable("[[Ý tưởng]]"))
        XCTAssertNil(NoteText.readable("  "))
    }

    func testGiftCodes() throws {
        XCTAssertEqual(GiftCode.years.count, 50)
        XCTAssertEqual(GiftCode.lifetimes.count, 50)
        XCTAssertTrue(GiftCode.years.isDisjoint(with: GiftCode.lifetimes))
        XCTAssertEqual(GiftCode.grouped(" abcd efgh-2345"), "ABCD-EFGH-2345")
        XCTAssertNil(GiftCode.find("AAAA-AAAA-AAAA-AAAA"))
        let year = "ABCD-EFGH-JKMN-PQRS", other = "BBBB-EFGH-JKMN-PQRS", life = "CCCC-EFGH-JKMN-PQRS"
        XCTAssertEqual(GiftCode.find("abcdefghjkmnpqrs", years: [GiftCode.fingerprint(year)], lifetimes: []), .year)

        var gift = Gift()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(gift.isActive(at: start))
        XCTAssertEqual(gift.redeem(year, kind: nil, at: start), .wrong)
        XCTAssertEqual(gift.redeem(year, kind: .year, at: start), .added)
        XCTAssertEqual(gift.redeem(year.lowercased(), kind: .year, at: start), .used)
        XCTAssertTrue(gift.isActive(at: start.addingTimeInterval(364 * 86_400)))
        XCTAssertFalse(gift.isActive(at: start.addingTimeInterval(367 * 86_400)))
        XCTAssertEqual(gift.redeem(other, kind: .year, at: start), .added)
        XCTAssertTrue(gift.isActive(at: start.addingTimeInterval(729 * 86_400)))
        XCTAssertEqual(gift.redeem(life, kind: .lifetime, at: start), .added)
        XCTAssertTrue(gift.isActive(at: .distantFuture))
        XCTAssertEqual(gift.redeem("DDDD-EFGH-JKMN-PQRS", kind: .year, at: start), .alreadyLifetime)
        XCTAssertEqual(try JSONDecoder().decode(Gift.self, from: JSONEncoder().encode(gift)), gift)
    }

    func testScoreIgnoresDiacritics() {
        XCTAssertGreaterThan(NoteText.score(query: "dau xanh", title: "", body: body), 0.9)
        XCTAssertEqual(NoteText.score(query: "máy bay", title: "Chợ", body: "rau"), 0)
    }

    func testScoreWorksWithoutSpacesBetweenWords() {
        XCTAssertGreaterThan(NoteText.score(query: "会議", title: "", body: "明日の会議は十時からです"), 0.9)
        XCTAssertGreaterThan(NoteText.score(query: "ประชุม", title: "", body: "พรุ่งนี้มีประชุมตอนเช้า"), 0.9)
        XCTAssertGreaterThan(NoteText.score(query: "회의", title: "회의 메모", body: ""), 0.9)
    }

    func testRareWordsOutweighCommonOnes() {
        let notes = [("Họp", "Chị Mai hỏi gì, dặn gì thì ghi lại"), ("Căn hộ chị Linh", "Bếp mở về phía đông"), ("Chợ", "Chị bán rau dặn gì đó"), ("Phim", "Tối nay")]
        let scores = NoteText.scores(query: "Hôm trước chị Linh dặn gì?", in: notes)
        XCTAssertEqual(scores.firstIndex(of: scores.max()!), 1)
        XCTAssertEqual(scores[3], 0)
        XCTAssertGreaterThan(NoteText.scores(query: "bếp", in: [("", "Bếp")])[0], 0)
        XCTAssertEqual(NoteText.scores(query: "?", in: notes), [0, 0, 0, 0])
    }

    func testExcerptFindsTheAnswerDeepInALongNote() {
        let filler = (1...80).map { "Dòng số \($0) nói chuyện khác" }
        let long = (filler + ["Giá đá xám là 3 triệu một mét"] + filler).joined(separator: "\n")
        let excerpt = NoteText.excerpt(long, for: "giá đá", limit: 400)
        XCTAssertTrue(excerpt.contains("3 triệu"))
        XCTAssertLessThanOrEqual(excerpt.count, 400)
        XCTAssertEqual(NoteText.excerpt("Ngắn", for: "giá", limit: 400), "Ngắn")
        XCTAssertEqual(NoteText.excerpt(long, for: "xyz", limit: 50), String(long.prefix(50)))
        XCTAssertLessThanOrEqual(NoteText.excerpt(String(repeating: "đá ", count: 500), for: "đá", limit: 400).count, 400)
    }

    func testOverlapTellsRealQuotesFromInventedOnes() {
        XCTAssertEqual(NoteText.overlap(of: "Hỏi giá đá", with: "# Cần làm\n○ Hỏi giá đá"), 1)
        XCTAssertLessThan(NoteText.overlap(of: "Thủ đô nước Pháp là Paris", with: "○ Hỏi giá đá"), 0.7)
        XCTAssertEqual(NoteText.overlap(of: "", with: "abc"), 0)
    }

    func testInventedNumbersAreCaught() {
        let source = "Đá xám 3,2 triệu một mét, cần 6 mét. Họp 10:30."
        XCTAssertFalse(NoteText.inventsNumbers("Cần 6 mét, giá 3,2 triệu, họp lúc 10:30.", from: source))
        XCTAssertTrue(NoteText.inventsNumbers("Tổng cộng 25,2 triệu.", from: source))
        XCTAssertFalse(NoteText.inventsNumbers("Không có số", from: source))
    }

    func testPiecesKeepEverythingWithinTheLimit() {
        let body = (1...50).map { "Dòng \($0)" }.joined(separator: "\n")
        let pieces = NoteText.pieces(body, limit: 60)
        XCTAssertTrue(pieces.allSatisfy { $0.count <= 60 })
        XCTAssertEqual(pieces.joined(separator: "\n"), body)
        XCTAssertEqual(NoteText.pieces(String(repeating: "a", count: 130), limit: 60).map(\.count), [60, 60, 10])
        XCTAssertEqual(NoteText.pieces("", limit: 60), [])
    }

    func testFoldLevelsStopAtEnds() {
        XCTAssertEqual(FoldLevel.gist.folded, .gist)
        XCTAssertEqual(FoldLevel.open.unfolded, .open)
        XCTAssertEqual(FoldLevel.gist.next, .open)
    }

    func testStoreOverlaysPendingTogglesUntilCleared() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SharedStore(root: root)
        let id = UUID()
        store.write([NoteSnapshot(id: id, title: "", body: "○ a\n○ b", paper: .cam, points: [], gist: "", pinned: false, updated: .now)])
        store.enqueue(PendingToggle(noteID: id, index: 0, text: "a", done: true, date: Date(timeIntervalSince1970: 1)))
        store.enqueue(PendingToggle(noteID: id, index: 0, text: "a", done: false, date: Date(timeIntervalSince1970: 2)))
        store.enqueue(PendingToggle(noteID: id, index: 1, text: "b", done: true, date: Date(timeIntervalSince1970: 3)))
        XCTAssertEqual(store.notes().first?.body, "○ a\n✓ b")
        store.clear(store.pending().map(\.0))
        XCTAssertEqual(store.notes().first?.body, "○ a\n○ b")
    }

    func testStoreFoldPresetRoute() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SharedStore(root: root)
        let id = UUID()
        XCTAssertNil(store.foldLevel(for: id))
        store.setFoldLevel(.gist, for: id)
        XCTAssertEqual(store.foldLevel(for: id), .gist)
        store.write([WidgetPreset(name: "A", paper: .luc)])
        XCTAssertEqual(store.presets().first?.paper, .luc)
        store.setRoute("pums://new")
        XCTAssertEqual(store.takeRoute(), "pums://new")
        XCTAssertNil(store.takeRoute())
    }

    func testOfficeFiles() throws {
        let word = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAIAHBGmV3/SBGLkwAAAOsAAAARAAAAd29yZC9kb2N1bWVudC54bWyzsa/IzVEoSy0qzszPs1Uy1DNQsrezKbdKyU8uzU3NK1EASucVW5XbKpUrgcST8lMqQXQBiCgCESV2EZl5CskZhxfk2+iDuCCyCCENMsGquCAxOdVWqaAotTi1qCxVyU4h6eGuhXkoGvShpkKIALDuvNLcgCJ9iFwAkqF2vg93L01WyH24e2YJFkP0YQ7VR/jEDgBQSwECFAMUAAAACABwRpld/0gRi5MAAADrAAAAEQAAAAAAAAAAAAAAgAEAAAAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAEAAQA/AAAAwgAAAAAA"))
        XCTAssertEqual(OfficeText.read(word), "Xin chào bạn\n• Mục một")
        let slides = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAIAHBGmV0/DmyxOwAAAE8AAAAWAAAAcHB0L3NsaWRlcy9zbGlkZTEwLnhtbLMpsCrOSVGoyM3JK7YqsFUqUIKyE22VEpXsbBKtCkBEEYgosfM9tuHh7rmZNvogDogsApNAJfpgc+wAUEsDBBQAAAAIAHBGmV1zcjyYNwAAAEsAAAAVAAAAcHB0L3NsaWRlcy9zbGlkZTIueG1ssymwKs5JUajIzckrtiqwVSpQgrITbZUSlexsEq0KQEQRiCix80jMtNEHMUBkEZgESuuDzbADAFBLAQIUAxQAAAAIAHBGmV0/DmyxOwAAAE8AAAAWAAAAAAAAAAAAAACAAQAAAABwcHQvc2xpZGVzL3NsaWRlMTAueG1sUEsBAhQDFAAAAAgAcEaZXXNyPJg3AAAASwAAABUAAAAAAAAAAAAAAIABbwAAAHBwdC9zbGlkZXMvc2xpZGUyLnhtbFBLBQYAAAAAAgACAIcAAADZAAAAAAA="))
        XCTAssertEqual(OfficeText.read(slides), "Hai\n\n\nMười")
    }

    func testDamagedOfficeFilesDoNotCrash() throws {
        let word = try XCTUnwrap(Data(base64Encoded: "UEsDBBQAAAAIAHBGmV3/SBGLkwAAAOsAAAARAAAAd29yZC9kb2N1bWVudC54bWyzsa/IzVEoSy0qzszPs1Uy1DNQsrezKbdKyU8uzU3NK1EASucVW5XbKpUrgcST8lMqQXQBiCgCESV2EZl5CskZhxfk2+iDuCCyCCENMsGquCAxOdVWqaAotTi1qCxVyU4h6eGuhXkoGvShpkKIALDuvNLcgCJ9iFwAkqF2vg93L01WyH24e2YJFkP0YQ7VR/jEDgBQSwECFAMUAAAACABwRpld/0gRi5MAAADrAAAAEQAAAAAAAAAAAAAAgAEAAAAAd29yZC9kb2N1bWVudC54bWxQSwUGAAAAAAEAAQA/AAAAwgAAAAAA"))
        XCTAssertNil(OfficeText.read(Data()))
        XCTAssertNil(OfficeText.read(Data("không phải zip".utf8)))
        for index in word.indices {
            var broken = word
            broken[index] ^= 0xFF
            _ = OfficeText.read(broken)
            _ = OfficeText.read(word.prefix(index))
        }
    }

    func testHabitsRankButDoNotOverrule() {
        var habits = Habits()
        let often = UUID(), rare = UUID()
        XCTAssertNil(habits.peak)
        for _ in 0..<10 {
            habits.opened(note: often, tags: ["đọc"])
            habits.worked(at: Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now)!)
        }
        XCTAssertGreaterThan(habits.boost(note: often, tags: ["đọc"]), habits.boost(note: rare, tags: []))
        XCTAssertLessThanOrEqual(habits.boost(note: often, tags: ["đọc"]), 1.6)
        XCTAssertEqual(habits.favouriteTags, ["đọc"])
        XCTAssertTrue([8, 9].contains(habits.peak))
        habits.isOn = false
        XCTAssertEqual(habits.boost(note: often, tags: ["đọc"]), 1)
    }

    func testSurveyAnswersShapeThePlanUntilRealHabitsTakeOver() {
        var habits = Habits()
        habits.expect(slot: 0)
        XCTAssertEqual(habits.peak.map(Planner.slot(hour:)), 0)
        for _ in 0..<12 { habits.worked(at: Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: .now)!) }
        XCTAssertEqual(habits.peak.map(Planner.slot(hour:)), 2)
        habits.expect(slot: nil)
        XCTAssertNil(habits.peak)
    }

    func testProfileIsKept() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SharedStore(root: root)
        XCTAssertEqual(store.profile(), Profile())
        let answers = Profile(topics: [.work, .idea], slot: 2, reminds: true, capture: "speak")
        store.write(answers)
        XCTAssertEqual(store.profile(), answers)
        XCTAssertEqual(answers.reminderTime, 20 * 60)
    }

    func testPlannerPlacesEveryTaskAndKeepsDueTimes() {
        let line = NoteLine(index: 0, kind: .todo(done: false), text: "a")
        var tasks = (1...7).map { PlanTask(id: $0, note: UUID(), noteTitle: "", line: line) }
        tasks[6].due = .now
        let result = Planner.assign(tasks, slots: [0, 1, 2], habits: Habits(), best: 1) { _ in 2 }
        XCTAssertEqual(result.count, 7)
        XCTAssertEqual(result[7], 2)
        XCTAssertEqual(result.values.filter { $0 == 1 }.count, 4)
        XCTAssertEqual(Planner.assign(tasks, slots: [], habits: Habits(), best: nil) { _ in nil }, [:])
        XCTAssertEqual([3, 9, 14, 20].map(Planner.slot(hour:)), [2, 0, 1, 2])
    }

    func testWrappedPagesReadAsWholeSentences() {
        XCTAssertEqual(NoteText.unwrapped("Hop dong thiet ke nha pho. Ben A thanh toan ba\ndot. Ben B giao ban ve trong 45 ngay. Bao hanh\nban ve 12 thang."),
                       "Hop dong thiet ke nha pho. Ben A thanh toan ba dot. Ben B giao ban ve trong 45 ngay. Bao hanh ban ve 12 thang.")
        XCTAssertEqual(NoteText.unwrapped("Chủ nhà muốn xem bản thiết kế\nở phòng khách trước."), "Chủ nhà muốn xem bản thiết kế ở phòng khách trước.")
        let list = "Vật liệu\n• Đá xám cho mặt bếp và đảo bếp ở giữa\n• Gỗ óc chó cho toàn bộ hệ tủ trong nhà\n\nGhi chú"
        XCTAssertEqual(NoteText.unwrapped(list), list)
        XCTAssertEqual(NoteText.unwrapped("我们决定先完成厨房的设计方案\n然后再选石材。"), "我们决定先完成厨房的设计方案然后再选石材。")
    }
}
