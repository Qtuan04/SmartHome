# Quản trị IoTHome

## Vận hành toàn hệ thống

### Tổng quan và thông báo

- Bốn thẻ đầu mở danh sách quản lý. Thẻ **Cần xử lý** đếm từng vấn đề, gồm cả đợt đã hết báo cần tiếp nhận hoặc hoàn tất. Năm mục ưu tiên nhất xuất hiện trong Tổng quan. Chọn **Xem tất cả** để mở toàn bộ danh sách.
- Chuông kiểm tra dữ liệu trong phạm vi đang chọn mỗi 30 giây khi ứng dụng đang hoạt động, kể cả ở các tab quản lý. Dấu đã đọc chỉ lưu trong phiên và được đặt lại khi đổi phạm vi. Đánh dấu đã đọc không xác nhận hay kết thúc đợt cảnh báo. Công tắc tự làm mới điều khiển việc cập nhật nội dung màn hình.
- Mở **ESP32 → Chi tiết → Khai báo cảm biến** ở phạm vi toàn hệ thống. Chọn các kênh được lắp trên board. Danh sách rỗng đã lưu nghĩa là board không có kênh cần theo dõi mất mẫu. Trước lần lưu đầu, ứng dụng theo dõi các kênh từng gửi dữ liệu. Cấu hình này áp dụng cho cảnh báo kỹ thuật. Thẻ thiết bị và cảm biến vẫn đếm các mục đã ghi nhận trên ESP32 được gán nhà.
- Chọn **24 giờ**, **7 ngày** hoặc **30 ngày** ngay trên Tổng quan. Hai khoảng dài có thêm thống kê gián đoạn, nhà mới và tài khoản mới theo ngày. Có thể xuất CSV theo khoảng đang xem. Lọc hoạt động gần đây theo thiết bị hoặc quản trị để mở nhật ký tương ứng.

### Theo dõi một đợt cảnh báo

1. Từ **Tổng quan → Xem hàng đợi**, mở đợt ga hoặc lửa. Kiểm tra nhà, ESP32, thời điểm và độ mới của mẫu. Mẫu cũ vẫn hiện cảnh báo về độ mới.
2. Bấm **Xác nhận đã tiếp nhận** và ghi chú. Hệ thống lưu người tiếp nhận và thời gian. Nếu cảm biến còn báo, đợt nằm ở **Đã xác nhận**. Thao tác này chỉ ghi vào hệ thống quản trị.
3. Khi có mẫu hết báo sau đợt đó, đợt đã tiếp nhận chuyển vào **Chờ hoàn tất**. Đợt hết báo trước khi có người tiếp nhận vẫn ở **Chờ xác nhận**. Các đợt trước khi nâng cấp đã tiếp nhận, đã hết báo và còn trong lịch sử cũng xuất hiện ở **Chờ hoàn tất**.
4. Ghi kết quả kiểm tra bằng **Ghi kết quả xử lý**. Mỗi kết quả gắn với mã đợt cụ thể. Đợt mới trên cùng cảm biến được theo dõi độc lập. Xem thông tin người thực hiện, giờ và ghi chú trong **Nhật ký quản trị**.

Cảnh báo cửa hiển thị từ bản tin trạng thái cửa và có lối mở lịch sử ra vào. Quy trình tiếp nhận và ghi kết quả áp dụng cho các đợt ga và lửa.

### Dữ liệu và báo cáo

Chạy lại [SUPABASE_ADMIN.sql](../SUPABASE_ADMIN.sql) trước khi phát hành giao diện mới. Các thẻ dùng số nhà, tài khoản, ESP32 và tổng các mục đã ghi nhận trên ESP32 được gán nhà. Dấu gạch ngang biểu thị thiếu dữ liệu. Biểu đồ vòng tính theo bản tin trong hai phút. Trạng thái bảo trì được theo dõi riêng vì một board vẫn có thể gửi bản tin trong lúc kiểm tra.

