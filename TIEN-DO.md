# Pums: tiến độ và bàn giao

Cập nhật 26/12/2026. Phiên mới đọc tệp này trước.

## Bản hiện tại

- **Bản nộp App Store: 1.1 (6)**, tải lên 21:53 ngày 26/12/2026 từ mã `fc32c87`, không nhận mã tặng, có bố cục cho iPhone Duo và iPad. **Đã gửi Apple duyệt 22:16 ngày 26/12/2026** cùng nhóm Pums Pro và hai gói. Duyệt xong app **tự phát hành** (người dùng yêu cầu), bán ở 174 nơi, có cả EU (người dùng quyết định giữ), chưa có Trung Quốc đại lục.
- **Bản mời bạn bè: 1.1 (5)**, tải lên 13:31 ngày 26/12/2026 từ mã `f540208`, không nhận mã tặng. Đã gửi Beta App Review lúc 13:37, link mời giới hạn 10 người. Giữ nguyên để không mất chỗ chờ; duyệt xong thì thêm 1.1 (6) vào nhóm Friends.
- **Bản nội bộ nhận mã tặng: 1.1 (4)**, tải lên 13:25 ngày 26/12/2026 từ mã `f540208`, nhận mã tặng, có biểu đồ và phần AI mới. Trước đó: 1.1 (3) từ mã `e445656`, 1.1 (2) từ mã `f7ea23c`, 1.0 (202612260725) từ mã `4c660a1`.
- 1.1 (1), mã `e2ac187`: bỏ, đã thay bằng 1.1 (5).
- Bản TestFlight đầu tiên: 1.0 (202612251812), tải lên 18:17 ngày 25/12/2026 từ Mac mini, mã ở commit `7f1f7fa`. Chỉ dành cho thử nội bộ (`testFlightInternalTestingOnly`). Chưa gửi duyệt App Store.
- Mã app `com.duonqnguyen.pums`. iCloud đang **tắt** (`PUMS_CLOUD = NO`). Mã đồng bộ iCloud cho Pro đã viết ở nhánh `dong-bo-icloud`, chưa thử trên máy thật.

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
- AI hỏi đáp: nút chuyển "Hỏi | Tư vấn" ở đầu màn Tư vấn (`Adviser.Mode`). Hỏi thì đáp thẳng, không hỏi ngược. Mô hình phải chép câu trong ghi chú trước (`Answer.quotes`), app dò lại câu đó có thật trong ghi chú nào rồi mới hiện câu trả lời kèm ghi chú nguồn; không dò được thì nói là không thấy. Không dùng AI trên mạng, không đọc ghi chú đã khoá.
- Nút AI (`sparkles`) ở thanh dưới thư viện: chạm mở Tư vấn, nhấn giữ ra Hỏi, Hỏi bằng giọng nói, Đọc sâu, Tư vấn, Lập kế hoạch (`AskView.Start`). Câu trả lời hiện bằng chữ chạy (`App/RunningText.swift`), không đọc thành tiếng.
- Biểu đồ (`Shared/Core/NoteChart.swift` đọc số, `Shared/NoteChartView.swift` vẽ): số do mã đọc, không qua AI. Bốn loại: khoản tiền, số đo theo ngày, mốc thời gian, tiến độ việc. Cần ít nhất 3 dòng cùng loại (việc: 5); dòng nào không chắc thì không vẽ hoặc không cộng tổng. Hiện ở Ý chính, dải nhỏ ở Một câu, Toàn bài giữ nguyên. Hai kiểu trong Cài đặt: Trắng đen (mặc định) và Màu sắc. Thứ tự năm màu đã kiểm tra độ tương phản và mù màu, đừng đổi chỗ.
- Thử biểu đồ: chạy app lần đầu với `-samples -testCharts YES` để có đủ bốn ghi chú mẫu, thêm `-testPro YES -chartStyle color` cho kiểu màu (chỉ bản DEBUG).
- Xuất ảnh biểu đồ (`App/ChartExportView.swift`): vẽ xong ảnh rồi mới mở bảng chia sẻ, để bảng đó không chờ luồng chính.
- **Pro có**: giấy màu, kiểu widget tự thiết kế, Đọc sâu, biểu đồ màu, biểu đồ trên widget, xuất ảnh biểu đồ. **Miễn phí**: biểu đồ trắng đen đủ bốn loại, mọi phần AI khác, kể cả hỏi bằng giọng nói. Người dùng muốn bản miễn phí dùng được gần hết tính năng.
- Đọc sâu (`Intelligence.deep` trong `App/Answers.swift`): đọc tối đa 12 ghi chú, mỗi lượt một ghi chú (gộp nhiều ghi chú một lượt thì mô hình bỏ sót), nhặt câu, dò lại trong ghi chú, rồi tổng hợp. Câu nào có số không nằm trong ghi chú thì bỏ, vì mô hình hay tự tính sai.
- Mac mini có Apple Intelligence, nên thử được câu lệnh cho AI bằng một chương trình Swift nhỏ trên máy này trước khi thử trên iPhone. Mô hình trên iPhone vẫn có thể trả lời khác.
- iPhone Duo và iPad (`App/LibraryView.swift`): `NavigationSplitView`, thư viện bên trái, trang viết bên phải. Màn hẹp (iPhone, Duo lúc gập) hệ thống tự xếp chồng như cũ, nên gập hay mở giữa chừng không mất trang đang viết. Duo gập nửa chừng thì hai cột chia đúng ở bản lề, vì vậy đừng đặt chiều rộng tối đa cho cột thư viện. Màn dựng đứng (`isTight`, dưới 900 điểm kể cả lề an toàn): chưa mở ghi chú thì thư viện phủ hết màn, mở ghi chú thì thư viện tự cất.
- Duo dời các nút trên thanh sang dải dọc bên phải. Nút có hình tự vẽ phải xin vào dải đó (`onSideBar`), cần Xcode 27.1 trở lên.
- Ô nhập mã tặng (`CodeField` trong `App/RedeemView.swift`) tự mở bàn phím tiếng Anh, vì bàn phím Telex đổi "DD" thành "Đ", "AA" thành "Â". Máy không cài bàn phím tiếng Anh thì vẫn bị.
- Giao diện đen (mặc định), trắng hoặc theo máy: `Theme` trong `Shared/Theme.swift`. Dùng `.back`, `.fore`, `.card`, `.group` thay cho màu đen, trắng viết thẳng. Intro, màn khoá app và bàn ảnh luôn đen.
- Intro chạy mỗi lần mở app từ đầu, khoảng 3 giây, chạm để bỏ qua. Mở từ widget, lời nhắc thì vào thẳng.
- 7 ngôn ngữ, tiếng Việt là gốc: sửa `Tools/translations.txt` rồi chạy `python3 Tools/strings.py`.
- Sửa `project.yml` hay thêm tệp thì chạy lại `xcodegen` (trên Mac mini gọi `~/.local/opt/xcodegen/bin/xcodegen`; gọi qua liên kết trong `~/.local/bin` thì mất thiết lập và không dựng được). Đừng commit phần Xcode tự ghi vào `project.pbxproj` và `*.xcstrings`.
- Push không có `[skip ci]` sẽ huỷ lượt thử đang chạy và bắt đầu lượt mới.

