# Backend IoTHome

Backend dùng Node.js, gồm API trợ lý cục bộ, bộ thu MQTT, lưu Supabase và gửi Telegram.

Token Telegram chỉ cấu hình ở `backend/.env`. Mã Flutter không chứa token Telegram mặc định. Nếu từng chia sẻ mã nguồn hoặc APK có chứa token cũ, cần đổi token trước khi công bố đồ án. Chế độ gửi Telegram trực tiếp từ app là tùy chọn riêng qua `--dart-define`; không dùng cho bản phân phối.

Ngữ cảnh Về nhà / Rời nhà / Đi ngủ được lưu trong `data/scenes.json` qua API `GET/POST /scenes`. App và web tải lại mỗi 8 giây; cần truy cập cùng backend để dùng chung cấu hình. Không cần chạy thêm SQL. Nút Chạy gửi lệnh qua MQTT từ app đang mở và chờ `request_id` của ESP32; xác nhận này là phản hồi phần mềm, chưa phải bằng chứng thiết bị cơ khí đã hoạt động. Hẹn giờ gửi xuống ESP32; không tự chạy lại ngữ cảnh khi mở app.

Trên màn hình Xiaozhi của app Android hoặc web, bấm nút sóng âm rồi nói “Về nhà”, “Chạy ngữ cảnh Rời nhà” hoặc “Tôi chuẩn bị đi ngủ”. Backend dùng bản cấu hình đã lưu mới nhất, gửi một lệnh MQTT và chỉ báo xác nhận khi trạng thái ESP32 khớp các hành động. Giờ cố định của ngữ cảnh thoại được tính theo giờ Việt Nam. Cần bật `XIAOZHI_ALLOW_HOME_CONTROL=true` để chạy qua thoại.

Với câu dài như “Tắt đèn phòng ngay, giữ quạt chạy thêm 15 phút rồi tắt”, backend kiểm tra tất cả bước trước khi gửi một gói lệnh gồm tắt đèn và hẹn tắt quạt. Nếu backend chưa tự tách được câu, Xiaozhi có thể gọi `iothome_plan_outputs` để đề xuất cách chia câu thành từng đoạn. Các đoạn phải khớp nguyên văn với bản chép lời của phiên hiện tại. Nếu còn thiếu thiết bị, thời gian hoặc thao tác, trợ lý hỏi lại và chưa gửi lệnh.

Trong chỉnh sửa ngữ cảnh, đèn và quạt có hẹn bật/hẹn tắt riêng: sau số phút hoặc giờ cụ thể (lần tới trong 24 giờ). Giờ cụ thể lưu theo phút trong ngày, chỉ đổi thành số giây khi bấm Chạy. Hẹn bật khiến thiết bị tắt để chờ lịch; nếu có cả bật và tắt thì tắt phải sau bật. Lịch mới thay các lịch cũ của cùng thiết bị; quạt hẹn bật dùng tốc độ đang lưu trên ESP32. Không cần cập nhật firmware hay SQL cho phần giao diện này khi firmware đã có timer version 1.

## Nhận dạng câu hỏi tiếng Việt trên Windows

Xiaozhi dùng thêm Vosk để đối chiếu âm thanh khi hỏi nhiệt độ, độ ẩm và tổng quan nhà. Từ thư mục gốc dự án, cài Python 3.12 và chạy các lệnh sau nếu chuyển máy.

~~~powershell
py -3.12 -m venv .tools/risk-env
.tools/risk-env/Scripts/python.exe -m pip install vosk==0.3.45 av==19.1.0 piper-tts==1.9.2
$voice = 'https://huggingface.co/vnhellboy/vietnamese-piper-voices/resolve/main/vits-piper-vi_VN-altotram-medium/vi_VN-altotram-medium.onnx'
Invoke-WebRequest $voice -OutFile .tools/vi_VN-altotram-medium.onnx
Invoke-WebRequest "${voice}.json" -OutFile .tools/vi_VN-altotram-medium.onnx.json
Invoke-WebRequest https://alphacephei.com/vosk/models/vosk-model-small-vn-0.4.zip -OutFile .tools/vn.zip
Expand-Archive .tools/vn.zip .tools
~~~

Khi thiếu mô hình hoặc quá 5 giây xử lý, dịch vụ dùng bản chép lời gốc của Xiaozhi. Bộ nhận dạng bổ sung chỉ sửa câu hỏi đọc dữ liệu.

