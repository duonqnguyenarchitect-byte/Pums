import XCTest
@testable import PumsCore

final class ChartTests: XCTestCase {
    let vi = Locale(identifier: "vi_VN"), us = Locale(identifier: "en_US")
    var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!; return c }
    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))! }
    func find(_ body: String, _ locale: Locale? = nil) -> NoteChart? {
        NoteChart.find(in: body, reference: now, locale: locale ?? vi, calendar: calendar)
    }

    func testAmounts() {
        let chart = find("Thợ báo giá sáng nay, làm trong 10 ngày.\n• Tủ bếp: 42 triệu\n• Đá mặt bàn: 18 triệu\n• Thiết bị: 15 triệu\n• Điện nước: 9 triệu\n• Sơn: 6 triệu\nCần chốt màu tủ trước thứ Hai.")!
        XCTAssertEqual(chart.kind, .amounts)
        XCTAssertEqual(chart.items.map(\.text), ["42 triệu", "18 triệu", "15 triệu", "9 triệu", "6 triệu"])
        XCTAssertEqual(chart.total, "90 triệu")
        XCTAssertEqual(chart.share(of: chart.largest!), 47)
        XCTAssertEqual(chart.remaining(["Tủ bếp: 42 triệu", "Cần chốt màu tủ trước thứ Hai."]), ["Cần chốt màu tủ trước thứ Hai."])
    }

    func testMoneyForms() {
        XCTAssertEqual(find("Vé: 1,5 triệu\nĂn: 800k\nTaxi: 150.000đ")?.total, "2,45 triệu")
        XCTAssertEqual(find("Cà phê: 45.000\nĂn trưa: 80.000\nXăng: 100.000")?.total, "225.000")
        XCTAssertEqual(find("Rent: $1,200.50\nFood: $300\nBus: $60", us)?.total, "$1,560.50")
        XCTAssertEqual(find("Tủ 42 triệu\nĐá 18 triệu\nSơn 6 triệu")?.total, "66 triệu")
        XCTAssertEqual(find("交通：3000円\n食事：5000円\n宿：12000円", Locale(identifier: "ja_JP"))?.total, "20,000 円")
    }

    func testOtherLanguages() {
        XCTAssertEqual(find("수납장: 420만원\n상판: 180만원\n가전: 150만원", Locale(identifier: "ko_KR"))?.total, "750 만원")
        XCTAssertEqual(find("橱柜: 42000元\n台面: 18000元\n油漆: 6000元", Locale(identifier: "zh_CN"))?.total, "66,000 元")
        XCTAssertEqual(find("Muebles: 4200 €\nEncimera: 1800 €\nPintura: 600 €", Locale(identifier: "es_ES"))?.total, "6600 €")
        XCTAssertEqual(find("ตู้ครัว: 42000 บาท\nท็อปครัว: 18000 บาท\nสี: 6000 บาท", Locale(identifier: "th_TH"))?.total, "66,000 บาท")
        XCTAssertEqual(find("Hành: 3 củ\nTỏi: 2 củ\nKhoai: 5 củ")?.items.map(\.text), ["3 củ", "2 củ", "5 củ"])
    }

    /// Dòng tổng không được cộng thêm lần nữa; tổng lệch thì không khẳng định tổng nào.
    func testStatedTotal() {
        XCTAssertEqual(find("A: 1 triệu\nB: 2 triệu\nC: 3 triệu\nTổng: 6 triệu")?.total, "6 triệu")
        let off = find("A: 1 triệu\nB: 2 triệu\nC: 3 triệu\nTổng cộng: 7 triệu")!
        XCTAssertNil(off.total)
        XCTAssertEqual(off.items.count, 3)
        XCTAssertNil(find("A: 1 triệu\nB: 2 triệu\nC: 3 triệu\nD: 1tr5")!.total)
        XCTAssertNil(find("A: 1 triệu\nB: 2 triệu\nC: 3 triệu\nD: 10-12 triệu")!.total)
    }

    func testPercentKeepsSignAndHasNoTotal() {
        let chart = find("Nhà: 50%\nĂn: 30%\nTiết kiệm: 20%")!
        XCTAssertEqual(chart.items.map(\.text), ["50%", "30%", "20%"])
        XCTAssertNil(chart.total)
    }

    func testSeries() {
        let chart = find("1/12: 68,4 kg\n8/12: 67,9 kg\n15/12: 67,2 kg\n22/12: 66,8 kg\n26/12: 66,5 kg\nBỏ nước ngọt.")!
        XCTAssertEqual(chart.kind, .series)
        XCTAssertEqual(chart.unit.write(-chart.change, vi), "1,9 kg")
        XCTAssertEqual(chart.days(calendar), 25)
        XCTAssertEqual(find("12/1: 150 lb\n12/8: 149 lb\n12/15: 148 lb", us)?.days(calendar), 14)
        XCTAssertEqual(find("2026-12-01 70\n2026-12-05 71\n2026-12-09 72")?.kind, .series)
    }

    func testTimeline() {
        let chart = find("5/1: Chốt bản thử\n12/1: Mời 20 người dùng thử\n19/1 Sửa lỗi xong\nRa mắt: 2/2")!
        XCTAssertEqual(chart.kind, .timeline)
        XCTAssertEqual(chart.days(calendar), 28)
        XCTAssertEqual(chart.items.last?.label, "Ra mắt")
        XCTAssertEqual(calendar.component(.year, from: chart.items[0].date!), 2027)
    }

    func testTasks() {
        let chart = find("○ Mua cà phê\n○ Gọi cho mẹ\n○ Thay lốp xe\n✓ Đặt bàn tối thứ bảy")!
        XCTAssertEqual(chart.kind, .tasks)
        XCTAssertEqual(chart.items.filter(\.done).count, 1)
    }

    func testProseWithAFewTasksStaysText() {
        XCTAssertNil(find("Chị Linh muốn bếp mở về phía đông.\n# Cần làm\n○ Gửi hai phương án mặt bằng\n○ Hỏi giá đá\n✓ Đo lại cửa sổ\n#dự-án"))
    }

    func testNothingToDraw() {
        for body in ["", "Một cuốn sổ mỗi trang chỉ có một câu.", "Wifi: 12345678\nPhòng: 302\nCửa: 4471",
                     "Lan: 0901234567\nMẹ: 0912345678\nNam: 0987654321", "1/2 chén đường\n3/4 chén sữa\n1/4 thìa muối",
                     "Họp: 9:30\nĂn: 12:00\nVề: 17:30", "Lan: 1990\nNam: 1992\nHà: 1995", "Tủ: 42 triệu\nĐá: 18 triệu",
                     "A: 66.5 kg\nB: 66.500 kg\nC: 67.1 kg", "25/12: Tiệc\n12/25: Nghỉ\n1/5: Về",
                     "• Ca ngợi bóng tối\n• Tư duy về kiến trúc\n• Cuộc đời của những toà nhà"] {
            XCTAssertNil(find(body), body)
        }
    }

    func testManyRows() {
        let chart = find((1...12).map { "Khoản \($0)x: \($0) triệu" }.joined(separator: "\n"))!
        let rows = chart.rows()
        XCTAssertEqual(rows.items.count, 7)
        XCTAssertEqual(rows.rest.count, 5)
        XCTAssertEqual(chart.total, "78 triệu")
    }
}