## Mã tặng Pro

- `PUMS_GIFT_CODES = YES` (chỉ `Tools/testflight.sh` và bài thử bật): nút "Nhập mã" nhận 50 mã một năm và 50 mã trọn đời. Kho chỉ chứa dấu vân tay trong `Shared/Core/GiftCode.swift`; mã thật do người dùng giữ, **không đưa lên kho**.
- Không có máy chủ nên app chỉ biết mã đã dùng trên cùng một máy; một mã vẫn dùng được trên nhiều máy.
- Để `NO` thì phần mã tặng không được biên dịch vào app (cờ `GIFT_CODES`), GitHub kiểm tra ở nhóm `phat-hanh`. Ai đã nhận Pro bằng mã trên bản thử vẫn giữ Pro.
- Bản nộp App Store phải để `NO`: nút đó mở bảng nhập mã của Apple, mã tạo ở App Store Connect (offer code).

## Kiểm tra gần nhất

- Bản có đồng bộ iCloud và màn Pro mới (28/12/2026, nhánh `dong-bo-icloud`, mã `6df28b7`): 39 bài thử lõi và 26 bài thử màn hình đều đạt trên máy ảo, gỡ app trước mỗi bài (không gỡ thì dữ liệu cũ làm trượt nhiều bài). Bản phát hành bật iCloud đóng gói được, không chứa mã tặng. **Chưa thử đồng bộ thật giữa hai máy.** Kho iCloud đã tạo, cấu trúc `Note` đã lên Production, bản 1.2 (1) có iCloud đã ở TestFlight nội bộ; tạo, sửa, xoá, tải về đều đạt trên Mac mini.
- Bản có iPhone Duo (26/12/2026, trước khi tải lên 1.1 (6)): 37 bài thử lõi và 26 bài thử màn hình đều đạt trên iPhone 17, iPad mini dựng đứng, iPhone Duo lúc gập và lúc mở (máy ảo iOS 27.3; `test15TwoColumns` chỉ chạy trên màn rộng). `test6Deep` trượt một lần trên iPad khi ba máy chạy cùng lúc, chạy lại thì đạt. Chưa thử trên iPhone Duo thật.
- Bài thử trên Duo: bàn phím cũng có nút tên "Thêm", nút quay lại nằm ở cạnh bên, màn gập thấp. Dùng `openMore()`, `goBack()` trong `UITests/TourTests.swift` thay vì tìm nút ở thanh trên.
- Bản gộp AI và biểu đồ (26/12/2026, trước khi tải lên 1.1 (4)): 37 bài thử lõi và cả 25 bài thử màn hình đều đạt trên iPhone 17 ảo, iOS 27.3, mỗi bài một lần cài sạch. `test14ColorCharts` trượt một lần khi máy quá tải (chạm mà ghi chú không mở), chạy lại thì đạt.
- Mới: `test14Charts`, `test14ColorCharts`, `test14NoChart`, cũng chưa có trong `build.yml`.
- Mã ứng dụng ở `4c660a1`: cả 16 bài thử trên iPhone ảo và bài thử lõi đều đạt (lượt GitHub Actions 51850167816, ba nhóm phải chạy lại vì máy ảo trục trặc). Sau đó chỉ đổi số phiên bản, cách đánh số build và ghi chú.
- Mã `966340c` (01/01/2027, nhánh `dong-bo-icloud`, iCloud tắt): cả 11 nhóm trên GitHub đạt (lượt 53139102967); `test7Redeem` hỏng lần đầu, đạt khi chạy lại. Mỗi bài hỏng giờ được tự chạy lại một lần.
- Máy ảo GitHub hay treo hoặc quá giờ. Đọc nhật ký trước khi kết luận là lỗi app; chạy lại bằng `gh run rerun <id> --failed`.

