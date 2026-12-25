# Pums

Ứng dụng ghi chú cho iPhone và iPad (iOS 26). Mỗi ghi chú là một tờ giấy biết gấp: toàn bài, ý chính, một câu.

## Mở và chạy

1. Mở `Pums.xcodeproj` bằng Xcode 26 trở lên. Nếu chưa có hoặc vừa sửa `project.yml`, chạy `xcodegen` trong thư mục này để tạo lại.
2. Chọn một iPhone Simulator rồi bấm Run.
3. Chạy trên máy thật: sửa `PUMS_BUNDLE_ID` và `DEVELOPMENT_TEAM` trong `Config.xcconfig`. Với Apple ID miễn phí, đặt `PUMS_CLOUD = NO` (không có iCloud và Đăng nhập với Apple).

Trong Simulator, mục Pro dùng giá thử trong `Products.storekit`, không trừ tiền thật.

## Trước khi lên App Store

- Tạo App Group và iCloud container theo bundle ID, rồi đưa lược đồ CloudKit lên Production.
- Tạo hai sản phẩm `pums.pro.yearly` và `pums.pro.lifetime` trong App Store Connect và đặt giá.
- Thêm liên kết điều khoản và chính sách quyền riêng tư vào màn Pro; Apple bắt buộc khi có gói đăng ký.
- Nhờ người bản ngữ đọc lại các bản dịch.

## Chữ và ngôn ngữ

Tiếng Việt là gốc. Sửa trong `Tools/translations.txt` rồi chạy `python3 Tools/strings.py`; lệnh này cũng báo chữ nào chưa dịch.

## Test

`swift test` chạy phần lõi trên macOS, không cần Simulator.
