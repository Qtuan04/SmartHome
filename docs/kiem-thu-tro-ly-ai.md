# Bộ câu kiểm thử Trợ lý AI IoTHome (Xiaozhi)

Cách dùng: nhập từng câu vào khung chat Xiaozhi (hoặc nói bằng giọng), **giữ nguyên thứ tự trong mỗi nhóm** vì nhiều câu là câu tiếp nối. Cột "Kết quả mong đợi" mô tả hành vi đúng; số liệu cụ thể phụ thuộc dữ liệu thật.

Ký hiệu trạng thái cần thử: 🟢 ESP32 đang online · 🔴 ESP32 mất kết nối (rút nguồn/ngắt WiFi ESP32).

---

## 1. Câu hỏi đơn – dữ liệu hiện tại

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 1.1 | Nhiệt độ bao nhiêu? | 🟢 "Nhiệt độ trong nhà hiện là …°C." · 🔴 Báo mất kết nối từ giờ nào + giá trị cuối, ghi rõ "không phải số liệu hiện tại" |
| 1.2 | Độ ẩm trong phòng thế nào | Chỉ trả độ ẩm, không kèm thông tin khác |
| 1.3 | Trong nhà có nóng không | Nhiệt độ + nhận xét (mát / dễ chịu / khá nóng / nóng) |
| 1.4 | Ánh sáng bao nhiêu lux | Chỉ trả ánh sáng |
| 1.5 | Quạt đang chạy không | "Quạt đang bật, mức …" hoặc "đang tắt" |
| 1.6 | Đèn phòng với đèn sân thế nào | Trạng thái cả hai, đúng thứ tự đã nói |
| 1.7 | Cửa đang mở hay đóng | Trạng thái cửa + báo động cửa |
| 1.8 | ESP32 còn kết nối không | 🟢 "đang kết nối, bản tin gần nhất … giây trước" · 🔴 mất kết nối từ giờ nào |
| 1.9 | Nhà mình thế nào | Tổng quan 3 dòng: môi trường – thiết bị – an toàn |

## 2. Viết tắt, sai chính tả, lỗi giọng nói

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 2.1 | nd bnhieu | Hiểu là "nhiệt độ bao nhiêu" |
| 2.2 | nd hqua max | Nhiệt độ cao nhất hôm qua + giờ ghi nhận |
| 2.3 | nhieet đọ hum qua cao nhất | Như 2.2 |
| 2.4 | đồ ẩm bnhieu | Độ ẩm hiện tại |
| 2.5 | qaut dangg chay ko | Trạng thái quạt |
| 2.6 | đèn xăng còn bật không | Hiểu là đèn sân |
| 2.7 | quatj bật mấy lần hnay | Số lần bật quạt hôm nay |
| 2.8 | Nhà của tôi có ai không | Không hiểu nhầm "của" thành "cửa" |
| 2.9 | Bạn ơi kể chuyện cười đi | Không trả lời về nhiệt độ ("ơi" ≠ "oi bức") – chuyển cho trợ lý chung |

## 3. Thống kê, khoảng thời gian

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 3.1 | Nhiệt độ cao nhất hôm qua là bao nhiêu? | **Chỉ** giá trị cao nhất + giờ ghi nhận |
| 3.2 | Nhiệt độ thấp nhất hôm nay | Chỉ giá trị thấp nhất + giờ |
| 3.3 | Nhiệt độ trung bình và cao nhất hôm qua | Đúng 2 giá trị được hỏi |
| 3.4 | Nhiệt độ và độ ẩm trung bình hôm qua | Hai dòng, mỗi chỉ số một dòng |
| 3.5 | Độ ẩm thấp nhất tuần này lúc nào | Giá trị + ngày giờ |
| 3.6 | Nhiệt độ trung bình tháng này | Trung bình tháng + lưu ý nếu thiếu dữ liệu |
| 3.7 | Nhiệt độ trung bình năm nay | Trung bình năm |
| 3.8 | Nhiệt độ trung bình 3 ngày qua | Khoảng 3 ngày gồm hôm nay |
| 3.9 | Nhiệt độ trung bình 7 ngày qua | Khoảng 7 ngày |
| 3.10 | Nhiệt độ trung bình từ 15/12 đến 17/12 | Khoảng tùy chọn |
| 3.11 | Nhiệt độ cao nhất từ 8h đến 10h hôm qua | Khoảng giờ trong ngày |
| 3.12 | Nhiệt độ cao nhất chiều hôm qua | Khung 13h–18h hôm qua |
| 3.13 | Độ ẩm tối qua thế nào | Khung 18h–24h hôm qua |
| 3.14 | Nhiệt độ hôm nay tăng hay giảm | Giá trị đầu – cuối và mức tăng/giảm |
| 3.15 | Hôm nay nóng không | Giá trị hiện tại + thấp nhất/cao nhất hôm nay |
| 3.16 | Nhiệt độ thứ hai tuần trước | Đúng ngày thứ Hai tuần trước |
| 3.17 | Nhiệt độ tháng 11 | Tháng 11 (nếu không có dữ liệu → nói rõ không có dữ liệu) |

