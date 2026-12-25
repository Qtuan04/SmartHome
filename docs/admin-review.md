# Báo cáo rà soát Admin IoTHome

Ngày 16/12/2026 · Phạm vi gồm 9 tab quản trị, màn hình vận hành từng nhà và API Supabase liên quan.

## Kết quả theo màn hình

| Màn hình | Vấn đề khi sử dụng | Điều chỉnh |
|---|---|---|
| Tổng quan | Hai nút dẫn tới danh sách cảnh báo, đợt đã tiếp nhận dễ bị bỏ quên sau khi hết báo | Dùng một nút hàng đợi, ưu tiên đợt chưa tiếp nhận. Hiện riêng số đợt chờ ghi kết quả và mở trực tiếp bộ lọc tương ứng. |
| Nhà | Tên và phần giải thích số thiết bị chiếm nhiều dòng | Thu gọn nhãn trên điện thoại, đặt hướng dẫn xem thiết bị theo ESP32 ngay dưới danh sách. |
| ESP32 | Mã dài bị xuống dòng sớm và phải tìm lại thiết bị khi lên lịch | Dành thêm chiều ngang cho mã thiết bị. Mở bảo trì từ hộp chẩn đoán toàn hệ thống. |
| Cảnh báo an toàn | Trạng thái cảm biến và tiến độ xử lý dễ bị hiểu là một | Tách trạng thái đang báo hoặc hết báo khỏi tiến độ tiếp nhận, ghi kết quả. Bỏ thời điểm bị lặp, nối tới nhà và bảo trì. |
| Sự kiện | Hiện điều hướng kể cả khi chỉ có một trang | Chỉ hiện điều hướng khi có trang trước hoặc sau. Giữ bộ lọc theo thời gian, ESP32, loại sự kiện và cảm biến. |
| Tài khoản | Mô tả đầu trang lặp lại các chức năng tìm kiếm và phân quyền | Bỏ mô tả lặp, giữ xác nhận thay đổi quyền và thao tác tài khoản. |
| Nhật ký quản trị | Khó đối chiếu công việc bảo trì và kết quả sau cảnh báo | Bổ sung bộ lọc bảo trì, nội dung công việc, hạn và kết quả. Trên điện thoại dùng danh sách chọn thay cho nhiều dòng bộ lọc. |
| Bảo trì | Hiển thị nhiều đề mục trống. Lịch sử dài đẩy danh mục firmware xuống dưới | Ẩn nhóm trống và thu gọn lịch sử. Nếu thiết bị đã có lịch, mở danh sách để xem lịch hiện tại. |
| Cài đặt hệ thống | Trạng thái máy chủ phụ thuộc riêng vào kết quả đọc MQTT | Xét phản hồi từ cả cầu nối và API sức khỏe backend. Hiện riêng trạng thái MQTT và đổi tên nút mở chi tiết cầu nối. |

## Kiểm tra tại máy phát triển

- Toàn bộ 109 bài kiểm thử Flutter đạt. Trong đó có 40 bài kiểm thử giao diện admin và báo cáo. Đã kiểm tra bố cục các tab ở 320, 375, 912 và 1366 px, gồm trường hợp tăng cỡ chữ ở 375 px.
- Bốn bộ kiểm thử SQL cục bộ đạt. Đã kiểm tra chạy lại migration, phân quyền, từ chối hoàn tất đợt còn báo, sai phạm vi nhà, kết thúc đúng đợt và ghi nhật ký bảo trì.
- Dart Analyzer không phát hiện vấn đề trong thư mục admin và tệp kiểm thử giao diện admin.

## Khi phát hành

Áp dụng [SQL quản trị](../SUPABASE_ADMIN.sql) trước khi cập nhật ứng dụng. Các đợt cũ còn đủ dữ liệu, đã được tiếp nhận và đã hết báo sẽ xuất hiện trong hàng đợi chờ hoàn tất. Admin kiểm tra từng đợt và ghi kết quả theo [hướng dẫn vận hành](admin.md).

Ảnh xem trước sử dụng dữ liệu kiểm thử. Việc triển khai Supabase, kiểm tra dữ liệu từ board thật và gửi thông báo qua dịch vụ đang vận hành nằm ngoài phần đã xác minh tại máy phát triển.
