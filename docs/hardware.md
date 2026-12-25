# Phần cứng đang dùng

Firmware chính: [smart_home_current.ino](../firmware/smart_home_current/smart_home_current.ino). Mở file này trong Arduino IDE. Các sketch trong `firmware/diagnostics` chỉ dùng kiểm tra riêng từng linh kiện.

| Thiết bị | Kết nối trong firmware |
|---|---|
| Đèn phòng | GPIO25 |
| Quạt PWM | GPIO19 |
| DHT22 | GPIO4 |
| Gas MQ | AO GPIO34, DO GPIO21 |
| Cảm biến lửa | AO GPIO35, DO GPIO39 |
| Còi | GPIO18, kích hoạt mức thấp |
| Đèn sân | GPIO2 |
| Servo cửa | GPIO17 |
| RFID RC522 | SS13, SCK14, MOSI23, MISO32, RST33 |
| Bus I2C | SDA16, SCL15 |
| LCD I2C | Địa chỉ 0x27 |
| BH1750 | Địa chỉ quan sát trên mô hình: 0x23 |

Đối chiếu lại nhãn chân và mức điện áp của đúng module bạn đang dùng trước khi nối. Không suy ra điện áp cấp từ tên GPIO.

Các cấu hình hiện tại:

- Quạt Nhẹ/Vừa/Mạnh: PWM 215/235/255, có xung khởi động.
- Hẹn bật/tắt đèn và quạt một lần; hẹn chạy trên ESP32 và hủy khi mất nguồn/khởi động lại.
- Đèn sân tự bật dưới 60 lux, tắt từ 80 lux.
- Cửa mặc định tự đóng sau 5 giây, chỉnh được trong app; tối đa 8 thẻ RFID.
- Thẻ lạ 3 lần trong 60 giây kích hoạt cảnh báo cửa 10 giây.
- Gas: ADC từ 1500 trở lên. Lửa: D0 thấp và ADC dưới 2000. Ngưỡng do firmware thiết lập.
- Chưa có cảm biến xác nhận cửa đóng thực tế; trạng thái cửa phản ánh lệnh servo.

Các chức năng mưa, khoảng cách và giàn phơi đã được bỏ khỏi mô hình hiện tại.

## Kiểm chứng trước buổi bảo vệ

Build thành công chỉ xác nhận mã biên dịch được. Cần ghi video hoặc lập bảng kết quả chạy trên mô hình thật cho các ca sau; không tự điền “đạt” nếu chưa thử:

| Ca thử | Kết quả cần quan sát và ghi lại |
|---|---|
| Đèn phòng và đèn sân | Bật/tắt đúng đầu ra; trạng thái app/web khớp; chế độ lux không nhấp nháy ở ngưỡng |
| Quạt | Khởi động và duy trì quay ở cả Nhẹ/Vừa/Mạnh; ghi nguồn cấp và tốc độ PWM |
| Hẹn giờ | Đèn/quạt bật và tắt đúng thứ tự, kể cả qua nửa đêm và khi đóng ứng dụng; đo độ trễ thực tế |
| RFID | Thẻ đã đăng ký mở cửa; thẻ lạ bị từ chối; ba lần thẻ lạ gây còi; thêm/đổi tên/xóa và khởi động lại vẫn đúng |
| Servo | Đóng/mở và tự đóng theo thời gian đã chọn; không coi trạng thái servo là bằng chứng cửa đã khóa cơ khí |
| Gas và lửa | Đo mẫu bình thường, mẫu kích thích và lúc hồi phục; đối chiếu còi, app và Telegram; báo rõ ngưỡng ADC, không gọi là ppm đã hiệu chuẩn |
| Một còi dùng chung | Cảnh báo gas/lửa có ưu tiên; dừng báo động RFID không tắt cảnh báo gas/lửa |
| LCD/DHT/BH1750 | Có dữ liệu thật, lỗi cảm biến hiện rõ; không trình bày số cũ là số hiện tại |
| Mất mạng | Ngắt kết nối rồi phục hồi: còi cục bộ vẫn làm việc; MQTT kết nối lại; ghi nhận phần dữ liệu không thu được |
| Lịch sử | Đóng app, thao tác thiết bị bằng nguồn hợp lệ, mở lại; dữ liệu lên Supabase và tổng khớp biểu đồ |
| AI | Hỏi trạng thái/lịch sử; điều khiển đèn/quạt; kiểm tra lệnh servo cửa theo quyền của từng luồng, câu phủ định và yêu cầu thiếu thông tin |

Mỗi ca nên ghi số lần thử, số lần thành công, thời gian phản hồi và điều kiện mạng/nguồn. Cần xác nhận yêu cầu cụ thể với giảng viên hướng dẫn.

Rà soát ngày 22/11/2026 đã sửa firmware để từ chối lệnh thiếu `device` hoặc sai mã thiết bị. Cần nạp lại firmware để áp dụng sửa đổi này trên ESP32; biên dịch không tự cập nhật bo mạch. Điều này ngăn lệnh nhầm trên topic dùng chung, không thay thế xác thực MQTT. Broker công cộng và phân quyền Supabase cho mô hình một chủ nhà chưa phù hợp vận hành nhà thật.
