# Pums: tiến độ và bàn giao

Cập nhật 25/12/2026. Phiên mới đọc tệp này trước.

## Bản hiện tại

- **TestFlight: 1.0 (202612251812)**, tải lên 18:17 ngày 25/12/2026 từ Mac mini, mã ở commit `7f1f7fa`. Chỉ dành cho thử nội bộ (`testFlightInternalTestingOnly`). Chưa gửi duyệt App Store.
- Mã app `com.duonqnguyen.pums`. iCloud đang **tắt** (`PUMS_CLOUD = NO`).

## Tải bản mới lên TestFlight (miễn phí, từ Mac mini)

1. `git pull` trong thư mục dự án. Cần `Local.xcconfig` có `PUMS_BUNDLE_ID` và `DEVELOPMENT_TEAM`.
2. Chạy `./Tools/testflight.sh`, nhấn Enter khi được hỏi. Số bản là ngày giờ nên luôn tăng. Nhật ký ở `.testflight/<số bản>/`.
3. Lần ký đầu có thể báo thiếu tệp `.mobileprovision`; chạy lại là được.

`.github/workflows/testflight.yml` làm việc tương tự trên GitHub nhưng chưa chạy lần nào và cần 4 secrets chưa có trong kho này.

## Quy tắc

- Nền đen, biểu tượng trắng, góc bo tròn, tối giản, chuyển động mượt. Thiết kế là điểm bán chính, vẫn có gói Pro. Biểu tượng "Vòm" đã chốt.
- Dấu ấn: tờ giấy biết gấp (Toàn bài, Ý chính, Một câu) ở trang viết, thư viện và widget.
- 7 ngôn ngữ, tiếng Việt là gốc: sửa `Tools/translations.txt` rồi chạy `python3 Tools/strings.py`.
- Sửa `project.yml` hay thêm tệp thì chạy lại `xcodegen`. Đừng commit phần Xcode tự ghi vào `project.pbxproj` và `*.xcstrings`.
- Push không có `[skip ci]` sẽ huỷ lượt thử đang chạy và bắt đầu lượt mới.

## Việc đang dở

1. Thử trên iPhone thật, chưa ai xác nhận: chụm tay để gấp giấy trong ghi chú (không còn đóng trang, nhưng lượt thử 25/12 giấy không gấp; đang tìm nguyên nhân), chụp ảnh lấy chữ, ghi âm, tóm tắt PDF, video, tài liệu, widget.
2. Bài thử `test3FoldNote` (chụm) và `test3FoldWithButtons` (nút) trên GitHub Actions: đọc kết quả ở lượt mới nhất. `anh-ngon-ngu` từng hỏng do máy ảo không khởi động được, chưa có kết quả thật.
3. Nhánh `cai-dat`: khoá app bằng Face ID, nhắc hằng ngày, xuất ghi chú. Chưa build trên macOS, chưa gộp.
4. Mức "Ý chính" đang tính cả thẻ `#...` và dòng "Liên quan: [[...]]" là ý chính; cần lọc bỏ.

## Trước khi lên App Store

- Bật iCloud: đưa lược đồ CloudKit lên Production.
- Chốt giá, tạo `pums.pro.yearly` và `pums.pro.lifetime`. Giá thử hiện tại: 9,99 USD một năm, 29,99 USD trọn đời.
- Liên kết điều khoản và quyền riêng tư, nhờ người bản ngữ đọc bản dịch, tra nhãn hiệu.
