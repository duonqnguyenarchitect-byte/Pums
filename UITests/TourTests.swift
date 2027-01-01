import XCTest

/// Bấm qua các màn chính như người dùng thật và chụp lại từng bước.
final class TourTests: XCTestCase {
    private var app: XCUIApplication!
    private let logFile = FileManager.default.temporaryDirectory.appendingPathComponent("log.txt")

    override func setUp() { continueAfterFailure = false }

    private func launch(welcomed: Bool = true, samples: Bool = true, language: String = "vi", file: URL? = nil, unlocks: Bool = false, adviser: Bool = false, photo: URL? = nil, theme: String? = nil, voice: String? = nil, pro: Bool = false, hint: Bool = false, charts: Bool = false, chartStyle: String? = nil) {
        app = XCUIApplication()
        try? "".write(to: logFile, atomically: true, encoding: .utf8)
        app.launchArguments = ["-testLog", logFile.path, "-AppleLanguages", "(\(language))", "-AppleLocale", language]
        if unlocks { app.launchArguments += ["-testUnlocks", "YES"] }
        if adviser { app.launchArguments += ["-testAdviser", "YES"] }
        if let voice { app.launchArguments += ["-testVoice", voice] }
        // Gợi ý chỉ hiện một lần. Bài khác tắt hẳn để màn hình không phụ thuộc thứ tự chạy.
        if !hint { app.launchArguments += ["-knowsSummary", "YES"] }
        if pro { app.launchArguments += ["-testPro", "YES"] }
        if let theme { app.launchArguments += ["-theme", theme] }
        if charts { app.launchArguments += ["-testCharts", "YES"] }
        if let chartStyle { app.launchArguments += ["-chartStyle", chartStyle] }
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

    /// Bấm nút ở thanh trên hoặc thanh dưới của thư viện. Từ iOS 27, các nút này lộ ra ngay khi intro còn chạy,
    /// bấm lúc đó chỉ là bỏ qua intro. Các tờ ghi chú thì chỉ lộ ra khi intro đã xong.
    private func tapBar(_ name: String, line: UInt = #line) {
        waitHittable(find(app.buttons, "Căn hộ chị Linh", line: line), line: line)
        find(app.buttons, name, line: line).tap()
    }

    /// iPhone Duo dời nút quay lại từ thanh trên sang cạnh bên.
    private func goBack() {
        let back = app.buttons.matching(identifier: "BackButton").firstMatch
        (back.exists ? back : app.navigationBars.buttons.firstMatch).tap()
    }

    /// Bàn phím trên iPad và iPhone Duo cũng có nút tên "Thêm", nên lấy nút nằm cao nhất.
    private func openMore(line: UInt = #line) {
        find(app.buttons, "Thêm", line: line)
        let all = app.buttons.matching(NSPredicate(format: "label == %@", "Thêm")).allElementsBoundByIndex
        all.filter(\.isHittable).min { $0.frame.minY < $1.frame.minY }?.tap()
    }

    /// Intro đang mờ dần thì phần tử đã có nhưng cú chạm chưa tới được.
    private func waitHittable(_ element: XCUIElement, line: UInt = #line) {
        // Hỏi isHittable khi khung còn rỗng hoặc ngoài màn hình thì XCTest báo lỗi luôn, nên xem khung trước.
        let limit = Date.now.addingTimeInterval(30)
        while Date.now < limit {
            if element.exists {
                let frame = element.frame
                if !frame.isEmpty, app.frame.intersects(frame), element.isHittable { return }
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTFail("Chưa bấm được: \(element)", line: line)
    }

    /// Trang mới tự đặt con trỏ vào tiêu đề sau một nhịp. Đợi xong mới bấm tiếp, để bàn phím không đóng mất bảng chọn.
    private func waitTitleFocus(line: UInt = #line) {
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 30), "Trang viết chưa mở", line: line)
        let title = app.textFields.firstMatch
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == YES"), object: title)
        // Lần đầu trên máy ảo vừa khởi động, bàn phím có thể nạp rất lâu.
        if XCTWaiter().wait(for: [focused], timeout: 60) == .completed { print("x.swift:1: error: OKLOG \((try? String(contentsOf: logFile, encoding: .utf8)) ?? "-")"); return }
        // Máy GitHub không cho xem ảnh ngay, nên ghi luôn trạng thái vào lỗi: chạm tay mà cũng không có con trỏ thì là bàn phím của máy ảo.
        let keyboards = app.keyboards.count
        title.tap()
        let byHand = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasKeyboardFocus == YES"), object: title)], timeout: 20) == .completed
        XCTFail("Tiêu đề chưa tự có con trỏ: có ô tiêu đề \(title.exists), bàn phím \(keyboards), chạm tay thì có con trỏ \(byHand) LOG \((try? String(contentsOf: logFile, encoding: .utf8)) ?? "-")", line: line)
    }

    private func openSample() {
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Căn hộ chị Linh")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        waitHittable(card)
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
    func test3FoldNote() throws {
        launch()
        openSample()
        shot("07-trang-viet")
        app.textViews.firstMatch.pinch(withScale: 0.4, velocity: -1.5)
        expectLevel("Ý chính")
        shot("08-gap-y-chinh", after: 2.5)
        // Màn hai cột thì ẩn thư viện trước, để cả hai ngón đều nằm trên trang viết.
        let hide = app.buttons["Ẩn thanh bên"]
        if hide.exists { hide.tap(); Thread.sleep(forTimeInterval: 1) }
        let pages = app.scrollViews.allElementsBoundByIndex.filter { $0.frame.height > 200 && $0.frame.width > 200 }
        let page = try XCTUnwrap(pages.max { $0.frame.maxX < $1.frame.maxX })
        // Màn ngoài của iPhone Duo thấp: chụm hết trang thì một ngón rơi trúng thanh nút, nên chụm trên một đoạn chữ.
        let text = app.staticTexts.allElementsBoundByIndex.filter { page.frame.contains($0.frame) }.max { $0.frame.height < $1.frame.height }
        (page.frame.height < 650 ? text ?? page : page).pinch(withScale: 0.4, velocity: -1.5)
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

    /// Bài đủ dài thì gợi ý tóm tắt một lần; chạm vào là gấp còn ý chính, sau đó không hiện lại.
    func test3SummaryHint() {
        launch(hint: true)
        openSample()
        let hint = app.buttons.matching(identifier: "goi-y-tom-tat").firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 20))
        shot("09e-goi-y-tom-tat")
        hint.tap()
        expectLevel("Ý chính")
        shot("09g-da-tom-tat", after: 2)
        find(app.buttons, "Toàn bài").tap()
        expectLevel("Toàn bài")
        XCTAssertFalse(hint.waitForExistence(timeout: 3), "Gợi ý hiện lại")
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
        backToLibrary()
        shot("31-thu-vien-trang")
        find(app.buttons, "Tư vấn").tap()
        find(app.staticTexts, "Bạn muốn gỡ việc nào trước?")
        shot("33-tu-van-trang")
    }

    func test12LightSettings() {
        launch(theme: "light")
        tapBar("Cài đặt")
        find(app.buttons, "Xưởng widget")
        shot("34-cai-dat-trang")
        app.swipeUp()
        find(app.buttons, "Pums Pro").tap()
        find(app.buttons, "Khôi phục giao dịch")
        find(app.descendants(matching: .any), "Điều khoản")
        find(app.descendants(matching: .any), "Quyền riêng tư")
        shot("35-pro-trang", after: 3)
    }

    /// Đổi giao diện ngay trong Cài đặt: tấm đang mở phải đổi hết theo, không lẫn nửa đen nửa trắng.
    func test12SwitchTheme() {
        launch(theme: "dark")
        tapBar("Cài đặt")
        let row = find(app.buttons, "Giao diện")
        XCTAssertLessThan(light(row).mean, 0.4)
        choose("Trắng", in: row)
        shot("36-doi-sang-trang")
        XCTAssertGreaterThan(light(row).mean, 0.75, "Nhóm vẫn nền đen")
        XCTAssertLessThan(light(row, from: 0.6).darkest, 0.4, "Giá trị bên phải vẫn chữ trắng")
        XCTAssertLessThan(light(app.navigationBars["Cài đặt"].staticTexts.firstMatch).darkest, 0.4, "Tiêu đề vẫn chữ trắng")
        choose("Đen", in: row)
        shot("37-doi-ve-den")
        XCTAssertLessThan(light(row).mean, 0.4, "Nhóm vẫn nền trắng")
    }

    /// Bảng chia sẻ phải hiện ra, xuất được tệp thật và app vẫn phản hồi sau đó.
    private func openNote(_ title: String) {
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 60))
        waitHittable(card)
        card.tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 30))
    }

    /// Màn hai cột thì thư viện đang nằm sẵn bên cạnh, không cần quay lại.
    private func backToLibrary() {
        let new = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ghi chú mới")).firstMatch
        if !new.exists || !new.isHittable { goBack() }
        find(app.buttons, "Ghi chú mới")
    }

    /// Ghi chú có số liệu thì có nút biểu đồ, đủ bốn loại. Số phải đúng như trong bài. Chưa có Pro thì xuất ảnh mở màn Pro.
    func test14Charts() {
        launch(charts: true)
        for (title, number) in [("Sửa bếp", "90 triệu"), ("Cân nặng", "66,5 kg"), ("Dời văn phòng", "5/8 việc"), ("Kế hoạch ra mắt", "28 ngày")] {
            openNote(title)
            find(app.buttons, "Xem biểu đồ").tap()
            expectLevel("Ý chính")
            find(app.staticTexts, number)
            shot("40-\(title)", after: 2)
            find(app.buttons, "Một câu").tap()
            expectLevel("Một câu")
            shot("40b-\(title)-mot-cau")
            backToLibrary()
        }
        openNote("Sửa bếp")
        find(app.buttons, "Xem biểu đồ").tap()
        find(app.buttons, "Đá mặt bàn").tap()
        find(app.staticTexts, "Tổng 5 khoản. Đá mặt bàn chiếm 20%")
        find(app.buttons, "Xuất ảnh biểu đồ").tap()
        find(app.buttons, "Khôi phục giao dịch")
    }

    /// Kiểu màu và xuất ảnh, thuộc Pro. Bảng chia sẻ phải hiện ra mà app không đứng.
    func test14ColorCharts() {
        launch(theme: "light", pro: true, charts: true, chartStyle: "color")
        for title in ["Cân nặng", "Kế hoạch ra mắt", "Dời văn phòng", "Sửa bếp"] {
            openNote(title)
            find(app.buttons, "Xem biểu đồ").tap()
            expectLevel("Ý chính")
            shot("41-\(title)", after: 2)
            if title != "Sửa bếp" { backToLibrary() }
        }
        find(app.buttons, "Xuất ảnh biểu đồ").tap()
        find(app.buttons, "Chia sẻ")
        shot("42-anh-bieu-do")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Chia sẻ")).allElementsBoundByIndex
            .max { $0.frame.width < $1.frame.width }!.tap() // Nút nhỏ là nút chia sẻ của trang viết phía sau.
        find(app.cells, "Sao chép")
        shot("43-chia-se-bieu-do")
    }

    /// Bài chỉ có chữ thì không có nút biểu đồ.
    func test14NoChart() {
        launch()
        openSample()
        find(app.buttons, "Ý chính")
        XCTAssertFalse(app.buttons["Xem biểu đồ"].waitForExistence(timeout: 3))
    }

    func test13Export() {
        launch()
        tapBar("Cài đặt")
        find(app.buttons, "Xưởng widget")
        app.swipeUp()
        find(app.buttons, "Xuất ghi chú").tap()
        let copy = find(app.cells, "Sao chép")
        shot("38-xuat-ghi-chu")
        copy.tap()
        waitHittable(find(app.buttons, "Xuất ghi chú"))
        find(app.buttons, "Xuất ghi chú").tap()
        find(app.cells, "Lưu vào Tệp").tap()
        shot("39-luu-vao-tep", after: 5)
        find(app.buttons, "Lưu")
    }

    private func choose(_ theme: String, in row: XCUIElement) {
        row.tap()
        find(app.buttons, theme).tap()
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Độ sáng trung bình và điểm tối nhất của một phần tử trên màn hình, từ 0 đến 1. `from` bỏ qua phần bên trái.
    private func light(_ element: XCUIElement, from left: Double = 0) -> (mean: Double, darkest: Double) {
        guard let full = element.screenshot().image.cgImage,
              let image = full.cropping(to: CGRect(x: Double(full.width) * left, y: 0, width: Double(full.width) * (1 - left), height: Double(full.height))) else { XCTFail("Không chụp được"); return (0, 0) }
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let sum = pixels.reduce(0) { $0 + Int($1) }
        return (Double(sum) / Double(max(pixels.count, 1)) / 255, Double(pixels.min() ?? 0) / 255)
    }

    func test4WriteNote() {
        launch()
        tapBar("Ghi chú mới")
        let body = app.textViews.firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 30))
        waitTitleFocus()
        body.tap()
        body.typeText("Pums test one\nSecond line")
        shot("10-dang-viet")
        goBack()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Pums test one")).firstMatch.waitForExistence(timeout: 20))
    }

    func test5Draw() {
        launch()
        openSample()
        openMore()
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
        tapBar("Tư vấn")
        find(app.buttons, "Lập kế hoạch tuần này")
        shot("13-hoi")
        find(app.buttons, "Lập kế hoạch tuần này").tap()
        find(app.buttons, "Lưu thành ghi chú")
        shot("14-ke-hoach", after: 4)
    }

    /// Pums hỏi trước, trả lời xong hỏi tiếp, rồi chốt thành ghi chú. Lời của AI ở đây là câu mẫu.
    func test6Adviser() {
        launch(adviser: true)
        tapBar("Tư vấn")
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

    /// Hỏi thẳng, đáp thẳng: có câu trả lời thì kèm ghi chú nguồn, không có thì nói là không có. Lời của AI ở đây là câu mẫu.
    func test6Ask() {
        launch(adviser: true)
        tapBar("Tư vấn")
        find(app.segmentedControls.buttons, "Hỏi").tap()
        find(app.staticTexts, "Bạn muốn tìm lại điều gì?")
        shot("14e-hoi-mo-loi")
        func ask(_ question: String) {
            let field = app.textFields.firstMatch
            field.tap()
            field.typeText(question + "\n")
        }
        ask("xyzxyz")
        find(app.staticTexts, "Mình không thấy điều này")
        shot("14f-hoi-khong-co")
        ask("Chi Linh dan gi ve bep?")
        find(app.staticTexts, "Câu trả lời mẫu")
        XCTAssertFalse(app.staticTexts["Bạn muốn đi tiếp theo hướng nào?"].exists, "Không được hỏi ngược lại")
        shot("14g-hoi-dap-thang")
        // Thư viện nằm sau tấm này cũng có tờ cùng tên, nên tìm theo mã của nút nguồn.
        find(app.buttons.matching(identifier: "nguon"), "Căn hộ chị Linh").tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 20))
    }

    /// Nhấn giữ nút AI ra tuỳ chọn; nói xong tự gửi, câu trả lời hiện bằng chữ. Lời nói và lời AI ở đây là câu mẫu.
    func test6Voice() {
        launch(adviser: true, voice: "Chị Linh dặn gì về bếp")
        waitHittable(find(app.buttons, "Căn hộ chị Linh"))
        find(app.buttons, "Tư vấn").press(forDuration: 1.2)
        find(app.buttons, "Đọc sâu (Pro)")
        find(app.buttons, "Lập kế hoạch tuần này")
        shot("14h-nhan-giu")
        find(app.buttons, "Hỏi bằng giọng nói").tap()
        find(app.buttons, "Huỷ")
        shot("14i-dang-nghe", after: 0.8)
        find(app.staticTexts, "Câu trả lời mẫu")
        shot("14k-tra-loi-giong-noi")
        // Chưa có Pro thì Đọc sâu mở màn Pro.
        find(app.buttons, "Đọc sâu (Pro)").tap()
        find(app.buttons, "Khôi phục giao dịch")
        shot("14l-pro-doc-sau", after: 2)
    }

    /// Đọc sâu với Pro: có câu trả lời thì lưu được thành ghi chú kèm nguồn.
    func test6Deep() {
        launch(adviser: true, pro: true)
        waitHittable(find(app.buttons, "Căn hộ chị Linh"))
        find(app.buttons, "Tư vấn").press(forDuration: 1.2)
        find(app.buttons, "Đọc sâu").tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@ AND selected == true", "Đọc sâu")).firstMatch.waitForExistence(timeout: 15))
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText("Chi Linh dan gi ve bep?\n")
        find(app.buttons.matching(identifier: "nguon"), "Căn hộ chị Linh")
        shot("14m-doc-sau")
        find(app.buttons, "Chốt thành ghi chú").tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 20))
        shot("14n-doc-sau-luu", after: 2)
    }

    func test7Settings() {
        launch()
        tapBar("Cài đặt")
        find(app.buttons, "Xưởng widget")
        // Màn thấp như iPhone Duo thì mục này nằm dưới, phải cuộn mới có.
        if !app.switches.matching(NSPredicate(format: "label BEGINSWITH %@", "Khoá app")).firstMatch.waitForExistence(timeout: 5) { app.swipeUp() }
        find(app.switches, "Khoá app")
        shot("15-cai-dat")
        if !app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Xưởng widget")).firstMatch.exists { app.swipeDown() }
        find(app.buttons, "Xưởng widget").tap()
        shot("16-xuong-widget", after: 3)
        goBack()
        app.swipeUp()
        find(app.buttons, "Pums Pro").tap()
        shot("17-pro", after: 4)
    }

    /// Bàn phím che nút thì gửi bằng phím Xong, như người dùng thật.
    private func submitCode(_ field: XCUIElement) {
        let button = find(app.buttons, "Dùng mã")
        // Nút chỉ sáng khi đã đủ 16 ký tự.
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == YES"), object: button)
        XCTAssertEqual(XCTWaiter().wait(for: [ready], timeout: 15), .completed)
        if button.isHittable { button.tap() } else { field.typeText("\n") }
    }

    /// Mã tặng bật Pro nên các bài chạy sau không còn thấy nút mua và các liên kết ở màn Pro.
    func test7Redeem() {
        launch()
        tapBar("Cài đặt")
        find(app.buttons, "Xưởng widget")
        app.swipeUp()
        find(app.buttons, "Nhập mã").tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("AAAABBBBCCCCDDDD")
        submitCode(field)
        find(app.staticTexts, "Mã chưa đúng")
        shot("18-ma-sai")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24))
        field.typeText("PUMSTESTPUMSTEST")
        submitCode(field)
        find(app.staticTexts, "Bạn đang dùng Pro")
        shot("19-ma-dung", after: 2)
    }

    func test8Photo() throws {
        let photo = FileManager.default.temporaryDirectory.appendingPathComponent("anh-mau.png")
        try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "anh-mau.png")).write(to: photo)
        launch(photo: photo)
        openSample()
        openMore()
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
            tapBar("Ghi chú mới")
            waitTitleFocus()
            openMore()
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
            Thread.sleep(forTimeInterval: 5) // Đợi intro xong.
            let bar = app.navigationBars.buttons
            (bar.count > 1 ? bar : app.toolbars.buttons).element(boundBy: 1).tap()
            shot("20-cai-dat-\(language)", after: 2)
            app.terminate()
        }
    }

    /// Màn rộng (iPhone Duo lúc mở, iPad): mở ghi chú thì thư viện vẫn nằm bên cạnh, chạm tờ khác là đổi trang.
    func test15TwoColumns() throws {
        launch(charts: true)
        let first = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Sửa bếp")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 60))
        waitHittable(first)
        try XCTSkipIf(app.windows.firstMatch.horizontalSizeClass != .regular, "Màn hẹp chỉ có một cột")
        first.tap()
        XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 30))
        // Dựng đứng thì ghi chú chiếm cả màn, thư viện mở lại bằng nút bên trái.
        shot("40-hai-cot")
        backToLibrary()
        let second = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Cân nặng")).firstMatch
        waitHittable(second)
        second.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "68,4"), object: app.textViews.firstMatch)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 15), .completed)
        shot("41-doi-trang")
    }
}
