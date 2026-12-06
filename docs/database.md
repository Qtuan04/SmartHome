# Lịch sử và Supabase

File database duy nhất: [SUPABASE_ALL_IN_ONE.sql](../SUPABASE_ALL_IN_ONE.sql).

Trong Supabase, mở SQL Editor → New query, dán toàn bộ file và Run. File chạy lại được, không xóa dữ liệu cũ. Dòng kết quả cuối cần có `active_tables=3`, `history_api_ready=true`, `bridge_api_ready=true`.

| Bảng | Vai trò |
|---|---|
| `mqtt_messages` | Bản tin gốc, thời gian nhận và mã chống gửi trùng `ingest_id` |
| `dht_data` | Mẫu nhiệt độ/độ ẩm cho biểu đồ |
| `home_activity_records` | Lịch sử chuẩn hóa thiết bị, gas/lửa, cửa/RFID |

Bộ thu Node.js dùng `home_store_mqtt_batch`: MQTT và DHT được ghi cùng giao dịch, trigger sinh lịch sử. Gửi lại cùng `ingest_id` không nhân đôi dữ liệu. App mới không tự ghi MQTT khi đang dùng chế độ bộ thu.

Tab Hoạt động tải lịch sử theo thiết bị và ngày/tháng đã chọn. Khởi động lại app khôi phục mã thiết bị và khoảng thời gian; nếu bộ nhớ trình duyệt bị xóa thì có thể tìm lại thiết bị từ Supabase.

Lịch sử thời gian bật chỉ tính những đoạn có bản tin, tối đa 20 giây liên tục giữa các mẫu. Khoảng mất kết nối không được mặc định là tắt hoặc an toàn. Số lần bật/tắt tính theo thay đổi trạng thái, không phải số dòng MQTT.

Bộ thu cần chạy và có Internet để nhận dữ liệu lúc app đóng. Hàng đợi trên ổ đĩa chỉ khôi phục các bản tin đã nhận được. Không thể khôi phục đầy đủ bản tin bị mất lúc máy thu tắt hoặc ESP32 mất mạng.

Các bảng cũ được file tổng chuyển sang schema `iothome_archive`. Không xóa dữ liệu trực tiếp chỉ vì thấy nhiều dòng trạng thái định kỳ.

Danh mục quản trị nhà được cài qua [SUPABASE_ADMIN.sql](../SUPABASE_ADMIN.sql). Quản trị viên gán tài khoản Smart Home đã đăng ký và ESP32 đã ghi nhận cho từng nhà. Danh mục dùng để quản lý thông tin nhà. Quyền đăng nhập, điều khiển MQTT và đọc lịch sử vẫn theo cấu hình Smart Home hiện tại.
