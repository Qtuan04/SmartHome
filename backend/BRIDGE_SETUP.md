# Bộ thu nền IoTHome

Bộ thu MQTT chạy trong cùng backend với trợ lý IoTHome, độc lập với Flutter. Nó nhận dữ liệu của đúng `BRIDGE_DEVICE_ID`, ghi Supabase và gửi Telegram khi có gas/lửa. App đóng vẫn hoạt động nếu máy tính chạy bộ thu còn bật, không ngủ và có Internet.

## Trên máy hiện tại

Đã chuẩn bị cấu hình `.env` từ project, cài MQTT.js và tác vụ Windows **IotHome-BackgroundBridge**. Tác vụ chạy ẩn khi đăng nhập, tự khởi động lại tiến trình nếu bị lỗi. Không cần mở lại `start.ps1` khi dịch vụ đã chạy: sẽ trùng cổng 8787.

**Cần chạy lại toàn bộ SUPABASE_ALL_IN_ONE.sql trên Supabase một lần.** File vẫn giữ 3 bảng chính và dữ liệu cũ; bổ sung `ingest_id` cùng RPC `home_store_mqtt_batch`. Không cần file SQL lẻ khác, không cần nạp ESP32.

Sau đó cập nhật/reload app mới để app ngừng tự ghi MQTT và tự gửi Telegram. Bản mới mặc định dùng bộ thu; không bật `USE_BRIDGE=false` khi bộ thu đang chạy.

## Kiểm tra hoạt động

Mở http://127.0.0.1:8787/bridge hoặc xem Cài đặt → Bộ thu nền:

- `mqtt_connected: true`: đã nối broker.
- `last_received_at`: lần cuối nhận bản tin sống từ đúng ESP32.
- `last_saved_at`: lần cuối lưu thành công trên Supabase.
- `queued`: bản tin đang chờ lưu (thường tăng ngắn rồi về 0).
- `database_error`: hướng dẫn nếu chưa chạy SQL hoặc Supabase lỗi.
- `telegram_configured`: có token và chat ID, chưa chứng minh gửi được đến Telegram.
- `telegram_enabled`: công tắc toàn hệ thống, được lưu trong backend/data/settings.json.

Log tại `backend/data/service.log`. Các file trong `backend/data/queue` là dữ liệu chưa xác nhận đã lưu: **không xóa thư mục này khi còn hàng đợi**. Thư mục dữ liệu và `.env` không đưa lên Git.

## Kiểm tra thực tế

1. Chạy SQL tổng và kiểm tra `bridge_api_ready=true` ở dòng kết quả.
2. Tải app web mới, xem Bộ thu nền đã kết nối, `last_saved_at` cập nhật.
3. Đóng mọi tab app; giữ máy tính bật. Bật/tắt thiết bị bằng phần cứng nếu có, hoặc chờ cảm biến ghi mẫu.
4. Mở lại app → Hoạt động → chọn đúng ngày. Mẫu trong khoảng đóng app phải xuất hiện.
5. Có thể thử cảnh báo theo cách bạn đang kiểm thử mô hình, không tạo lửa/rò gas thật để thử. Bộ thu gửi Telegram mà không cần app; chưa có kiểm chứng cảm biến thật từ trợ lý.

## Cách tránh dữ liệu trùng

Bộ thu tạo UUID và ghi bản tin ra đĩa trước khi gửi. RPC ghi MQTT + DHT trong cùng giao dịch; trigger hiện có tạo lịch sử thiết bị/an toàn/ra vào. UUID có unique index nên gửi lại cùng bản tin sau lỗi mạng không nhân đôi. Thời điểm lưu theo lúc bộ thu nhận bản tin, không phải lúc hết lỗi Supabase. Các bản tin trạng thái định kỳ khác nhau vẫn được giữ để tính thời gian hoạt động.

Bản tin retained khi vừa subscribe được bỏ qua để tránh ghi một trạng thái cũ thành thời điểm mới. Luồng thu nhận chỉ lưu dữ liệu cảm biến và trạng thái. Trợ lý có thể dùng cùng kết nối MQTT để gửi lệnh và chờ ESP32 phản hồi. Gas/lửa gửi một thông báo mỗi đợt phát hiện, ghi trạng thái đợt cảnh báo ra đĩa để không báo lặp khi restart. Nếu Telegram nhận được tin nhưng mạng đứt trước khi xác nhận về bộ thu, lần thử lại vẫn có thể trùng; Telegram không cung cấp khóa chống trùng cho sendMessage.

## Giới hạn

- ESP32 hiện publish QoS 0: nếu máy thu tắt/ngủ, mất broker hoặc Internet giữa ESP32 và broker thì không bảo đảm thu được bản tin trong khoảng đó. SQL và hàng đợi không thể phục hồi dữ liệu chưa từng nhận. Còi/quy tắc cục bộ của ESP32 vẫn độc lập.
- Mất Supabase nhưng MQTT còn hoạt động: giữ tối đa 50.000 bản tin chờ trên máy, thử lại. Vượt mức sẽ báo lỗi và đếm `dropped`; cần xử lý kết nối/dung lượng ngay.
- Telegram cần Internet. Chỉ thử lại khi cảnh báo còn hiệu lực; cảnh báo đã hết sẽ không gửi muộn.
- Dịch vụ hiện chạy khi người dùng Windows đăng nhập. Tắt máy hoặc đăng xuất sẽ dừng thu; muốn chạy 24/7 độc lập máy cá nhân, chuyển backend lên máy chủ luôn bật hoặc Raspberry Pi.
- Broker công cộng và quyền Supabase vẫn ở mức mô hình một nhà; không phải hệ thống nhiều người dùng production.

## Quản lý dịch vụ Windows

```powershell
# Dừng (cả AI lẫn bộ thu)
Stop-ScheduledTask -TaskName IotHome-BackgroundBridge
# Khởi động
Start-ScheduledTask -TaskName IotHome-BackgroundBridge
# Khởi động lại sau khi sửa .env hoặc code backend
powershell -ExecutionPolicy Bypass -File backend/restart-service.ps1
# Gỡ tự chạy, giữ nguyên dữ liệu hàng đợi
powershell -ExecutionPolicy Bypass -File backend/uninstall-service.ps1
```

Nếu chuyển sang máy mới: cài Node.js 22+, `cd backend; npm ci`, cấu hình `.env`, chạy SQL tổng rồi cài bằng `install-service.ps1`. Chạy **một bộ thu** cho một thiết bị, tránh hai máy cùng ghi.