- **Vấn đề cần xử lý** hiển thị cảnh báo, ESP32 thiếu dữ liệu và lỗi kênh. ESP32 đang bảo trì được loại khỏi danh sách thiếu bản tin dự kiến. Cảnh báo khí gas, lửa, cửa và lỗi từng kênh tiếp tục hiển thị.
- **Cài đặt hệ thống** cho phép kiểm tra dịch vụ, thay đổi chế độ tự làm mới trong phiên và bật/tắt Telegram khi cầu nối đã cấu hình. Kiểm tra trợ lý phản ánh trạng thái backend. Dữ liệu Telegram phản ánh cấu hình và lỗi gửi gần nhất.
- **Xuất cấu hình JSON** tải tệp trên web hoặc sao chép nội dung trên ứng dụng. Dùng **Khôi phục nhà còn thiếu** để dán JSON, kiểm tra chủ nhà, thành viên, ESP32 và trạng thái khóa trước khi xác nhận. Nhà hiện có được bỏ qua. Các tài khoản và mã ESP32 cần tồn tại trên máy chủ. Nếu có xung đột, toàn bộ lần nhập được hoàn tác. Bản sao chỉ chứa danh mục nhà, cần sao lưu riêng tài khoản Auth, quyền admin và dữ liệu lịch sử.
- **7 ngày / 30 ngày** tính theo ngày Việt Nam, gồm cả hôm nay. Khoảng gián đoạn được đếm khi có hai bản tin cách nhau trên hai phút trong khoảng truy vấn. Nhà mới lấy từ nhật ký tạo nhà. Dùng nút xuất CSV trong báo cáo để lấy tất cả chỉ số.

## Cập nhật Supabase

1. Với dự án mới, chạy [SUPABASE_ALL_IN_ONE.sql](../SUPABASE_ALL_IN_ONE.sql) trong **Supabase → SQL Editor**. Nếu cơ sở dữ liệu đã ghi MQTT, nhiệt độ và lịch sử qua bộ thu hiện tại, chuyển thẳng sang bước 2.
2. Mở truy vấn mới và chạy **toàn bộ** [SUPABASE_ADMIN.sql](../SUPABASE_ADMIN.sql). Kiểm tra `house_dashboard_ready`, `events_ready`, `diagnostics_ready`, `alerts_ready`, `audit_ready`, `my_homes_ready` và `home_revision_ready` đều là `true`. Script có thể chạy lại và sử dụng các danh mục, quyền và xác nhận đã lưu.
3. Nếu cài lần đầu, tạo và xác nhận tài khoản quản trị. Mở **Authentication → Users**, xác minh đúng tài khoản rồi thay UUID mẫu bên dưới. Trong mô hình hiện tại, `tuannee2` là tài khoản quản trị dùng khi demo và `tuannee` là chủ nhà. Script giữ cơ chế nhận diện lần đầu dành cho nhà mẫu.
4. Đăng xuất rồi đăng nhập lại bằng tài khoản quản trị. Với người dùng thường, ứng dụng mở giao diện IoTHome.

```sql
insert into iothome_admin.members(user_id)
select id from auth.users
where id = '00000000-0000-0000-0000-000000000000'::uuid
  and email_confirmed_at is not null
on conflict do nothing;
```

## Quản lý tài khoản đăng nhập

Chạy lại toàn bộ SQL quản trị ở bước 2 trước khi phát hành ứng dụng. Sau đó triển khai hàm [admin-accounts](../supabase/functions/admin-accounts/index.ts) cùng tệp [handler.mjs](../supabase/functions/admin-accounts/handler.mjs) vào **cùng dự án Supabase** với Flutter. Bảy cột kiểm tra SQL chỉ xác nhận các RPC cũ, chưa kiểm tra Edge Function.

Từ thư mục gốc dự án, với Supabase CLI đã cài và tài khoản có quyền triển khai, thay `PROJECT_REF` bằng mã dự án.

```powershell
supabase login
supabase functions deploy admin-accounts --project-ref PROJECT_REF
```

Hàm dùng `SUPABASE_URL` và `SUPABASE_SERVICE_ROLE_KEY` trong môi trường máy chủ. Không đặt khóa dịch vụ vào Flutter, tệp phát hành hay tin nhắn. Hàm đọc danh tính từ phiên đăng nhập và kiểm tra bảng quản trị trước khi gọi Auth. Không cấp cho `authenticated` quyền gọi trực tiếp hai RPC `iothome_account_begin` và `iothome_account_finish`.

### Kiểm tra bằng tài khoản thử

Với người dùng có sẵn, mở **Tài khoản → ⋮ → Quyền vào nhà**. Chọn một nhà để xem ESP32 và xác nhận thêm hoặc gỡ thành viên. Nhà đã khóa và nhà do chính người dùng đứng tên chỉ hiển thị thông tin. Mỗi lần lưu áp dụng cho một nhà. Nếu cấu hình đã thay đổi ở phiên khác, mở lại danh sách để kiểm tra. Thao tác này nằm trong nhật ký **Quản lý nhà**.

