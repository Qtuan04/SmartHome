part of 'admin_console.dart';

class BridgeDiagnostics extends StatefulWidget {
  const BridgeDiagnostics({super.key, required this.load});
  final Future<Map<String, dynamic>> Function() load;
  @override
  State<BridgeDiagnostics> createState() => _BridgeDiagnosticsState();
}

class _BridgeDiagnosticsState extends State<BridgeDiagnostics> {
  late Future<_Json> request = Future.sync(widget.load);
  @override
  Widget build(BuildContext context) => FutureBuilder<_Json>(
    future: request,
    builder: (context, result) {
      final busy = result.connectionState != ConnectionState.done;
      final data = result.data;
      Widget row(String label, String value, {bool error = false}) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          error ? Icons.warning_amber_rounded : Icons.info_outline,
          color: error ? Theme.of(context).colorScheme.error : null,
        ),
        title: Text(label),
        subtitle: Text(value),
      );
      return AlertDialog(
        scrollable: true,
        title: const Text('Máy chủ cầu nối'),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (busy)
                const LinearProgressIndicator()
              else if (data == null || data['mqtt_connected'] is! bool)
                const Text(
                  'Không đọc được trạng thái. Kiểm tra địa chỉ backend và dịch vụ /bridge.',
                )
              else ...[
                Text('ESP32 phụ trách • ${data['device'] ?? 'Chưa gán'}'),
                row(
                  'MQTT',
                  data['mqtt_connected'] == true ? 'Đã kết nối' : 'Mất kết nối',
                  error: data['mqtt_connected'] != true,
                ),
                row('Bản tin gần nhất', _dateTime(data['last_received_at'])),
                row(
                  'Ghi Supabase',
                  data['configured'] != true
                      ? 'Thiếu cấu hình'
                      : data['database_error'] != null
                      ? 'Lỗi ghi dữ liệu'
                      : 'Lần cuối • ${_dateTime(data['last_saved_at'])}',
                  error:
                      data['database_error'] != null ||
                      data['configured'] != true,
                ),
                row(
                  'Hàng đợi',
                  "${data['queued'] ?? '—'} đang chờ · ${data['dropped'] ?? '—'} bị loại",
                  error: (num.tryParse('${data['dropped']}') ?? 0) > 0,
                ),
                row(
                  'Telegram',
                  data['telegram_configured'] != true
                      ? 'Chưa cấu hình'
                      : data['telegram_enabled'] != true
                      ? 'Đang tắt'
                      : data['telegram_error'] != null
                      ? 'Lỗi gửi thông báo'
                      : 'Đang bật · Lần gửi cuối ${_dateTime(data['last_telegram_at'])}',
                  error: data['telegram_error'] != null,
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    request = Future.sync(widget.load);
                  }),
            child: const Text('Kiểm tra lại'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      );
    },
  );
}
