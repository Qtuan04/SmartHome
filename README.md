# Nhà của Tuấn

Mô hình nhà thông minh: Flutter, ESP32, MQTT, Supabase, Telegram và trợ lý Gemini.

## Phạm vi AI và yêu cầu tốt nghiệp

Trợ lý web dùng bộ phân loại Naive Bayes huấn luyện cục bộ từ các câu mẫu tiếng Việt trong `backend/src/home-intents.mjs`. Mô hình phân loại lệnh điều khiển, truy vấn hiện tại, truy vấn lịch sử và hội thoại khác. Backend kiểm tra câu lệnh rõ ràng trước khi gửi MQTT, lấy số liệu hiện tại từ ESP32 và lịch sử từ Supabase. Xiaozhi xử lý hội thoại ngoài phạm vi dữ liệu nhà. Một số màn hình ngoài web vẫn dùng Gemini.

Chạy `node --test test/xiaozhi-home.test.mjs` trong thư mục `backend` để kiểm tra bộ câu giữ riêng và các đường xử lý. Đây là bộ câu kiểm tra nhỏ do dự án tạo. Đánh giá đồ án cần bổ sung câu nói thực tế và báo cáo precision, recall, F1 cùng ma trận nhầm lẫn.

Kiểm thử phần cứng và kết quả đo thực nghiệm trước bảo vệ: xem [bảng kiểm chứng mô hình](docs/hardware.md#kiểm-chứng-trước-buổi-bảo-vệ). Các kiểm thử phần mềm không thay thế kiểm chứng trực tiếp trên thiết bị.

## Các file cần dùng

| Đường dẫn | Nội dung |
|---|---|
| `lib/main.dart` | Điểm khởi động app |
| `lib/core/` | Kết nối MQTT, Supabase, bộ thu nền và cấu hình |
| `lib/features/` | Giao diện và xử lý từng chức năng |
| `backend/src/` | API Gemini, truy vấn lịch sử, nhật ký AI và bộ thu MQTT |
| `backend/test/` | Kiểm thử backend |
| `backend/.env` | Khóa và cấu hình riêng của máy, không đưa lên Git |
| `backend/data/` | Hàng đợi, trạng thái cảnh báo, nhật ký đang sử dụng; không xóa |
| `firmware/smart_home_current/` | Firmware hiện tại để nạp ESP32 |
| `firmware/diagnostics/` | Sketch kiểm tra riêng RFID và servo, không phải firmware chính |
| `SUPABASE_ALL_IN_ONE.sql` | File SQL duy nhất để tạo/cập nhật database |
| `docs/` | Hướng dẫn phần cứng, database và Android |
| `test/` | Kiểm thử Flutter và PostgreSQL |
| `.tools/node/` | Node portable trên máy này, không đưa lên Git |

## Chạy app

Cài Flutter và chạy từ thư mục project:

```powershell
flutter pub get
flutter run -d chrome --web-port 5000
```

Dùng cùng địa chỉ/cổng trình duyệt để giữ nguyên bộ nhớ cục bộ. Dữ liệu lịch sử chính nằm trên Supabase.

### Cấu hình đăng ký tài khoản

Ứng dụng dùng tên đăng nhập và mật khẩu. Supabase Auth lưu tên đăng nhập dưới dạng định danh nội bộ có hậu tố `@iothome.invalid`. Trong Supabase Dashboard, vào **Authentication → Providers → Email**, bật nhà cung cấp **Email**, cho phép đăng ký tài khoản và tắt **Confirm email** để Supabase cấp phiên ngay khi đăng ký. Tài khoản cũ dùng địa chỉ đã đăng ký trong ô **Tên đăng nhập**.

## Trang quản trị

Đăng nhập bằng tài khoản quản trị để mở **Tổng quan vận hành**. Khi tạo nhà, nhập tên đăng nhập của chủ nhà đã đăng ký trên Smart Home. Chọn **Nhà → Xem vận hành** để xem MQTT, ESP32 và sự kiện của nhà đã chọn. Dùng **Cấu hình** trên danh sách nhà để cập nhật thành viên và gán ESP32. Các thao tác quản lý nhà cần API trong **SUPABASE_ADMIN.sql**.

Nếu đã cài trang quản trị trước đây, chạy lại [SUPABASE_ADMIN.sql](SUPABASE_ADMIN.sql) để cập nhật phần dữ liệu cho biểu đồ, cảm biến và nhật ký. Quyền admin đã cấp được giữ khi chạy lại. Nếu màn hình báo thiếu API xem dữ liệu theo nhà, hãy chạy toàn bộ file trong SQL Editor của đúng dự án Supabase mà app đang dùng. Kết quả `house_dashboard_ready = true` xác nhận hàm đã được cài và cấp quyền gọi. Sau đó bấm **Thử lại** trong app.

1. Nếu chưa khởi tạo các bảng lịch sử, chạy [SUPABASE_ALL_IN_ONE.sql](SUPABASE_ALL_IN_ONE.sql).
2. Chạy [SUPABASE_ADMIN.sql](SUPABASE_ADMIN.sql) trong **Supabase → SQL Editor**.
3. Tài khoản quản trị của dự án là `tuannee2` và chủ nhà là `tuannee`. Nếu cần cấp quyền lần đầu, mở **Authentication → Users**, xác minh đúng tài khoản `tuannee2` rồi thay UUID mẫu bên dưới bằng UUID của tài khoản đó. Khi cập nhật một danh mục chỉ có một nhà gán nhầm cho `tuanne` hoặc `tuannee2`, script chuyển chủ nhà sang `tuannee` và giữ nguyên mã nhà, thành viên khác và ESP32. Nếu có nhiều nhà, dùng **Cấu hình** trên đúng nhà để cập nhật chủ nhà.

```sql
insert into iothome_admin.members (user_id)
select id from auth.users
where id = '00000000-0000-0000-0000-000000000000'::uuid
  and email_confirmed_at is not null
on conflict do nothing;
```

Đăng xuất rồi đăng nhập bằng tài khoản admin riêng sau khi cấp quyền. Quản trị viên có thể cấp hoặc thu hồi quyền quản trị của tài khoản khác ngay trong app. Những thay đổi này được ghi vào `iothome_admin.role_changes` và kiểm tra quyền trên Supabase. Có thể chạy lại file SQL khi cần cập nhật.

## Bộ thu nền và AI

### Trợ lý giọng nói Xiaozhi trên laptop

Trên web app, mở **Trợ lý Nhà Tuấn** trên localhost. Trong Chrome, bấm **mic** để chép lời tiếng Việt vào ô nhập, sau đó sửa và bấm gửi. Bấm **sóng âm** để bắt đầu trò chuyện trực tiếp. Trình duyệt gửi câu nói sau khoảng 0,9 giây im lặng và tự nghe tiếp sau khi Xiaozhi trả lời. Bấm lại nút sóng âm để kết thúc. Với tin nhắn chữ thông thường, backend dùng eSpeak NG chuyển văn bản tiếng Việt thành âm thanh cục bộ và gửi qua phiên Xiaozhi.

Câu hỏi về dữ liệu nhà được xử lý trực tiếp trong IotHome trước bước chuyển chữ thành âm thanh. Các chức năng gồm trạng thái cảm biến và thiết bị, lịch sử theo ngày hoặc tháng, bật/tắt quạt, đèn phòng và đèn sân. Agent thoại có thể gọi `iothome_home_request` qua MCP. Đặt `XIAOZHI_ALLOW_HOME_CONTROL=true` nếu muốn cho agent thoại gửi lệnh bật/tắt qua công cụ này.

Gõ “Tìm trên web về cảm biến độ ẩm” để tra cứu và mở các nguồn ngay trong chat. Mặc định backend tìm trên Wikipedia tiếng Việt. Đặt `BRAVE_SEARCH_API_KEY` trong `backend/.env` rồi khởi động lại để tìm trên nhiều website qua Brave Search. Agent thoại có công cụ MCP `iothome_web_search` cho yêu cầu tra cứu.

Backend trên Windows đọc cấu hình hội thoại từ py-xiaozhi đã kích hoạt trên cùng máy. Có thể đặt `XIAOZHI_CLIENT_CONFIG` trong `backend/.env` nếu file `config.json` nằm ở thư mục khác.

Xiaozhi dùng micro và loa laptop qua [py-xiaozhi cho Windows](https://github.com/huangjunsen0406/py-xiaozhi). Backend IotHome kết nối MCP với agent Xiaozhi, đọc nhiệt độ từ bộ thu MQTT và gửi lệnh đèn chính cho ESP32.

1. Cài và mở py-xiaozhi theo hướng dẫn của dự án. Cấp quyền micro trong Windows và liên kết client với tài khoản Xiaozhi bằng mã kích hoạt trên client.
2. Mở agent đang gắn với client trong [Xiaozhi Console](https://xiaozhi.me). Trong phần mở rộng, lấy địa chỉ MCP theo [hướng dẫn Xiaozhi](https://docs.xiaozhi.me/en/mcp/quickstart.html). Lưu địa chỉ vào `XIAOZHI_MCP_ENDPOINT` trong `backend/.env` trên máy bạn. Địa chỉ chứa thông tin xác thực.
3. Đặt `XIAOZHI_ALLOW_LIGHT=true` nếu muốn agent bật/tắt đèn chính. Khởi động lại backend đang chạy để nạp cấu hình. Nếu dùng tác vụ Windows `IotHome-BackgroundBridge`, khởi động lại tác vụ đó. Nếu chạy bằng terminal, dừng phiên cũ rồi chạy `backend/start.ps1`.
4. Làm mới danh sách MCP trong Console và kiểm tra `iothome_get_temperature`. Khi đã bật quyền đèn, danh sách cũng hiện `iothome_set_light`. Mở mic trong py-xiaozhi và thử “Nhiệt độ trong nhà bao nhiêu?” rồi “Bật đèn chính”.

Phép thử cần ESP32 đang chạy firmware hiện tại và gửi dữ liệu cho đúng `BRIDGE_DEVICE_ID`. Kết quả nhiệt độ cần dữ liệu trong 20 giây gần nhất. Lệnh đèn chờ tối đa 10 giây để ESP32 xác nhận trạng thái.

Xem [hướng dẫn backend](backend/README.md) và [cách vận hành bộ thu nền](backend/BRIDGE_SETUP.md).

Máy hiện tại đã có tác vụ Windows `IotHome-BackgroundBridge`. Nếu tác vụ đang chạy thì không mở thêm backend trên cổng 8787.

```powershell
# Kiểm tra
Invoke-RestMethod http://127.0.0.1:8787/bridge
# Khởi động lại sau khi sửa cấu hình/backend
powershell -ExecutionPolicy Bypass -File backend/restart-service.ps1
```

Máy chạy bộ thu cần bật, không ngủ và có Internet. Đóng app vẫn ghi lịch sử/gửi Telegram; tắt máy sẽ ngừng thu. Bản backend hiện chỉ cho truy cập từ cùng máy tính.

## Database và phần cứng

- Chỉ chạy [SUPABASE_ALL_IN_ONE.sql](SUPABASE_ALL_IN_ONE.sql), không cần SQL bổ sung khác.
- [Lịch sử và database](docs/database.md).
- [Sơ đồ chân và firmware đang dùng](docs/hardware.md).
- [Chi tiết firmware](firmware/smart_home_current/README.md).

## Kiểm thử

```powershell
flutter test
# Backend (Node có trong PATH)
cd backend
npm ci
npm test
```

Kiểm thử SQL: `cd test/sql`, chạy `npm ci` rồi `npm test`. Trên máy này có thể gọi `.tools/node/node.exe` trực tiếp nếu chưa cài Node vào PATH.

Giữ các thư mục nền tảng Android/iOS/Linux/macOS và `web` để Flutter build đúng. `build`, `.dart_tool`, `node_modules`, `.tools` là dữ liệu sinh tự động hoặc công cụ cục bộ; không đưa vào Git. Không xóa hồ sơ Chrome trong `.dart_tool` nếu còn cần dữ liệu app lưu cục bộ.

Trên Windows, nếu Flutter báo cần quyền tạo symlink khi chạy pub get, bật Developer Mode trong Settings rồi chạy lại. Việc này liên quan đến các plugin nền tảng desktop; bản web được kiểm tra riêng.