1. Mở **Tài khoản → Thêm tài khoản**. Điền tên đăng nhập chưa dùng, tên hiển thị, mật khẩu hai lần và chọn một nhà chưa khóa có ESP32. Để công tắc quản trị tắt. Khi tạo quản trị viên, hệ thống bỏ lựa chọn nhà.
2. Trong cửa sổ riêng, đăng nhập bằng tên vừa tạo và kiểm tra ESP32 được gán. Tên đăng nhập được chuẩn hóa thành chữ thường với hậu tố nội bộ `@iothome.invalid` khi gọi Auth. Tài khoản tạo bởi admin được xác nhận ngay.
3. Mở dấu **⋮** ở dòng tài khoản để sửa tên hiển thị hoặc đặt lại mật khẩu. Tên đăng nhập giữ nguyên. Kiểm tra bằng một lần đăng nhập mới. Việc đặt mật khẩu không yêu cầu đổi ngay lần đăng nhập tới. Dùng kênh riêng để giao mật khẩu và yêu cầu người nhận đổi lại trong phần Cài đặt.
4. Chọn **Khóa tài khoản**. Thử đăng nhập lại và kiểm tra phiên User đang mở sau một chu kỳ kiểm tra quyền. Dùng bộ lọc **Đã khóa** rồi **Mở khóa tài khoản**. Khóa không thay đổi danh sách nhà và không thu hồi thông tin kết nối MQTT.
5. Chỉ dùng tài khoản thử không đứng tên nhà khi kiểm tra xóa. Thử nhập sai tên để thấy cảnh báo. Xóa vĩnh viễn sẽ gỡ tư cách thành viên. SQL chặn xóa chủ nhà và quản trị viên, kể cả khi xóa trực tiếp qua Auth. Muốn quản lý một admin khác, trước tiên thu hồi quyền của họ. Không thể thực hiện các thao tác này trên chính mình.
6. Vào **Nhật ký quản trị → Quản lý tài khoản**. Mở từng dòng để xem kết quả. Nếu thao tác chưa xác nhận, đối chiếu danh sách và Supabase Auth trước khi thử lại. Auth và SQL chạy riêng nên có thể đã tạo người dùng nhưng chưa hoàn tất gán nhà hoặc cấp quyền. Kiểm tra và bổ sung quyền còn thiếu bằng giao diện. Nhật ký không lưu mật khẩu.
## Đối chiếu với phần người dùng

1. Trên thanh trên cùng, bấm **Toàn hệ thống**. Tìm theo chủ nhà, thành viên hoặc ESP32 rồi chọn nhà chưa khóa. Đổi phạm vi sẽ xóa các bộ lọc thiết bị và sự kiện cũ.
2. Trong **Trạng thái nhà**, chọn đúng ESP32 nếu có nhiều bộ điều khiển. Đối chiếu thời gian của từng mẫu với thời điểm tải. Các thẻ đèn, quạt và cửa mở lịch sử của thiết bị tương ứng. **Lịch sử ra vào** mở riêng nhóm sự kiện cửa và RFID.
3. Mở **Cảnh báo an toàn** để tiếp nhận đợt báo khí gas, lửa. Cảnh báo cửa hiển thị riêng theo mẫu trạng thái cuối của ESP32. Mẫu cũ cần được kiểm tra lại. Có thể bật tự làm mới mỗi 30 giây tại **Tổng quan**, **ESP32** và **Cảnh báo an toàn**.
   Trong **Tổng quan → Vấn đề cần xử lý**, chọn kênh DHT22, BH1750, ga hoặc lửa quá hai phút chưa có bản tin, chưa gửi mẫu đã khai báo hoặc vừa báo lỗi đọc để mở chẩn đoán ESP32.
4. Mở **Tài khoản**, chọn **Chưa gán nhà** hoặc **Chưa xác nhận**. Tìm bằng tên hiển thị, tên đăng nhập hoặc UUID. Mở một tài khoản để tạo nhà, hoặc vào **Nhà → Cấu hình → Chọn thành viên** để thêm người vào nhà hiện có. Kiểm tra tên đăng nhập trước khi lưu vì nhiều người có thể trùng tên hiển thị.
5. Bên người dùng, mở **Cài đặt → Tài khoản → Nhà của tôi** và nhấn làm mới để kiểm tra vai trò, thành viên và ESP32. Quản trị viên cũng có thể mở hồ sơ của chính mình từ chân thanh bên hoặc biểu tượng tài khoản trên điện thoại.

### Khi nâng cấp từ bản cũ

