# IoTHome

Mô hình nhà thông minh: Flutter, ESP32, MQTT, Supabase, Telegram và trợ lý tiếng Việt.

## Phạm vi AI và yêu cầu tốt nghiệp

Trợ lý web dùng bộ phân loại Naive Bayes huấn luyện cục bộ từ các câu mẫu tiếng Việt trong `backend/src/home-intents.mjs`. Mô hình phân loại lệnh điều khiển, truy vấn hiện tại, truy vấn lịch sử và hội thoại khác. Backend kiểm tra câu lệnh rõ ràng trước khi gửi MQTT, lấy số liệu hiện tại từ ESP32 và lịch sử từ Supabase. Xiaozhi xử lý hội thoại ngoài phạm vi dữ liệu nhà.

Chạy `node --test test/xiaozhi-home.test.mjs` trong thư mục `backend` để kiểm tra bộ câu giữ riêng và các đường xử lý. Đây là bộ câu kiểm tra nhỏ do dự án tạo. Đánh giá đồ án cần bổ sung câu nói thực tế và báo cáo precision, recall, F1 cùng ma trận nhầm lẫn.

Kiểm thử phần cứng và kết quả đo thực nghiệm trước bảo vệ: xem [bảng kiểm chứng mô hình](docs/hardware.md#kiểm-chứng-trước-buổi-bảo-vệ). Các kiểm thử phần mềm không thay thế kiểm chứng trực tiếp trên thiết bị.

## Các file cần dùng

| Đường dẫn | Nội dung |
|---|---|
| `lib/main.dart` | Điểm khởi động app |
| `lib/core/` | Kết nối MQTT, Supabase, bộ thu nền và cấu hình |
| `lib/features/` | Giao diện và xử lý từng chức năng |
| `backend/src/` | API trợ lý cục bộ, truy vấn lịch sử, nhật ký AI và bộ thu MQTT |
| `backend/test/` | Kiểm thử backend |
| `backend/.env` | Khóa và cấu hình riêng của máy, không đưa lên Git |
| `backend/data/` | Hàng đợi, trạng thái cảnh báo, nhật ký đang sử dụng; không xóa |
| `firmware/smart_home_current/` | Firmware hiện tại để nạp ESP32 |
| `firmware/diagnostics/` | Sketch kiểm tra riêng RFID và servo, không phải firmware chính |
| `SUPABASE_ALL_IN_ONE.sql` | Tạo hoặc cập nhật bảng MQTT, cảm biến, lịch sử và API bộ thu nền |
| `SUPABASE_ADMIN.sql` | Tạo hoặc cập nhật API và dữ liệu quản trị |
| `docs/` | Hướng dẫn phần cứng, database và Android |
| `test/` | Kiểm thử Flutter và PostgreSQL |
| `.tools/node/` | Node portable trên máy này, không đưa lên Git |

## Chạy app

Cài Flutter và chạy từ thư mục project:

```powershell
flutter pub get
flutter run -d chrome
```

Khi đăng nhập và chọn nhà, lịch sử Xiaozhi trên web đồng bộ với `backend/data/chats` theo tài khoản và thiết bị. Có thể đổi cổng Flutter. Để nhập tin nhắn cũ chỉ có trên trình duyệt, chạy `flutter run -d chrome --web-port 53660` một lần bằng hồ sơ Chrome cũ và mở Trợ lý AI. Dữ liệu cảm biến vẫn nằm trên Supabase.

### Cấu hình đăng ký tài khoản

Ứng dụng dùng tên đăng nhập và mật khẩu. Supabase Auth lưu tên đăng nhập dưới dạng định danh nội bộ có hậu tố `@iothome.invalid`. Trong Supabase Dashboard, vào **Authentication → Providers → Email**, bật nhà cung cấp **Email**, cho phép đăng ký tài khoản và tắt **Confirm email** để Supabase cấp phiên ngay khi đăng ký. Tài khoản cũ dùng địa chỉ đã đăng ký trong ô **Tên đăng nhập**.

## Trang quản trị

Để thêm, sửa, khóa, đặt lại mật khẩu và xóa tài khoản, cập nhật SQL quản trị và [triển khai Edge Function admin-accounts](docs/admin.md#quản-lý-tài-khoản-đăng-nhập). Tệp Web riêng lẻ chưa đủ để thực hiện các thao tác Auth.

**Trước khi cập nhật IoTHome**, hãy cài API quản trị và gán mã ESP32 cho nhà của người dùng trong mục **Nhà**. Phiên đăng nhập cần đọc được `iothome_my_homes` và có thiết bị thuộc nhà chưa khóa để mở điều khiển. Xem [kịch bản thử với hai tài khoản](docs/admin.md#kiểm-chứng-bằng-hai-phiên-đăng-nhập) để kiểm tra thu hồi quyền, tình trạng cầu nối và báo cáo CSV.

Trong **Tổng quan**, mở bộ chọn phạm vi ở thanh trên cùng để xem từng nhà. Chọn ESP32 để đối chiếu nhiệt độ, độ ẩm, ánh sáng và trạng thái thiết bị với IoTHome. Bấm thẻ thiết bị để tra lịch sử. Admin có thể tìm tài khoản theo tên hiển thị, chọn thành viên, xử lý cảnh báo và xem nhật ký thay đổi. [Hướng dẫn cài đặt và kiểm thử](docs/admin.md).

Nếu hệ thống đã ghi được lịch sử, chạy toàn bộ [SUPABASE_ADMIN.sql](SUPABASE_ADMIN.sql) trong **Supabase → SQL Editor** của dự án. Với database mới, chạy [SUPABASE_ALL_IN_ONE.sql](SUPABASE_ALL_IN_ONE.sql) trước. Sau khi chạy SQL admin, kiểm tra cả bảy cột kết quả đều là `true`, bao gồm `home_revision_ready`, rồi tải lại ứng dụng.

## Bộ thu nền và AI

### Trợ lý giọng nói Xiaozhi trên laptop

Trên web app, mở **Trợ lý AI** trên localhost. Trong Chrome, bấm **mic** để chép lời tiếng Việt vào ô nhập, sau đó sửa và bấm gửi. Bấm **sóng âm** để bắt đầu trò chuyện trực tiếp. Trình duyệt gửi câu nói sau khoảng 0,9 giây im lặng và tự nghe tiếp sau khi Xiaozhi trả lời. Bấm lại nút sóng âm để kết thúc. Với tin nhắn chữ thông thường, backend dùng eSpeak NG chuyển văn bản tiếng Việt thành âm thanh cục bộ và gửi qua phiên Xiaozhi.

Câu hỏi về dữ liệu nhà được xử lý trực tiếp trong IoTHome trước bước chuyển chữ thành âm thanh. Các chức năng gồm trạng thái cảm biến và thiết bị, lịch sử theo ngày hoặc tháng, điều khiển quạt, đèn phòng, đèn sân và gửi lệnh cho servo cửa khi yêu cầu rõ ràng và phiên cho phép điều khiển. Agent thoại có thể gọi `iothome_home_request` qua MCP. Đặt `XIAOZHI_ALLOW_HOME_CONTROL=true` nếu muốn cho agent thoại gửi lệnh bật/tắt qua công cụ này.

Gõ “Tìm trên web về cảm biến độ ẩm” để tra cứu và mở các nguồn ngay trong chat. Mặc định backend tìm trên Wikipedia tiếng Việt. Đặt `BRAVE_SEARCH_API_KEY` trong `backend/.env` rồi khởi động lại để tìm trên nhiều website qua Brave Search. Agent thoại có công cụ MCP `iothome_web_search` cho yêu cầu tra cứu.

Backend trên Windows đọc cấu hình hội thoại từ py-xiaozhi đã kích hoạt trên cùng máy. Có thể đặt `XIAOZHI_CLIENT_CONFIG` trong `backend/.env` nếu file `config.json` nằm ở thư mục khác.

Xiaozhi dùng micro và loa laptop qua [py-xiaozhi cho Windows](https://github.com/huangjunsen0406/py-xiaozhi). Backend IoTHome kết nối MCP với agent Xiaozhi, đọc nhiệt độ từ bộ thu MQTT và gửi lệnh đèn chính cho ESP32.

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

- [SUPABASE_ALL_IN_ONE.sql](SUPABASE_ALL_IN_ONE.sql) dành cho lịch sử và bộ thu nền. [SUPABASE_ADMIN.sql](SUPABASE_ADMIN.sql) dành cho phần quản trị.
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
