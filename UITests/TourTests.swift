import XCTest

/// Bấm qua các màn chính như người dùng thật và chụp lại từng bước.
final class TourTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false }

    private func launch(welcomed: Bool = true, samples: Bool = true, language: String = "vi", file: URL? = nil, unlocks: Bool = false, adviser: Bool = false, photo: URL? = nil, theme: String? = nil) {
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", language]
        if unlocks { app.launchArguments += ["-testUnlocks", "YES"] }
        if adviser { app.launchArguments += ["-testAdviser", "YES"] }
        if let theme { app.launchArguments += ["-theme", theme] }
        if let photo { app.launchArguments += ["-testPhoto", photo.path] }
        if let file { app.launchArguments += ["-testFile", file.path] }
        if welcomed { app.launchArguments += ["-welcomed", "YES"] }
        // Phải đứng cuối, nếu không hệ thống coi tham số sau là giá trị của nó.
        if samples { app.launchArguments.append("-samples") }
        app.launch()
    }

    private func shot(_ name: String, after delay: TimeInterval = 1.5) {
        Thread.sleep(forTimeInterval: delay)
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    @discardableResult
    private func find(_ query: XCUIElementQuery, _ text: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = query.matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 90), "Không thấy: \(text)", file: file, line: line)
        return element
    }

    private func openSample() {
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Căn hộ chị Linh")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        card.tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 30))
    }

    func test1Welcome() {
        launch(welcomed: false, samples: false)
        find(app.buttons, "Bắt đầu")
        shot("01-chao", after: 7)
        find(app.buttons, "Bắt đầu").tap()
        find(app.buttons, "Công việc").tap()
        find(app.buttons, "Ý tưởng").tap()
        shot("02a-khao-sat-1")
        find(app.buttons, "Tiếp tục").tap()
        find(app.buttons, "Buổi sáng").tap()
        shot("02b-khao-sat-2")
        find(app.buttons, "Tiếp tục").tap()
        find(app.buttons, "Viết").tap()
        shot("02c-khao-sat-3")
        find(app.buttons, "Xong").tap()
        find(app.staticTexts, "Cho phép trước")
        shot("02d-xin-quyen")
        find(app.buttons, "Bỏ qua").tap()
        find(app.buttons, "Viết ghi chú")
        find(app.buttons, "Biên bản họp")
        shot("03-trong")
    }

    func test2Library() {
        launch()
        find(app.buttons, "Gấp tất cả")
        shot("04-thu-vien", after: 3)
        find(app.buttons, "Gấp tất cả").tap()
        shot("05-thu-vien-y-chinh")
        find(app.buttons, "Gấp tất cả").tap()
        shot("06-thu-vien-mot-cau")
        find(app.buttons, "Gấp tất cả").tap()
    }

    /// Mức gấp đang chọn ở thanh dưới của trang viết.
    private func expectLevel(_ name: String, within seconds: TimeInterval = 15, line: UInt = #line) {
        let button = app.buttons.matching(NSPredicate(format: "label == %@ AND selected == true", name)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: seconds), "Chưa ở mức: \(name)", line: line)
    }

    /// Chụm hai ngón trên chính tờ giấy, như khi dùng thật. Chụm cả màn hình thì có ngón rơi vào thanh trên cùng.
    func test3FoldNote() {
        launch()
        openSample()
        shot("07-trang-viet")
        app.textViews.firstMatch.pinch(withScale: 0.4, velocity: -1.5)
        expectLevel("Ý chính")
        shot("08-gap-y-chinh", after: 2.5)
        app.scrollViews.firstMatch.pinch(withScale: 0.4, velocity: -1.5)
        expectLevel("Một câu")
        shot("09-gap-mot-cau", after: 2.5)
    }

    /// Cùng việc đó bằng nút ở thanh dưới, để biết phần gấp hỏng hay chỉ cử chỉ hỏng.
    func test3FoldWithButtons() {
        launch()
        openSample()
        for name in ["Ý chính", "Một câu", "Toàn bài"] {
            find(app.buttons, name).tap()
            expectLevel(name)
            shot("09b-nut-\(name)", after: 2)
        }
    }

    /// Lắc máy: giấy gấp ba, đóng dấu, ghi chú khoá. Bấm mở khoá thì giấy mở ra lại.
    func test3ShakeToLock() {
        launch(unlocks: true)
        openSample()
        // Đúng tín hiệu mà mục Device > Shake của máy ảo gửi đi.
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("com.apple.UIKit.SimulatorShake" as CFString), nil, nil, true)
        let unlock = find(app.buttons, "Mở khoá")
        XCTAssertFalse(app.textViews.firstMatch.exists, "Nội dung vẫn còn sau khi khoá")
        shot("09c-da-khoa", after: 2)
        unlock.tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 20))
        shot("09d-mo-lai", after: 3)
    }

    /// Giao diện trắng ở các màn chính. App mở lại vẫn phải có intro.
    func test11LightTheme() {
        launch(theme: "light")
        shot("30-intro", after: 0.5)
        openSample()
        shot("32-trang-viet-trang")
        app.navigationBars.buttons.firstMatch.tap()
        find(app.buttons, "Ghi chú mới")
        shot("31-thu-vien-trang")
        find(app.buttons, "Tư vấn").tap()
        find(app.staticTexts, "Bạn muốn gỡ việc nào trước?")
        shot("33-tu-van-trang")
    }

    func test12LightSettings() {
        launch(theme: "light")
        find(app.buttons, "Cài đặt").tap()
        find(app.buttons, "Xưởng widget")
        shot("34-cai-dat-trang")
        app.swipeUp()
        find(app.buttons, "Pums Pro").tap()
        shot("35-pro-trang", after: 3)
    }

    func test4WriteNote() {
        launch()
        find(app.buttons, "Ghi chú mới").tap()
        let body = app.textViews.firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 30))
        body.tap()
        body.typeText("Pums test one\nSecond line")
        shot("10-dang-viet")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Pums test one")).firstMatch.waitForExistence(timeout: 20))
    }

    func test5Draw() {
        launch()
        openSample()
        find(app.buttons, "Thêm").tap()
        find(app.buttons, "Vẽ").tap()
        find(app.buttons, "Bút máy").tap()
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3))
        from.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        shot("11-ve")
        find(app.buttons, "Lưu").tap()
        shot("12-ghi-chu-co-hinh-ve")
    }

    func test6Plan() {
        launch()
        find(app.buttons, "Tư vấn").tap()
        find(app.buttons, "Lập kế hoạch tuần này")
        shot("13-hoi")
        find(app.buttons, "Lập kế hoạch tuần này").tap()
        find(app.buttons, "Lưu thành ghi chú")
        shot("14-ke-hoach", after: 4)
    }

    /// Pums hỏi trước, trả lời xong hỏi tiếp, rồi chốt thành ghi chú. Lời của AI ở đây là câu mẫu.
    func test6Adviser() {
        launch(adviser: true)
        find(app.buttons, "Tư vấn").tap()
        find(app.staticTexts, "Bạn muốn gỡ việc nào trước?")
        shot("14b-tu-van-mo-loi")
        app.buttons.matching(identifier: "goi-y").firstMatch.tap()
        find(app.staticTexts, "Câu hỏi mẫu")
        shot("14c-tu-van-hoi-tiep")
        find(app.buttons, "Chưa rõ ý khách").tap()
        Thread.sleep(forTimeInterval: 3)
        find(app.buttons, "Chốt thành ghi chú").tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 20))
        shot("14d-tu-van-chot", after: 2)
    }

    func test7Settings() {
        launch()
        find(app.buttons, "Cài đặt").tap()
        find(app.buttons, "Xưởng widget")
        find(app.switches, "Khoá app")
        shot("15-cai-dat")
        app.swipeUp()
        find(app.buttons, "Xưởng widget").tap()
        shot("16-xuong-widget", after: 3)
        app.navigationBars["Xưởng widget"].buttons.element(boundBy: 0).tap()
        find(app.buttons, "Pums Pro").tap()
        shot("17-pro", after: 4)
    }

    func test7Redeem() {
        launch()
        find(app.buttons, "Cài đặt").tap()
        find(app.buttons, "Xưởng widget")
        app.swipeUp()
        find(app.buttons, "Nhập mã").tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("AAAABBBBCCCCDDDD")
        find(app.buttons, "Dùng mã").tap()
        find(app.staticTexts, "Mã chưa đúng")
        shot("18-ma-sai")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24))
        field.typeText("PUMSTESTPUMSTEST")
        find(app.buttons, "Dùng mã").tap()
        find(app.staticTexts, "Bạn đang dùng Pro")
        shot("19-ma-dung", after: 2)
    }

    func test8Photo() throws {
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent("anh-mau.png")
        try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "anh-mau.png")).write(to: photo)
        launch(photo: photo)
        openSample()
        find(app.buttons, "Thêm").tap()
        find(app.buttons, "Chụp hoặc thêm ảnh").tap()
        find(app.buttons, "Cắt")
        shot("22-ban-anh", after: 6)
        find(app.buttons, "Cắt").tap()
        shot("23-khung-cat", after: 2)
        find(app.buttons, "Bút").tap()
        shot("24-but-tren-anh", after: 2)
        find(app.buttons, "Thêm chữ").tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)).tap()
        shot("25-them-chu", after: 2)
    }

    /// PDF có lớp chữ và PDF scan (chỉ là ảnh) đều phải ra chữ, rồi trang tự gấp thành ý chính.
    func test10ImportPDF() throws {
        let words = "Hop dong thiet ke nha pho. Ben A thanh toan ba dot. Ben B giao ban ve trong 45 ngay. Bao hanh ban ve 12 thang."
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        func draw() {
            UIColor.white.setFill(); UIRectFill(page)
            (words as NSString).draw(in: page.insetBy(dx: 50, dy: 60), withAttributes: [.font: UIFont.systemFont(ofSize: 24), .foregroundColor: UIColor.black])
        }
        let picture = UIGraphicsImageRenderer(size: page.size).image { _ in draw() }
        let pdf = UIGraphicsPDFRenderer(bounds: page)
        let files = [("Hop dong", pdf.pdfData { $0.beginPage(); draw() }),
                     ("Ban scan", pdf.pdfData { $0.beginPage(); picture.draw(in: page) })]
        for (name, data) in files {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(name + ".pdf")
            try data.write(to: file)
            launch(file: file)
            find(app.buttons, "Ghi chú mới").tap()
            find(app.buttons, "Thêm").tap()
            find(app.buttons, "Nhập tệp").tap()
            expectLevel("Ý chính", within: 60)
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "45 ngay")).firstMatch.waitForExistence(timeout: 10), "Không thấy chữ của tệp: \(name)")
            shot("26-nhap-\(name)", after: 2)
            app.terminate()
        }
    }

    func test9Languages() {
        for language in ["en", "ko", "ja", "zh-Hans", "es", "th"] {
            launch(samples: false, language: language)
            XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 30))
            app.navigationBars.buttons.element(boundBy: 1).tap()
            shot("20-cai-dat-\(language)", after: 2)
            app.terminate()
        }
    }
}
