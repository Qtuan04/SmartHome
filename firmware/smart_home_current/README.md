# Firmware hiện tại

Mở `smart_home_current.ino` trong Arduino IDE và nạp vào ESP32. Bản cửa mới báo `home-remote-v8-shared-alarm` trên Serial Monitor 115200 và trong MQTT.

## Cửa và RFID

- Servo: GPIO17; RFID: SS13, SCK14, MOSI23, MISO32, RST33.
- Mở/Đóng trực tiếp từ app. Tự đóng mặc định sau 5 giây; chỉnh 1–300 giây hoặc tắt tự đóng.
- Giữ cửa mở tạm ngừng tự đóng. Bỏ giữ sẽ đếm lại thời gian; bấm Đóng sẽ kết thúc giữ mở.
- Cài đặt tự đóng và thời gian được lưu NVS. Khởi động lại đưa servo về đóng, hủy giữ mở.
- Giữ lại thẻ cũ khi nâng cấp, dưới tên “The da luu”. Tối đa 8 thẻ, mỗi thẻ có UID và tên.
- Bấm Thêm thẻ, nhập tên tối đa 20 ký tự rồi quẹt thẻ trong 30 giây. Đăng ký không mở cửa. Không tự nhận thẻ đầu tiên sau khi xóa hết thẻ.
- App cho phép đổi tên và xóa từng thẻ. Chỉ cập nhật dữ liệu sau khi lưu thành công.
- Nhật ký ghi nguồn app/RFID/tự đóng và tên thẻ. ESP32 đệm tối đa 16 sự kiện trong RAM khi mất MQTT; đệm mất khi khởi động lại. App lưu tối đa 200 sự kiện đã nhận.
- Thời gian sự kiện dùng đồng hồ mạng khi đã đồng bộ; nếu chưa có giờ mạng, app dùng giờ nhận sự kiện.
- Trạng thái cửa phản ánh lệnh servo, chưa phải xác nhận cơ khí từ cảm biến cửa.

## Giao thức

`esp32/device/state`: `door_controls_version: 1`, `door_open`, `door_ready`, `door_hold`, `door_auto_close`, `door_close_s`, `door_close_remaining_s`, `rfid_cards`, `rfid_ready`, `card_storage_ready`, `rfid_enrolling`, `door_error`.

Lệnh qua `esp32/light/cmd`, kèm `device` và `request_id`:

- `{"door":"open"}` / `{"door":"close"}`
- `{"door_hold":true}` / `{"door_hold":false}`
- `{"door_auto_close":true}` / `{"door_close_s":10}`
- `{"rfid_enroll":true,"rfid_name":"Tuấn"}` / `{"rfid_enroll":false}`
- `{"rfid_rename":"AABBCCDD","rfid_name":"Tên mới"}`
- `{"rfid_delete":"AABBCCDD"}`

Sự kiện không retained qua `esp32/door/event`, có `event_id` để app bỏ qua bản trùng.

## Chẩn đoán RFID

Bản v7 đánh thức thẻ bằng WUPA, chống đọc lặp khi giữ thẻ và kiểm tra lại thanh ghi/anten mỗi 5 giây. Nhấc thẻ khỏi đầu đọc ít nhất 1 giây để tạo lần quẹt mới. Serial có dòng [RFID] LIVE và UID khi đọc thành công. MQTT thêm rfid_version, rfid_last_uid, rfid_scan_count và rfid_last_status. STATUS_TIMEOUT khi không có thẻ là bình thường.

## Một còi cho gas, lửa và thẻ lạ

- Còi GPIO18 giữ nguyên, chỉ tác vụ alarms điều khiển chân còi.
- Quẹt thẻ chưa đăng ký 3 lần trong 60 giây kể từ lần đầu sẽ báo động cửa 10 giây. Giữ thẻ trong vùng đọc chỉ tính một lần; nhấc ra ít nhất 1 giây trước lần tiếp theo.
- Quẹt thẻ hợp lệ xóa bộ đếm sai. Đăng ký thẻ hợp lệ trên app không tính là lần quẹt sai. Khi đang báo động, quẹt sai thêm không kéo dài thời gian còi.
- RFID kêu nhịp 500 ms; gas/lửa có ưu tiên, kêu nhịp 200 ms và không bị giới hạn bởi thời gian báo động cửa.
- App gửi `{"door_alarm_clear":true}` để dừng riêng báo động cửa. Lệnh này không thay đổi trạng thái gas/lửa và không tắt nguồn cảnh báo của chúng.
- MQTT thêm `door_alarm_version:1`, `door_alarm`, `door_denied_count`, `door_alarm_remaining_s` cùng sự kiện `security_alarm` / `security_cleared`.
- Bộ đếm sai và báo động cửa ở RAM, được xóa khi khởi động lại ESP32. Chức năng phụ thuộc đầu đọc nhận được UID thực tế.