- Phiên bản SQL cũ đã hỗ trợ chẩn đoán có thể tải trạng thái qua một truy vấn bổ sung cho ESP32 đang chọn. Bộ lọc theo từng thiết bị, tìm theo tên hiển thị, trạng thái cửa báo động, chế độ đèn sân và kiểm tra xung đột cấu hình cần bản SQL mới.
- Sau nâng cấp, khi sửa, khóa hoặc xóa nhà, ứng dụng gửi mã phiên bản của danh mục. Máy chủ khóa dòng nhà và so sánh cấu hình trước khi ghi. Nếu phiên khác đã sửa, hãy tải lại và kiểm tra các thành viên, ESP32 trước khi làm tiếp. Các bản ứng dụng cũ vẫn dùng API cũ.
- Mẫu thiết bị trong admin lấy từ Supabase. Mốc hai phút được tính theo thời điểm tải. IoTHome nhận dữ liệu MQTT trực tiếp và dùng mốc 20 giây. Hãy đối chiếu đúng mã ESP32, thời gian ghi nhận và độ trễ của bộ thu.

| Người dùng sử dụng | Admin quan sát hoặc quản lý | Dữ liệu |
|---|---|---|
| Xem nhiệt độ, độ ẩm, độ sáng và tín hiệu ga, lửa | Xem mẫu cuối, thời điểm, lỗi đọc DHT22/BH1750 và kênh MQTT tương ứng | `dht_data`, `mqtt_messages`, `home_activity_records` |
| Bật/tắt đèn, quạt, đèn sân và thao tác cửa | Xem trạng thái thiết bị đã lưu và sự kiện theo mã ESP32 | `home_activity_records` |
| Mở cửa bằng RFID hoặc quản lý thẻ | Xem loại sự kiện ra vào, thời điểm và nguồn app, RFID hoặc tự động khi firmware gửi kèm | `home_activity_records` |
| Dùng lịch hẹn, kịch bản và trợ lý | Xem kết quả thiết bị báo về trong lịch sử. Một bản tin trạng thái có thể đến từ app, kịch bản, trợ lý hoặc firmware | MQTT và lịch sử chuẩn hóa |
| Nhận cảnh báo trong app, qua Telegram và trên mô hình | Theo dõi đợt báo nguy và thêm ghi chú tiếp nhận | Lịch sử cảm biến và `alert_reviews` |
| Đăng ký và đăng nhập | Xem tình trạng xác nhận, lần đăng nhập cuối, vai trò và các nhà gắn với tài khoản | Supabase Auth và danh mục admin |
| Mở **Cài đặt → Tài khoản** để sửa tên hiển thị, đổi mật khẩu và xem nhà được gán | Mở tên nhà để xem chủ nhà, thành viên, danh sách ESP32 và lần nhận dữ liệu gần nhất | Supabase Auth và `iothome_my_homes()` |

## Các màn hình

| Màn hình | Thao tác và kết quả |
|---|---|
| Tổng quan | Mở danh sách ESP32 theo độ mới của bản tin hoặc đi thẳng đến các đợt chờ xác nhận. Xem biểu đồ MQTT, mẫu báo nguy theo giờ, bản ghi gần đây và tùy chọn tự làm mới mỗi 30 giây. Để xem trạng thái thiết bị và số đo chi tiết, chọn nhà trên thanh trên cùng hoặc bấm **Xem vận hành** ở tab Nhà. |
| Nhà | Tìm theo chủ nhà, thành viên hoặc mã ESP32. Bấm số ở cột **Thiết bị / cảm biến** để xem các mục đã ghi nhận theo từng ESP32. Xem chi tiết, thêm hoặc bỏ từng thành viên, gán ESP32, khóa, mở khóa và xóa nhà. Từ chi tiết nhà có thể tra tài khoản hoặc mở danh sách ESP32 của nhà. |
| ESP32 | Tìm theo mã hoặc chủ nhà. Lọc trạng thái nhận dữ liệu và ESP32 chưa gán. Mở chẩn đoán MQTT, lịch sử theo thiết bị hoặc cấu hình gán nhà từ chi tiết ESP32. Danh sách chia 10 ESP32 mỗi trang. |
| Cảnh báo an toàn | Lọc các đợt đang báo và các đợt đã hết báo còn chờ tiếp nhận. Xác nhận bằng ghi chú 1–240 ký tự. Có đường dẫn đến lịch sử mẫu của ESP32 và nhật ký tiếp nhận từ phạm vi hệ thống. |
| Sự kiện | Lọc theo nhà, ESP32, thời gian và nhóm sự kiện. Chọn **Chỉ cảnh báo** để chỉ xem mẫu phát hiện nguy hiểm. Làm mới giữ trang và bộ lọc. Chi tiết có ADC, ngưỡng hoặc nguồn sự kiện khi được ghi nhận. |
| Tài khoản | Tìm theo tên đăng nhập hoặc mã tài khoản. Xem trạng thái xác nhận, nhà được gán và lịch sử phân quyền. Cấp quyền cho tài khoản đã xác nhận, hoặc thu hồi quyền của tài khoản khác. |
| Nhật ký quản trị | Tra theo người thực hiện hoặc đối tượng. Lọc phân quyền, cấu hình nhà và tiếp nhận cảnh báo. Xem trạng thái quyền sau thao tác, cấu hình nhà trước và sau hoặc ghi chú tiếp nhận. |

