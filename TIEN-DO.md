# Pums: tiến độ và bàn giao

Cập nhật 25/12/2026. Phiên mới đọc tệp này trước.

## Bản hiện tại

- **TestFlight mới nhất, nội bộ: 1.0 (202612260725)**, tải lên 26/12/2026 từ mã `4c660a1`.
- **Bản mời bằng link: 1.1 (1)**, tải lên 26/12/2026 từ mã `e2ac187`, không có mã tặng, thay cho 1.0 (202612260741). Chờ người dùng gửi Beta App Review và bật Public Link.
- Bản TestFlight đầu tiên: 1.0 (202612251812), tải lên 18:17 ngày 25/12/2026 từ Mac mini, mã ở commit `7f1f7fa`. Chỉ dành cho thử nội bộ (`testFlightInternalTestingOnly`). Chưa gửi duyệt App Store.
- Mã app `com.duonqnguyen.pums`. iCloud đang **tắt** (`PUMS_CLOUD = NO`).

## Tải bản mới lên TestFlight (miễn phí, từ Mac mini)

1. `git pull` trong thư mục dự án. Cần `Local.xcconfig` có `PUMS_BUNDLE_ID` và `DEVELOPMENT_TEAM`.
2. Chạy `./Tools/testflight.sh`, nhấn Enter khi được hỏi. Tên bản là "1.1 (2)": số phiên bản ở `MARKETING_VERSION` (sửa trong `project.yml` rồi chạy xcodegen), số build tự tăng từ 1 theo các lần đã tải lên trong `.testflight/`. Muốn mời người ngoài bằng link thì chạy `./Tools/testflight.sh link`: bản này tắt mã tặng và phải qua Beta App Review. Nhật ký ở `.testflight/<phiên bản>-<build>/`.
3. Lần ký đầu có thể báo thiếu tệp `.mobileprovision`; chạy lại là được.

`.github/workflows/testflight.yml` làm việc tương tự trên GitHub nhưng chưa chạy lần nào và cần 4 secrets chưa có trong kho này.

## Quy tắc

- Nền đen, biểu tượng trắng, góc bo tròn, tối giản, chuyển động mượt. Thiết kế là điểm bán chính, vẫn có gói Pro. Biểu tượng "Vòm" đã chốt.
- Dấu ấn: tờ giấy biết gấp (Toàn bài, Ý chính, Một câu) ở trang viết, thư viện và widget.
- Lắc máy khi đang mở ghi chú: giấy gấp ba, đóng dấu Vòm rồi khoá (`App/LetterFold.swift`, tắt được trong Cài đặt). Khi đang mở ghi chú, lắc không còn là hoàn tác của iOS.
- AI tư vấn (`App/Adviser.swift`): Pums hỏi trước, mỗi lượt là lời khuyên ngắn và đúng một câu hỏi, cuối cùng chốt thành ghi chú. iPhone ảo không có Apple Intelligence nên chất lượng lời khuyên phải thử trên máy thật.
- Giao diện đen (mặc định), trắng hoặc theo máy: `Theme` trong `Shared/Theme.swift`. Dùng `.back`, `.fore`, `.card`, `.group` thay cho màu đen, trắng viết thẳng. Intro, màn khoá app và bàn ảnh luôn đen.
- Intro chạy mỗi lần mở app từ đầu, khoảng 3 giây, chạm để bỏ qua. Mở từ widget, lời nhắc thì vào thẳng.
- 7 ngôn ngữ, tiếng Việt là gốc: sửa `Tools/translations.txt` rồi chạy `python3 Tools/strings.py`.
- Sửa `project.yml` hay thêm tệp thì chạy lại `xcodegen`. Đừng commit phần Xcode tự ghi vào `project.pbxproj` và `*.xcstrings`.
- Push không có `[skip ci]` sẽ huỷ lượt thử đang chạy và bắt đầu lượt mới.

## Mã tặng Pro

- `PUMS_GIFT_CODES = YES` (chỉ `Tools/testflight.sh` và bài thử bật): nút "Nhập mã" nhận 50 mã một năm và 50 mã trọn đời. Kho chỉ chứa dấu vân tay trong `Shared/Core/GiftCode.swift`; mã thật do người dùng giữ, **không đưa lên kho**.
- Không có máy chủ nên app chỉ biết mã đã dùng trên cùng một máy; một mã vẫn dùng được trên nhiều máy.
- Bản nộp App Store phải để `NO`: nút đó mở bảng nhập mã của Apple, mã tạo ở App Store Connect (offer code).

## Việc đang dở

1. Thử trên iPhone thật, chưa ai xác nhận: chụm tay để gấp giấy trong ghi chú (máy ảo: Toàn bài → Ý chính đạt; Ý chính → Một câu vừa sửa, chờ lượt thử), chụp ảnh lấy chữ, ghi âm, tóm tắt PDF, video, tài liệu, widget.
2. Bài thử `test3FoldNote` (chụm) và `test3FoldWithButtons` (nút) trên GitHub Actions: đọc kết quả ở lượt mới nhất. `anh-ngon-ngu` từng hỏng do máy ảo không khởi động được, chưa có kết quả thật.
3. Phần Cài đặt (khoá app, giờ nhắc, giấy mới, nút dấu cộng, xuất ghi chú) đã gộp vào `main`, chưa có trong bản TestFlight 202612251812.

## Trước khi lên App Store

- Bật iCloud: đưa lược đồ CloudKit lên Production.
- Tạo hai gói trên App Store Connect theo giá đã chốt 25/12/2026: `pums.pro.yearly` 4,99 USD (Việt Nam 99.000đ), `pums.pro.lifetime` 9,99 USD (Việt Nam 199.000đ). Giá Việt Nam đặt riêng, thấp hơn mức quy đổi.
- Liên kết điều khoản và quyền riêng tư, nhờ người bản ngữ đọc bản dịch, tra nhãn hiệu.