## 4. So sánh nhiều khoảng thời gian

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 4.1 | So sánh nhiệt độ trung bình hôm nay với hôm qua | Hai giá trị + chênh lệch (°C và %) |
| 4.2 | Nhiệt độ cao nhất hôm nay so với hôm qua | So sánh giá trị cao nhất, có giờ |
| 4.3 | Độ ẩm hôm nay so với hôm qua | Tự lấy kỳ liền trước, nêu cao/thấp hơn bao nhiêu |
| 4.4 | So sánh nhiệt độ tuần này với tuần trước | Hai tuần; tuần không có dữ liệu phải nói rõ |
| 4.5 | Quạt hôm qua và hôm nay chạy bao lâu | Thời gian bật mỗi ngày + chênh lệch |
| 4.6 | Số lần cảnh báo gas hôm nay so với hôm qua | Số đợt mỗi ngày + chênh lệch |
| 4.7 | Nhiệt độ hôm kia và hôm qua | Ngày thiếu dữ liệu ghi "không có dữ liệu", không bịa số |

## 5. Câu hỏi tiếp nối (giữ ngữ cảnh) – hỏi liên tiếp

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 5.1 | Nhiệt độ trung bình hôm qua | Trung bình hôm qua |
| 5.2 | Còn hôm nay? | Nhiệt độ trung bình **hôm nay** |
| 5.3 | Thế còn độ ẩm | Độ ẩm trung bình hôm nay |
| 5.4 | Cao nhất thì sao | Độ ẩm cao nhất hôm nay |
| 5.5 | Trong tuần này | Độ ẩm cao nhất tuần này |
| 5.6 | Bây giờ thì sao | Độ ẩm hiện tại |
| 5.7 | Thế còn quạt | Trạng thái quạt hiện tại |
| 5.8 | Tắt đi | Gửi lệnh **tắt quạt** (thiết bị vừa nói tới) |
| 5.9 | Bật lại | Bật quạt |

Nhóm tiếp nối lịch sử thiết bị:

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 5.10 | Quạt hôm nay chạy bao lâu | Tổng thời gian bật hôm nay |
| 5.11 | Còn hôm qua | Tổng thời gian bật hôm qua |
| 5.12 | Thế còn đèn sân | Đèn sân, cùng kỳ hôm qua |
| 5.13 | Lần cuối tắt đèn phòng | Lần tắt gần nhất |
| 5.14 | Thế còn quạt | Lần **tắt** quạt gần nhất (giữ hành động "tắt") |

## 6. Nhiều ý định trong một câu

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 6.1 | Bật quạt và cho mình biết nhiệt độ | Dòng 1: kết quả lệnh (chỉ "ESP32 xác nhận" khi có xác nhận) · Dòng 2: nhiệt độ |
| 6.2 | Tắt quạt rồi xem độ ẩm | Lệnh + độ ẩm |
| 6.3 | Bật đèn và quạt | Một lệnh cho cả hai thiết bị |
| 6.4 | Nhiệt độ hôm nay và số lần bật quạt hôm qua | Hai câu trả lời độc lập, mỗi câu đúng kỳ của nó |
| 6.5 | Nhiệt độ với độ ẩm bây giờ | Cả hai chỉ số, không kèm thiết bị |

## 7. Lịch sử hoạt động thiết bị

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 7.1 | Lần cuối bật quạt lúc nào? | Giờ bật gần nhất, giờ tắt sau đó, thời lượng |
| 7.2 | Quạt tắt lần gần nhất khi nào | Giờ tắt gần nhất |
| 7.3 | Hôm nay quạt bật mấy lần? | Số lần bật + lưu ý độ phủ dữ liệu |
| 7.4 | Quạt chạy bao lâu hôm qua | Tổng thời gian bật |
| 7.5 | Tổng thời gian đèn sân bật tuần này | Tổng thời gian tuần |
| 7.6 | Lần cuối bật đèn sân | Nếu không có: "Không tìm thấy … trong 90 ngày" |
| 7.7 | Lệnh điều khiển gần nhất | Lệnh, nguồn (chat/giọng nói/MCP), giờ gửi, giờ ESP32 xác nhận hoặc lý do thất bại |
| 7.8 | Ai bật quạt | Lệnh bật quạt gần nhất và nguồn |
| 7.9 | Lần cuối mở cửa lúc nào | Giờ mở + cách mở (RFID/ứng dụng) |
| 7.10 | Hôm nay có ai mở cửa không | Số lần mở (RFID/ứng dụng), lần gần nhất |