## Luồng dữ liệu và kiểm soát quyền

```mermaid
flowchart LR
  esp["ESP32 và cảm biến"] --> mqtt["MQTT"]
  mqtt --> user["Flutter IoTHome"]
  mqtt --> bridge["Bộ thu nền Node.js"]
  bridge --> db["Supabase · MQTT, DHT, lịch sử"]
  auth["Supabase Auth · UUID tài khoản"] --> rpc["RPC quản trị · kiểm tra quyền"]
  db --> rpc
  rpc <--> admin["Flutter Admin"]
  rpc --> ledger["Danh mục nhà, xác nhận và nhật ký"]
```

- Flutter định tuyến theo `iothome_is_admin()`. Mỗi RPC quản trị kiểm tra UUID của phiên qua `auth.uid()` và bảng `iothome_admin.members`. Vai trò nằm trong cơ sở dữ liệu, còn tên đăng nhập dùng để hiển thị và tra cứu.
- Schema `iothome_admin` là riêng tư. Tài khoản Flutter gọi RPC qua phiên Supabase. Các RPC đặc quyền dùng `SECURITY DEFINER` với `search_path` cố định và tên bảng đầy đủ. Thay đổi cấu hình nhà và bản ghi kiểm toán được lưu cùng giao dịch. Sửa không tạo thay đổi thực tế sẽ không sinh thêm nhật ký.
- Nhà và các quan hệ gán hiện tại xác định phạm vi xem tại admin. Một ESP32 chỉ thuộc tối đa một nhà. Khi chuyển ESP32 sang nhà khác, phần lịch sử đi theo mã ESP32. Khóa nhà chặn xem vận hành theo nhà và sửa cấu hình trong admin. Xóa nhà bỏ các quan hệ gán, lịch sử giữ theo mã ESP32.
- IoTHome dùng `iothome_my_homes` để lấy các ESP32 thuộc nhà chưa khóa khi đăng nhập, khi quay lại ứng dụng và định kỳ 15 giây. Nếu truy vấn lỗi hoặc quá 8 giây, màn hình điều khiển tạm đóng. Trước khi cập nhật ứng dụng, hãy gán đúng ESP32 cho tài khoản thử nghiệm. Tài khoản chưa được gán sẽ thấy màn hình chờ.
- Giới hạn này áp dụng tại ứng dụng Flutter. Để triển khai nhiều hộ thật cần kiểm soát quyền theo nhà cho lịch sử Supabase, xác thực API cầu nối và áp dụng ACL tại MQTT broker. Khóa nhà không tắt thiết bị vật lý hay thu hồi thông tin kết nối MQTT đã cấp.

### Kiểm chứng bằng hai phiên đăng nhập

1. Dùng hai trình duyệt riêng cho admin và thành viên thử nghiệm. Ghi lại mã ESP32 trên mô hình. Kiểm tra đúng tên nhà và mã trên hai màn hình.
2. Ở Tổng quan toàn hệ thống, chọn **Kiểm tra máy chủ**. Đối chiếu mã ESP32, MQTT, thời điểm nhận và ghi, số bản tin chờ hoặc bị loại. Nếu cầu nối không phản hồi, kiểm tra địa chỉ backend rồi bấm **Kiểm tra lại**. Một cầu nối chỉ phản ánh ESP32 mà nó phụ trách.
3. Mở chi tiết thiết bị phía thành viên. Admin khóa nhà thử nghiệm. Chờ một chu kỳ kiểm tra cộng thời gian mạng. Màn hình chi tiết phải đóng. Mở khóa, xác minh quyền được khôi phục rồi đối chiếu nhật ký quản trị.
4. Chọn riêng nhà thử nghiệm rồi dùng **Xuất CSV theo giờ**. Web yêu cầu trình duyệt tải tệp, ứng dụng ngoài web sao chép CSV. Đối chiếu một dòng với biểu đồ cùng giờ, cộng 7 giờ cho thời gian Việt Nam. Báo cáo dùng dữ liệu tại lần tải hiện tại, gồm số bản tin và cảnh báo theo giờ.
- **Nhà của tôi** hiển thị các nhà mà phiên đăng nhập sở hữu hoặc tham gia. Người dùng xem được số người, vai trò và mã ESP32 đã gán. Tên đăng nhập nội bộ được dùng trong danh sách thành viên. Email cá nhân chỉ hiển thị cho chính tài khoản đó. Tên hiển thị chỉnh trong hồ sơ cá nhân.

