# Backend Nhà Tuấn

Backend dùng Node.js, gồm API Gemini, bộ thu MQTT, lưu Supabase và gửi Telegram.

Khóa Gemini và token Telegram chỉ cấu hình ở `backend/.env`. Mã Flutter không chứa token Telegram mặc định. Nếu từng chia sẻ mã nguồn hoặc APK có chứa token cũ, cần đổi token trước khi công bố đồ án. Chế độ gửi Telegram trực tiếp từ app là tùy chọn riêng qua `--dart-define`; không dùng cho bản phân phối.

Ngữ cảnh Về nhà / Rời nhà / Đi ngủ được lưu trong `data/scenes.json` qua API `GET/POST /scenes`. App và web tải lại mỗi 8 giây; cần truy cập cùng backend để dùng chung cấu hình. Không cần chạy thêm SQL. Nút Chạy gửi lệnh qua MQTT từ app đang mở và chờ `request_id` của ESP32; xác nhận này là phản hồi phần mềm, chưa phải bằng chứng thiết bị cơ khí đã hoạt động. Hẹn giờ gửi xuống ESP32; không tự chạy lại ngữ cảnh khi mở app.

Trong chỉnh sửa ngữ cảnh, đèn và quạt có hẹn bật/hẹn tắt riêng: sau số phút hoặc giờ cụ thể (lần tới trong 24 giờ). Giờ cụ thể lưu theo phút trong ngày, chỉ đổi thành số giây khi bấm Chạy. Hẹn bật khiến thiết bị tắt để chờ lịch; nếu có cả bật và tắt thì tắt phải sau bật. Lịch mới thay các lịch cũ của cùng thiết bị; quạt hẹn bật dùng tốc độ đang lưu trên ESP32. Không cần cập nhật firmware hay SQL cho phần giao diện này khi firmware đã có timer version 1.

## Cấu trúc

- `src/`: mã nguồn backend.
- `test/`: kiểm thử bằng phản hồi giả lập, không gọi AI trả phí.
- `bootstrap.mjs`: nạp `.env`, mở API và khởi động bộ thu.
- `.env`: cấu hình riêng, không đưa lên Git.
- `data/`: hàng đợi và trạng thái đang hoạt động. Không xóa khi còn dữ liệu chờ.

## Chạy

Máy hiện tại đã có tác vụ Windows `IotHome-BackgroundBridge`. Tác vụ này chạy cả AI và bộ thu. Không chạy thêm `start.ps1` khi tác vụ đang chiếm cổng 8787.

Tác vụ kiểm tra khởi chạy mỗi phút; `IgnoreNew` giữ một phiên duy nhất nếu đang chạy. Nếu tiến trình bị ngắt, tác vụ sẽ chạy lại ở lượt tiếp theo. `restart-service.ps1 -StopOnly` vô hiệu hóa tác vụ để dừng hẳn; chạy lại không có `-StopOnly` sẽ bật lại. Máy vẫn cần đang bật và người dùng đã đăng nhập Windows.

```powershell
# Khởi động lại dịch vụ đang cài, kể cả tiến trình Node con
powershell -ExecutionPolicy Bypass -File backend/restart-service.ps1
# Chạy trực tiếp nếu không dùng tác vụ nền
powershell -ExecutionPolicy Bypass -File backend/start.ps1
```

Các script ưu tiên Node portable trong `.tools/node`, sau đó mới tìm Node trên PATH. Trên máy khác: cài Node.js 22 trở lên, chạy `npm ci` trong thư mục backend, tạo `.env` theo `.env.example`.

Xem [BRIDGE_SETUP.md](BRIDGE_SETUP.md) để cài/gỡ tác vụ tự chạy và kiểm tra việc lưu dữ liệu.

## Gemini

Tạo khóa ở https://aistudio.google.com/apikey và lưu vào `GEMINI_API_KEY` trong `.env`. Không đưa khóa vào Flutter hoặc firmware. Model được chọn bằng `GEMINI_MODEL`; hạn mức phụ thuộc project Google.

App gửi câu tiếng Việt và ngữ cảnh gần nhất. Model trả đề xuất có JSON Schema. Backend và Flutter cùng kiểm tra lệnh; app chờ đúng `request_id` từ ESP32 mới báo xác nhận. AI chỉ điều khiển đèn phòng/quạt và hẹn giờ, không mở cửa hoặc tắt cảnh báo an toàn.

Các module `ai-history.mjs` và `ai-audit.mjs` xử lý truy vấn lịch sử Supabase và nhật ký AI. Không cần thêm SQL ngoài file tổng. Lịch sử chat lưu cục bộ; nhật ký backend lưu trong `data/ai-audit.json`. Các khoảng thiếu dữ liệu không được mặc định là tắt hoặc an toàn.

## Kiểm tra

- http://127.0.0.1:8787/health: có cấu hình AI; `ready=true` chưa xác nhận khóa và hạn mức hợp lệ.
- http://127.0.0.1:8787/bridge: trạng thái MQTT, hàng đợi và lần ghi thành công.

```powershell
cd backend
npm test
```

Bản backend hiện chỉ lắng nghe trên máy tính này (127.0.0.1). Muốn dùng AI từ điện thoại hoặc web đã deploy cần backend HTTPS có xác thực.
