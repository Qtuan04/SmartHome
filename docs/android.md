# Android

Thư mục `android/` là cấu hình nền tảng Flutter và được giữ lại để có thể build APK.

```powershell
flutter build apk --release
```

Cần Android SDK và các yêu cầu do `flutter doctor` kiểm tra. Chưa xác minh bản APK release trên phần cứng trong lần dọn dự án này.

Backend AI/bộ thu chỉ lắng nghe 127.0.0.1 trên Windows; địa chỉ này trong Android trỏ vào Android. Bản Android debug mặc định dùng `http://10.0.2.2:8787` (địa chỉ Windows trong Android Emulator); web vẫn dùng `http://127.0.0.1:8787`. Không cần adb reverse cho mặc định này. `AI_BACKEND_URL` có thể ghi đè địa chỉ. Script `powershell -ExecutionPolicy Bypass -File backend/connect-emulator.ps1` bật lại bộ thu và tạo thêm đường adb reverse nếu đang kiểm tra bằng địa chỉ 127.0.0.1. Debug cho phép HTTP chỉ tới localhost, 127.0.0.1 và 10.0.2.2; bản release không mở HTTP. Với điện thoại thật cần backend HTTPS có xác thực và cấu hình `AI_BACKEND_URL`. Quyền INTERNET được khai báo cho cả debug và release.

## Trợ lý AI trên Android

Trên Android, chọn nhà rồi bấm biểu tượng **Trợ lý AI** để mở cùng trang Xiaozhi như bản web. Trang có chat chữ, chép lời tiếng Việt bằng dịch vụ nhận dạng của Android, gọi thoại Xiaozhi và đồng bộ lịch sử theo tài khoản và ESP32. Cấp quyền micro trong app khi bắt đầu gọi thoại.

Trợ lý trên bản debug Android mặc định mở backend qua `http://127.0.0.1:8787` trên thiết bị để WebView có thể dùng micro. Chạy lại backend sau khi cập nhật mã. Trên giả lập có thể dùng `backend/connect-emulator.ps1` để khởi động lại bộ thu và nối cổng. Với điện thoại thật, bật USB debugging, kết nối cáp rồi chạy các lệnh sau. Dùng `-s <mã-thiết-bị>` với adb và `-d <mã-thiết-bị>` với Flutter nếu có nhiều thiết bị.

```powershell
adb reverse tcp:8787 tcp:8787
flutter run
```

## Bộ phiên bản đã kiểm chứng cho debug

- Gradle 8.14.3
- Android Gradle Plugin 8.13.2
- Kotlin 2.2.20

APK debug đã build thành công trên máy hiện tại. kotlin.incremental=false xử lý lỗi cache Kotlin khi project ở ổ E: và Pub cache ở ổ C:. Flutter vẫn có thể nhắc nâng phiên bản trong tương lai; bản hiện tại không dùng cờ bỏ qua kiểm tra dependency.

Dự án yêu cầu Flutter từ 3.35 và Dart từ 3.9 vì dùng các API giao diện mới. Build Gradle 8.14.3 bằng JDK 17; Android Studio mới có thể đi kèm JDK 25 không phù hợp với cấu hình này.

Bản Android đã kiểm tra là debug trên giả lập. Bản release hiện vẫn dùng khóa ký debug và không mở HTTP nội bộ; chưa phải bản phân phối cho điện thoại thật. Khi báo cáo, chỉ khẳng định các nền tảng đã chạy thử (web và giả lập Android), không coi các thư mục iOS/macOS/Linux là bằng chứng đã kiểm chứng trên những nền tảng đó.