## Kịch bản demo

1. Đăng nhập bằng chủ nhà và mở **Nhà**, **Tự động**, **Hoạt động**. Trình bày trạng thái đèn/quạt, lịch hẹn và một dòng lịch sử ra vào hoặc an toàn.
2. Đăng nhập admin. Trong **Tổng quan**, mở **Số liệu theo giờ** để đối chiếu biểu đồ với bảng số liệu. Bấm một nhóm trong **Trạng thái nhận dữ liệu ESP32** để mở danh sách đã lọc. Mở **Nhà → Xem vận hành** để so sánh số liệu toàn hệ thống với số liệu theo nhà.
3. Vào **ESP32**, mở chi tiết một thiết bị. Xem ngày mẫu gần nhất, trạng thái DHT/BH1750 và sự kiện theo đúng mã ESP32. Chọn một sự kiện để xem ADC hoặc nguồn ra vào nếu có.
4. Nếu có đợt báo nguy đang mở, vào **Cảnh báo an toàn**, nhập ghi chú và lưu. Mở **Nhật ký quản trị → Xác nhận cảnh báo** để đối chiếu. Có thể dùng dữ liệu kiểm thử cục bộ để trình bày kịch bản phát hiện, xác nhận và phục hồi.
5. Trên một nhà thử nghiệm, đổi thành viên hoặc khóa rồi mở lại. Mở nhật ký để so sánh cấu hình trước và sau. Dùng tài khoản thử đã xác nhận nếu demo cấp hoặc thu hồi quyền quản trị.

**Mở đầu phần trình bày.** Em xây dựng trang quản trị để giám sát mô hình nhà thông minh, quản lý nhà và tài khoản, theo dõi cảnh báo và truy vết thao tác. ESP32 gửi bản tin qua MQTT, bộ thu đưa dữ liệu vào Supabase và trang quản trị hiển thị theo từng nhà hoặc toàn hệ thống. Khi có báo khí gas hoặc lửa, quản trị viên xác nhận đã tiếp nhận và để lại ghi chú có người thực hiện, thời điểm. Em kiểm tra phân quyền, dữ liệu và các luồng giao diện bằng kiểm thử tự động, sau đó đối chiếu bản tin từ ESP32 trong buổi chạy mô hình.

## Kiểm thử và tiêu chí nghiệm thu

| Mã | Luồng kiểm thử | Kết quả mong đợi | Cách kiểm chứng |
|---|---|---|---|
| QT-01 | Đăng nhập và lỗi tra quyền | Phiên admin mở trang quản trị. Khi tra quyền lỗi, app hiển thị nút thử lại. Với phiên thường, PostgreSQL từ chối RPC quản trị. | Flutter và PostgreSQL cục bộ |
| QT-02 | Tạo, sửa, khóa, mở và xóa nhà | Chỉ gán mỗi ESP32 cho một nhà. Khóa ngăn xem vận hành theo nhà. Xóa bỏ gán ESP32 và giữ lịch sử theo mã bộ điều khiển. | Flutter và PostgreSQL cục bộ |
| QT-03 | Tổng quan, trạng thái ESP32 và bảng số liệu | Nhóm vừa gửi, mẫu cũ và chưa có mẫu mở đúng bộ lọc. Bảng hiển thị 24 khung giờ. Chế độ tự làm mới báo khi dữ liệu tải lại thất bại hoặc quyền đã thay đổi. | Flutter ở kích thước điện thoại và máy tính |
| QT-04 | ESP32, cảm biến, bộ thu và Supabase | ESP32 đã gán xuất hiện đúng nhà. Khi bật/tắt một thiết bị thử nghiệm, dữ liệu gửi mới xuất hiện đúng mã ESP32. Lần đo, lần nhận và giờ hiển thị có thể đối chiếu trên mô hình. | Bố cục và dữ liệu mẫu qua kiểm thử. Đối chiếu tín hiệu thật tại buổi chạy mô hình. |
| QT-05 | Cảnh báo và xác nhận | Mẫu báo nguy lặp thuộc một đợt. Xác nhận lưu người tiếp nhận và ghi chú một lần. Mẫu bình thường kết thúc đợt. Dữ liệu gửi bù ngoài thứ tự vẫn giữ xác nhận khi thuộc cùng đợt. | Flutter và PostgreSQL cục bộ với mẫu giả lập |
| QT-06 | Tìm sự kiện và phân trang | Loại sự kiện, thời gian và mã ESP32 cùng giới hạn kết quả. Đổi bộ lọc quay về trang đầu. Sự kiện cùng thời điểm vẫn hiện đúng thứ tự qua các trang. | Flutter và PostgreSQL cục bộ |
| QT-07 | Tài khoản và nhật ký | Cấp, thu hồi quyền trên tài khoản đủ điều kiện. Tra cứu thao tác theo nhóm và xem cấu hình nhà trước, sau. | Flutter và PostgreSQL cục bộ |