## Mới trong bản 1.1 (6)

- Bố cục hai cột cho iPhone Duo lúc mở và iPad; trang trống và màn xin quyền gọn lại trên màn thấp.
- Chữ trong trang viết trên màn rộng thẳng hàng với tiêu đề, rộng tối đa 720 điểm.
- Sửa ô nhập mã tặng với bàn phím tiếng Việt.

## Mới trong bản 1.1 (4)

- Biểu đồ cho ghi chú, hai kiểu trắng đen và màu.
- Nút AI nhấn giữ, hỏi bằng giọng nói, chữ chạy, Đọc sâu (Pro), gợi ý "AI tóm tắt được bài này" hiện một lần ở trang viết và mục Tóm tắt trong nút AI của trang viết. Bài thử mới: `test3SummaryHint`, `test6Voice`, `test6Deep` (lời nói và lời AI là câu mẫu), chưa có trong `build.yml`.
- Thử Đọc sâu với AI thật trên Mac mini, 8 ghi chú mẫu: gom đúng ý từ nhiều ghi chú, 2 đến 30 giây mỗi câu; khi hai ghi chú trái nhau vẫn có lúc nêu cả ý cũ lẫn ý mới. Micrô thật chưa thử.
- Người dùng chưa chọn: tóm tắt theo mẫu, tổng kết tuần.