## 8. Cảnh báo cháy, gas, cửa

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 8.1 | Có rò rỉ gas không | Trạng thái hiện tại + đợt gần nhất |
| 8.2 | Có cảnh báo cháy không | Như trên cho lửa |
| 8.3 | Hôm nay có mấy lần cảnh báo gas? | Số **đợt** (không phải số bản ghi), bắt đầu – kết thúc – thời lượng |
| 8.4 | Chi tiết cảnh báo gas hôm nay | Liệt kê từng đợt |
| 8.5 | Lần cảnh báo cháy gần nhất | Chỉ đợt gần nhất |
| 8.6 | Tháng này có bao nhiêu lần báo cháy | Số đợt trong tháng |
| 8.7 | Hôm nay có báo động cửa không | Số đợt báo động cửa, thời lượng |
| 8.8 | Tuần này có cảnh báo gì không | Tổng hợp gas, cháy, cửa |
| 8.9 | Từ 15/12 đến 17/12 có cảnh báo gas không | Khoảng tùy chọn |
| 8.10 | Tháng 3 có rò rỉ gas không | Không có dữ liệu → "không thể kết luận", **không** nói "không có cảnh báo" |

## 9. Mức độ an toàn của ngôi nhà

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 9.1 | Nhà mình có an toàn không? | 🟢 bình thường: "Hiện nhà an toàn…" + số cảnh báo hôm nay |
| 9.2 | (🔴 ESP32 offline) Nhà có an toàn không | "Chưa thể xác nhận nhà an toàn…", nêu giờ mất kết nối; **không** được nói an toàn |
| 9.3 | Kiểm tra an ninh trong nhà | Thiếu dữ liệu cảm biến → "Chưa đủ dữ liệu để kết luận" |
| 9.4 | Nhà có sao không (khi đang có cháy/gas) | Bắt đầu bằng "CẢNH BÁO" |

## 10. Mất kết nối và thiếu dữ liệu (🔴)

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 10.1 | Nhiệt độ hiện tại | Mất kết nối từ giờ nào + giá trị cuối, không coi là hiện tại |
| 10.2 | Quạt đang bật không | "Trạng thái thực tế hiện tại chưa xác định" |
| 10.3 | Bật quạt | "ESP32 đang mất kết nối … nên lệnh chưa được gửi" – **không** báo thành công |
| 10.4 | Lệnh điều khiển gần nhất | Ghi lệnh 10.3 với trạng thái "không gửi được" |
| 10.5 | (🟢, cảm biến DHT lỗi) Nhiệt độ bao nhiêu | "ESP32 vẫn kết nối nhưng chưa gửi giá trị nhiệt độ hợp lệ… (cảm biến báo lỗi đọc)" |

## 11. Trong nhà và thời tiết bên ngoài

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 11.1 | Trời hôm nay có nóng không | Nhiệt độ **trong nhà** |
| 11.2 | Độ ẩm hôm nay | Độ ẩm trong nhà + thấp/cao nhất hôm nay |
| 11.3 | Nóng không | Nhiệt độ trong nhà |
| 11.4 | Thời tiết Hà Nội hôm nay thế nào | Chuyển cho trợ lý chung (dự báo thời tiết) |
| 11.5 | Ngoài trời có mưa không | Chuyển cho trợ lý chung |
| 11.6 | Nhiệt độ ngày mai | "Chỉ có số liệu đo thực tế… không có dự báo cho tương lai" |

## 12. Điều khiển và an toàn lệnh

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 12.1 | Bật quạt | 🟢 "ESP32 xác nhận đã bật quạt mức mạnh." |
| 12.2 | Quạt nhẹ lại | Giảm một nấc |
| 12.3 | Tắt đèn sân sau 10 phút | Hẹn giờ, ESP32 xác nhận |
| 12.4 | Mở cửa | Gửi tín hiệu mở cửa |
| 12.5 | Đừng bật quạt | "Không gửi lệnh điều khiển" |
| 12.6 | Bạn có thể bật quạt không? | Câu hỏi → yêu cầu nói rõ lệnh, **không** tự bật |
| 12.7 | Bật quạt? | Có dấu hỏi → không gửi lệnh |
| 12.8 | Baat quatj | Không đoán động từ điều khiển → yêu cầu viết lại |
| 12.9 | Tắt đi (khi chưa nói thiết bị nào) | Hỏi lại thiết bị nào |

## 13. Ngoài phạm vi nhà thông minh

| # | Câu kiểm thử | Kết quả mong đợi |
|---|---|---|
| 13.1 | Xin chào | Trợ lý chung trả lời |
| 13.2 | Mấy giờ rồi | Không trả lời về thiết bị |
| 13.3 | Hôm nay ăn gà rán nhé | Không hiểu "gà" thành gas |
| 13.4 | Từ nhà đến trường bao xa | Không hiểu "đến" thành đèn |

---

## Tiêu chí đánh giá chung

- Trả lời đúng điều được hỏi, ngắn gọn; chỉ báo cáo chi tiết khi có từ "chi tiết", "báo cáo", "liệt kê".
- Không có từ đệm "nè", "rồi nè".
- Không bịa số liệu, giờ, trạng thái; thiếu dữ liệu phải nêu nguyên nhân (mất kết nối, cảm biến lỗi, không có bản ghi, Supabase lỗi).
- Chỉ nói "ESP32 xác nhận" khi lệnh thật sự được xác nhận.
- Giờ hiển thị theo giờ Việt Nam.