Các phép thử dùng dữ liệu cố định để kiểm tra lại được. Khi báo cáo, ghi kết quả cục bộ và kết quả chạy mô hình thật thành hai dòng, kèm thời điểm và mã ESP32 đã dùng.

Có thể chạy riêng phần giao diện bằng `flutter test test/admin_page_test.dart`. Với kiểm thử PostgreSQL, chạy `npm test` trong `test/sql` sau khi đã cài các gói kiểm thử.

## Câu hỏi khi bảo vệ

**Hai phút không nhận dữ liệu có nghĩa gì?** Admin tính độ mới của bản tin đã lưu tại Supabase so với thời điểm tải. Mất Wi-Fi, mất MQTT, bộ thu dừng hoặc hàng đợi chưa gửi đều có thể khiến mẫu cũ. App người dùng dùng mốc 20 giây với luồng MQTT trực tiếp để quyết định có thể điều khiển thiết bị hay không.

**Khi tự làm mới thì dữ liệu lấy từ đâu?** Ứng dụng hỏi lại Supabase mỗi 30 giây khi đang xem Tổng quan, ESP32 hoặc Cảnh báo an toàn, sau khi người dùng bật tùy chọn. Khi gặp lỗi kết nối tạm thời, màn hình ghi rõ đang hiển thị lần tải thành công gần nhất. Khi Supabase trả về lỗi mất quyền hoặc nhà không khả dụng, màn hình chuyển sang thông báo tương ứng.

**Một mẫu báo nguy và một đợt báo nguy khác nhau thế nào?** ESP32 có thể gửi nhiều mẫu `DETECTED`. Tổng quan đếm mẫu dương để thấy khối lượng dữ liệu. Hàng đợi an toàn gom các mẫu cùng ESP32 và cảm biến thành một đợt từ mẫu dương đầu tiên sau lần `NORMAL` gần nhất. Nếu chưa có mẫu bình thường, mốc đầu là mẫu dương đầu tiên đã lưu. Mẫu cũ vẫn được đánh dấu cần kiểm tra. Mẫu `NORMAL` kết thúc đợt. Đợt chưa tiếp nhận vẫn hiện với nhãn **Đã hết báo** cho đến khi admin lưu ghi chú. Sau đó tra người tiếp nhận và ghi chú trong **Lịch sử tiếp nhận**.

**Nút xác nhận làm gì?** Lưu ghi chú, UUID người tiếp nhận và thời điểm vào `alert_reviews` và nhật ký thao tác. Xác nhận là bước nghiệp vụ của admin. ESP32 vẫn xử lý trạng thái cảm biến và còi. Ràng buộc khóa chính và giao dịch ngăn lặp bản ghi khi gửi lại.

**ADC trong chi tiết sự kiện là gì?** Đây là giá trị đọc thô từ bộ chuyển đổi analog–số, trong khoảng 0–4095 ở mô hình. Giá trị ngưỡng đi kèm là ngưỡng firmware gửi cho mẫu đó. Phép đo nồng độ khí theo ppm cần hiệu chuẩn cảm biến.

**Tại sao lọc ở PostgreSQL?** Lọc trước khi lấy trang cho phép tìm cả lịch sử cũ. API sự kiện tìm trang sau bằng cặp thời gian và ID của dòng cuối. Khi nhiều sự kiện có cùng thời gian, ID xác định thứ tự. Nhật ký quản trị trả 20 dòng mỗi trang và tổng số kết quả phù hợp.

**Số “thiết bị” trong danh mục được tính ra sao?** Đây là số loại thiết bị/cảm biến đã có bản ghi, tính trên từng ESP32 được gán. Số ESP32 là số bộ điều khiển. Một bộ điều khiển có thể ghi nhận đèn phòng, đèn sân, quạt, cửa, khí gas, lửa, DHT22 và BH1750. DHT22 đo nhiệt độ và độ ẩm nhưng chỉ tính một cảm biến. RFID thuộc chức năng cửa.

## Tài liệu kỹ thuật tham khảo