## Mới trong bản 1.1 (3)

- Hỏi đáp về ghi chú (mục Hỏi trong Tư vấn). Đạt bài thử lõi và `test6Ask` trên iPhone ảo (câu trả lời mẫu). Thử AI thật trên Mac mini bằng ghi chú mẫu: đa số đúng. Còn yếu: hỏi giá chưa có trong ghi chú thì có lúc đưa ra việc "Hỏi giá đá" thay vì nói không có; có lúc chép "20%" thành "20"; hỏi tiếng Anh về ghi chú tiếng Việt thì trả lời tiếng Việt.
- `test6Ask` cần thêm vào nhóm `ke-hoach` trong `build.yml` (cùng lý do quyền `workflow` ở dưới).
- Để sau, người dùng chưa chọn: tạo ghi chú, việc, lời nhắc theo lời nói, giới hạn số câu theo Pro.

## Đã sửa trong bản 1.1 (2), bản mời bằng link 1.1 (1) chưa có

- Đổi Giao diện khi Cài đặt đang mở làm tấm đó nửa đen nửa trắng (người dùng báo từ iPhone thật). Giờ đặt đen, trắng ở cả cửa sổ (`WindowStyle` trong `App/PumsApp.swift`). Bài thử `test12SwitchTheme`.
- "Xuất ghi chú" làm app đứng: bảng chia sẻ giữ luồng chính để chờ tệp, còn việc tạo tệp lại chờ luồng chính. Giờ đọc ghi chú ở luồng khác (`Library.markdown(in:)`). Bài thử `test13Export`.
- Bấm Nói khi máy không có micrô dùng được làm app văng. Giờ hiện câu báo lỗi.
- Liên kết Điều khoản (bản chuẩn của Apple) và Quyền riêng tư (`PRIVACY.md`) ở màn Pro và Cài đặt; màn Pro cuộn được trên máy nhỏ.
- Bài thử chạy được trên iOS 27. Chạy theo từng nhóm như `build.yml` và xoá app giữa các nhóm, vì dữ liệu của bài trước ảnh hưởng bài sau.
- `test12SwitchTheme` và `test13Export` chưa chạy trên GitHub: cần thêm vào nhóm `giao-dien-trang` và `cai-dat` trong `build.yml`. Lượt đăng nhập GitHub trên Mac mini không có quyền `workflow` nên không đẩy được tệp đó.

## Đã sửa, chờ bản sau 1.1 (6)

- Màn Pro: quyền lợi thành danh sách, chọn sẵn gói mua một lần, nút mua nổi hơn.
- Xin đánh giá trên App Store (`ReviewMoment` trong `App/EditorView.swift`): ngày thứ 3 và ngày thứ 20 mà người dùng có gấp ghi chú, đợi đọc xong mới hỏi.
- Link quyền riêng tư trong app trỏ về https://pums.pages.dev/privacy. Bản 1.1 (6) vẫn trỏ vào kho, nên kho phải công khai tới khi bản này lên kệ.
- Widget có `PrivacyInfo.xcprivacy` riêng.

## Việc đang dở