Giọng trả lời dùng Piper với mô hình [Alto Trầm](https://huggingface.co/vnhellboy/vietnamese-piper-voices). Đặt cả hai tệp ONNX và JSON trong thư mục .tools trước khi chạy dịch vụ.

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

## Chat cục bộ

Flutter gửi câu tiếng Việt đến `/chat`. Backend trả lời từ dữ liệu nhà hoặc đề xuất lệnh đèn phòng, quạt và hẹn giờ theo phút hoặc giờ. Ví dụ “Bật quạt nhẹ và tắt sau 20 phút”. Ứng dụng kiểm tra và thực thi đề xuất. Mỗi câu lệnh cần nêu rõ thiết bị. Hội thoại mở trên web và giọng nói vẫn dùng Xiaozhi.

Các module `ai-history.mjs` và `ai-audit.mjs` xử lý truy vấn lịch sử Supabase và nhật ký AI. Không cần thêm SQL ngoài file tổng. Lịch sử chat lưu cục bộ; nhật ký backend lưu trong `data/ai-audit.json`. Các khoảng thiếu dữ liệu không được mặc định là tắt hoặc an toàn.

## Kiểm tra

- http://127.0.0.1:8787/health: trạng thái trợ lý cục bộ. Kiểm tra MQTT riêng tại /bridge.
- http://127.0.0.1:8787/bridge: trạng thái MQTT, hàng đợi và lần ghi thành công.

```powershell
cd backend
npm test
cd ../test/sql; npm test   # kiểm thử SQL trên PostgreSQL nhúng (PGlite)
```

## Trợ lý AI (Xiaozhi / chat)

Luồng xử lý: câu hỏi → `smart-assistant.mjs` (hiểu tiếng Việt, truy vấn đúng dữ liệu, trả lời ngắn) → nếu là lệnh điều khiển thì chuyển cho `xiaozhi-home.mjs` (chỉ báo thành công khi ESP32 xác nhận đúng `request_id`).

| Module | Vai trò |
| --- | --- |
| `vi-nlu.mjs` | Chuẩn hóa tiếng Việt (viết tắt, Telex, lỗi nhận dạng giọng nói, “của/cửa”, “cháy/chạy”, “đến/đèn”), nhận diện nhiều đối tượng, khoảng thời gian (hôm nay, hôm qua, tuần/tháng/năm, “3 ngày qua”, “từ 1/12 đến 5/12”, “từ 8h đến 10h hôm qua”, “chiều hôm qua”…), phép tính (trung bình, cao/thấp nhất, số lần, thời lượng, lần gần nhất, tăng/giảm, so sánh). |
| `vi-time.mjs` | Lịch và định dạng giờ theo `Asia/Ho_Chi_Minh`. |
| `home-data.mjs` | Truy vấn Supabase: thống kê cảm biến kèm thời điểm, lần bật/tắt gần nhất, gom bản ghi cảnh báo thành **đợt** (bắt đầu, kết thúc, thời lượng), báo động cửa, sự kiện cửa. |
| `smart-assistant.mjs` | Ghép câu trả lời, ngữ cảnh hội thoại 30 phút (“còn hôm qua”, “thế còn quạt”, “cao nhất thì sao”, “tắt đi”), phân biệt mất kết nối / thiếu dữ liệu / bình thường. |
| `command-log.mjs` | Nhật ký lệnh: nguồn (chat, giọng nói, MCP, quy tắc tự động), trạng thái trước, yêu cầu, kết quả, thời điểm gửi và thời điểm ESP32 xác nhận. Lưu `data/command-log.json` và bảng Supabase `device_command_log`. |

Cơ sở dữ liệu: chạy `supabase/migrations/20261219_ai_assistant.sql` (đã gộp vào cuối `SUPABASE_ALL_IN_ONE.sql`) trong SQL Editor. File chỉ thêm bảng `device_command_log`, hàm `home_log_device_command` và `home_sensor_stats`; không xóa hay sửa dữ liệu cũ. Khi chưa chạy SQL, backend vẫn hoạt động: nhật ký lệnh lưu cục bộ và thống kê được tính từ các bản ghi `dht_data`.

Gợi ý vai trò cho agent trong Xiaozhi Console (phần lời thoại do máy chủ Xiaozhi sinh, backend không sửa được):

> Bạn là trợ lý nhà thông minh IoTHome. Trả lời tiếng Việt trực tiếp, ngắn gọn, lịch sự, không dùng từ đệm như “nè”, “rồi nè”. Mọi câu hỏi về nhiệt độ, độ ẩm, nóng/lạnh, ánh sáng, đèn, quạt, cửa, khí gas, cháy, cảnh báo, lịch sử, thống kê, an toàn ngôi nhà đều gọi công cụ `iothome_home_request` với nguyên văn câu nói và đọc lại đúng kết quả. Câu hỏi nóng/lạnh/nhiệt độ mặc định là trong nhà, không phải thời tiết; chỉ tra thời tiết khi người dùng nói rõ ngoài trời, dự báo hoặc địa danh. Không tự bịa số liệu, thời gian hay kết quả điều khiển.

Bản backend hiện chỉ lắng nghe trên máy tính này (127.0.0.1). Muốn dùng AI từ điện thoại hoặc web đã deploy cần backend HTTPS có xác thực.