- Bố cục theo chiều rộng khả dụng và thao tác cảm ứng. [Flutter · Best practices for adaptive design](https://docs.flutter.dev/ui/adaptive-responsive/best-practices)
- Phân quyền thực thi hàm cơ sở dữ liệu. [Supabase · Database Functions](https://supabase.com/docs/guides/database/functions)

- Danh mục thiết bị, dữ liệu cảm biến và cảnh báo. [ThingsBoard Devices](https://thingsboard.io/docs/pe/user-guide/devices/)
- Vai trò, quyền truy cập và lịch sử thao tác. [ThingsBoard RBAC](https://thingsboard.io/docs/paas/user-guide/roles/) · [ThingsBoard Audit Log](https://thingsboard.io/docs/pe/user-guide/security/audit-log/)
- Tìm kiếm thiết bị theo danh mục, trạng thái và tín hiệu kết nối. [AWS IoT Core Fleet Indexing](https://docs.aws.amazon.com/iot/latest/developerguide/managing-fleet-index.html)
- Trạng thái ESP32 có nhãn chữ, số lượng và biểu tượng đi cùng màu. [WCAG 2.2 · Use of Color](https://www.w3.org/WAI/WCAG22/Understanding/use-of-color.html)


## Quản lý nhà

Chạy lại [SUPABASE_ADMIN.sql](../SUPABASE_ADMIN.sql) để bật hồ sơ, lịch sử và thời hạn khóa. Nhà cũ chưa có ngày tạo giữ trống trường này. Mã NH- dùng phần đầu của UUID để tra cứu nhanh. Một tài khoản đứng tên tối đa một nhà.

- Chọn thẻ để lọc toàn danh mục. Trạng thái khóa độc lập với vận hành. Nhà chỉ đang bảo trì có bộ lọc riêng. ESP32 được tính là vừa liên lạc khi máy chủ nhận bản tin trong hai phút gần nhất. Một mẫu báo nguy cũ vẫn cần kiểm tra cho tới khi có tín hiệu mới.
- Nhấn tên để xem hồ sơ, thành viên, ESP32 và tối đa mười thay đổi gần đây. Nhấn số thiết bị để xem theo từng ESP32. Mở menu ba chấm để cấu hình hoặc khóa nhà. Hạn khóa được kiểm tra khi truy vấn dữ liệu. Tải lại để thấy trạng thái mới.
- Tạo nhà qua ba bước gồm thông tin, gán ESP32 tùy chọn và xác nhận. Tên nhà hiển thị cho thành viên. Bản xuất JSON có thể chứa điện thoại, ghi chú quản trị và lý do khóa, cần lưu trong phạm vi quản trị.


## Quản lý ESP32

Chạy lại [SUPABASE_ADMIN.sql](../SUPABASE_ADMIN.sql) để bật tên, vị trí, chuyển nhà và lịch sử chẩn đoán. Tại phạm vi toàn hệ thống, mở menu ba chấm trên dòng ESP32. Tên và vị trí là thông tin quản trị, mã MQTT giữ nguyên. Khi chuyển nhà, kiểm tra tên, mã nhà và phạm vi lịch sử trước khi xác nhận. Lịch sử đi theo mã ESP32. Cập nhật lại vị trí nếu di chuyển phần cứng.

- Nhấn thẻ thống kê để đặt lại bộ lọc và chọn nhóm thiết bị. Trên điện thoại, vuốt ngang để xem các thẻ còn lại. Kết nối, kênh cảm biến và bảo trì được đánh giá độc lập.
- Trực tuyến nghĩa là có bản tin MQTT trong hai phút qua. Chưa có mẫu là chưa từng nhận bản tin. Cần kiểm tra gồm ESP32 có kênh cảm biến thiếu mẫu, quá hai phút chưa cập nhật hoặc báo lỗi đọc. Khi mất liên lạc, nhiều kênh có thể đồng thời thiếu dữ liệu.
- Tỷ lệ kênh đạt tính theo các cảm biến đã khai báo. Trước lần khai báo đầu tiên, chỉ tính các kênh đã từng gửi mẫu. Kênh đạt nghĩa là có mẫu mới và không báo lỗi đọc. Giá trị đo vẫn có thể phát cảnh báo an toàn.
- Chọn Chi tiết hoặc Kiểm tra để xem dữ liệu kỹ thuật, tối đa năm phiếu bảo trì và năm khoảng gián đoạn đã kết thúc có cả hai bản tin nằm trong 24 giờ qua. Khoảng trống giữa các bản tin chưa đủ để kết luận nguyên nhân mất liên lạc.