1. Chờ Apple duyệt App Store bản 1.1 (6). Được duyệt thì app tự lên kệ, báo người dùng kèm link; bị từ chối thì đọc lý do và báo. Chờ duyệt bản thử 1.1 (5) thì báo người dùng gửi link cho bạn bè.
2. Trang App Store đã đủ chữ, giá, độ tuổi, liên hệ, App Privacy, ảnh iPhone, iPhone Duo và iPad (Việt và Anh). Ảnh gốc ở `.build/shots/app-store/` trên Mac mini.
3. Bản cũ 202612251812, 202612252121, 202612252122 (và 202612260741 nếu chưa gửi duyệt): người dùng tự bấm Expire Build. 202612260725 cũng bỏ được khi 1.1 (2) đã chạy tốt, vì bản này nhận mã tặng.
4. Chưa ai xác nhận trên iPhone thật: biểu đồ và widget biểu đồ ngoài màn hình chính, hỏi bằng giọng nói và Đọc sâu, mục Hỏi ở bản 1.1 (3), đổi giao diện và xuất ghi chú (từ bản 1.1 (2)), chụm để gấp, độ nhạy khi lắc, chất lượng AI, widget ở giao diện trắng, chụp ảnh lấy chữ, ghi âm, tóm tắt PDF, video, tài liệu.
5. Ý tưởng đã gợi ý, người dùng chưa chọn: giấy tự gấp theo thời gian.

## Trên Mac mini

- Dự án ở `~/Code Project/Pums/Ban moi`. Các thư mục khác trong `~/Code Project/Pums` là bản đầu tiên, không sửa ở đó.
- `~/Code Project/Pums/Len TestFlight.command` (nội bộ) và `Len TestFlight gui link.command` (bản gửi link): tự `git pull`, đóng gói, ký, tải lên. Phải chạy ngoài sandbox của Claude, và hỏi người dùng trước mỗi lần. Chưa chạy lại từ sau khi chuyển thư mục.
- `Cai khoa Apple.command` đưa khoá App Store Connect vào GitHub Secrets, chưa chạy lần nào.
- `git stash` có hai mục cũ, đừng xoá khi chưa hỏi.

## Cách làm việc với người dùng

- Nhắn ngắn, dễ hiểu. Tự làm được thì làm luôn, chỉ nhờ người dùng những bước bắt buộc phải tự bấm.
- Thích xem ảnh, video của màn hình thật để theo dõi.

## Trước khi lên App Store

- Bật iCloud (`App/CloudSync.swift`, thuộc Pro):
  1. Trong `Local.xcconfig` đặt `PUMS_CLOUD = YES`, để Xcode tạo kho `iCloud.<mã app>` khi ký.
  2. Chạy bản Debug trên một máy thật đã đăng nhập iCloud, tạo một ghi chú có ảnh, hình vẽ và một ghi chú dài hơn 500 KB chữ, để CloudKit tự tạo đủ cột: `content`, `contentFile`, `drawing`, `photos` của loại `Note`.
  3. Trong CloudKit Console, đưa lược đồ từ Development lên Production. Bỏ bước này thì bản TestFlight và App Store không đồng bộ được. Cột đã lên Production không xoá được.
  4. Thử hai máy cùng tài khoản: sửa cùng lúc khi mất mạng, xoá hẳn, đăng xuất iCloud, hết Pro. Ghi chú trên máy phải còn nguyên.
  5. App Privacy trên App Store Connect và trang giới thiệu: thêm đồng bộ iCloud.
- Không chuyển sang đồng bộ có sẵn của SwiftData: cách đó xoá ghi chú trên máy khi người dùng đăng xuất iCloud. Kho trên máy luôn để `cloudKitDatabase: .none`.
- Thêm trường mới cho `Note` thì thêm vào `SyncNote` dưới dạng tuỳ chọn.
- Tạo hai gói trên App Store Connect theo giá đã chốt 25/12/2026: `pums.pro.yearly` 4,99 USD (Việt Nam 99.000đ), `pums.pro.lifetime` 9,99 USD (Việt Nam 199.000đ). Giá Việt Nam đặt riêng, thấp hơn mức quy đổi.
- Nhờ người bản ngữ đọc bản dịch, tra nhãn hiệu.
