import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/services/smart_home_service.dart';

const _mint = Color(0xFF2DD4BF);
const _supportHotline = '0336666868';

class HomeSettingsPanel extends StatelessWidget {
  final SmartHome home;
  final void Function(String) open;
  const HomeSettingsPanel({super.key, required this.home, required this.open});

  String time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  Future<void> _showSupport(BuildContext context) => showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Liên hệ trợ giúp'),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hotline hỗ trợ'),
              SizedBox(height: 8),
              SelectableText(_supportHotline),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: home,
      builder: (context, _) {
        final dark = Theme.of(context).brightness == Brightness.dark;
        final muted = Theme.of(context).colorScheme.onSurfaceVariant;
        final telegram = home.telegram;
        final sent = telegram?.lastSentAt;
        final telegramStatus = home.useBridge
            ? !home.bridgeReachable
                ? 'Chưa kết nối được bộ thu nền'
                : home.bridgeStatus['telegram_configured'] != true
                    ? 'Bộ thu chưa có cấu hình Telegram'
                    : home.bridgeStatus['telegram_error']?.toString() ??
                        (home.telegramEnabled
                            ? 'Telegram do bộ thu nền xử lý, kể cả khi đóng ứng dụng'
                            : 'Telegram đang tắt trên bộ thu nền')
            : !home.telegramEnabled
                ? 'Đang tắt'
                : telegram?.lastError != null
                    ? telegram!.lastError!
                    : sent != null
                        ? 'Đã gửi gần nhất lúc ${time(sent)}'
                        : 'Chưa gửi cảnh báo trong phiên này';
        final rssi = home.data['rssi'];
        Widget heading(String text) => Padding(
            key: ValueKey('settings-section-$text'),
            padding: const EdgeInsets.only(top: 22, bottom: 10),
            child: Text(text,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700)));
        Widget card(Widget child) => Container(
            width: double.infinity,
            decoration: BoxDecoration(
                color: dark ? const Color(0xFF131A22) : Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: muted.withValues(alpha: .15))),
            padding: const EdgeInsets.all(16),
            child: Material(color: Colors.transparent, child: child));
        Widget icon(IconData value, Color color) => Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12)),
            child: Icon(value, size: 21, color: color));
        Widget item(IconData value, String title, String subtitle,
                {Color color = _mint, Widget? trailing, VoidCallback? tap}) =>
            ListTile(
                contentPadding: EdgeInsets.zero,
                leading: icon(value, color),
                title: Text(title,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(subtitle,
                        style: TextStyle(fontSize: 12, color: muted))),
                trailing: trailing,
                onTap: tap);
        Widget valueRow(String title, String value) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: Text(title,
                      style: TextStyle(fontSize: 12, color: muted))),
              const SizedBox(width: 12),
              Expanded(
                  child: Text(value,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12))),
            ]));
        final sections = <Widget>[
          Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: dark
                          ? [const Color(0xFF173936), const Color(0xFF15252E)]
                          : [const Color(0xFFD5F5EB), const Color(0xFFE4F1FA)]),
                  borderRadius: BorderRadius.circular(24)),
              child: Row(children: [
                icon(Icons.home_rounded, _mint),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      const Text('Smart Home',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 5),
                      Text('Không gian của bạn · 1 bộ điều khiển',
                          style: TextStyle(fontSize: 12, color: muted)),
                    ]))
              ])),
          heading('Kết nối hệ thống'),
          card(Column(children: [
            item(
                Icons.memory_rounded,
                'Bộ điều khiển ESP32',
                home.online
                    ? 'Đang nhận dữ liệu từ thiết bị'
                    : home.lastSeen == null
                        ? 'Chưa nhận được dữ liệu'
                        : 'Chưa có dữ liệu mới',
                color: home.online ? _mint : Colors.orange,
                trailing: Icon(
                    home.online ? Icons.check_circle : Icons.cloud_off_outlined,
                    size: 20,
                    color: home.online ? _mint : Colors.orange)),
            const Divider(height: 20),
            item(
                Icons.hub_outlined,
                'Kết nối điều khiển',
                home.connecting
                    ? 'Đang kết nối MQTT…'
                    : home.connected
                        ? 'Đã kết nối máy chủ MQTT'
                        : 'Mất kết nối máy chủ MQTT',
                color: const Color(0xFF38BDF8)),
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    onPressed: home.connecting ? null : () => home.connect(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Kết nối lại'))),
          ])),
          heading('Thông báo và cảnh báo'),
          card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            item(Icons.notifications_active_outlined, 'Thông báo trong app',
                'Ghi thông báo khi gas hoặc lửa thay đổi trạng thái',
                color: const Color(0xFFFBBF24),
                trailing: Switch.adaptive(
                    value: home.alertsEnabled, onChanged: home.setAlerts)),
            const Divider(height: 20),
            item(Icons.send_outlined, 'Cảnh báo qua Telegram',
                'Gửi tin nhắn khi phát hiện gas hoặc lửa',
                color: const Color(0xFF38BDF8),
                trailing: Switch.adaptive(
                    value: home.telegramEnabled,
                    onChanged:
                        home.canConfigureTelegram ? home.setTelegram : null)),
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(telegramStatus,
                    style: TextStyle(
                        fontSize: 12,
                        color: telegram?.lastError != null
                            ? Colors.orange
                            : muted))),
            const SizedBox(height: 10),
            Text(
                home.useBridge
                    ? 'Bộ thu nền cần chạy trên máy tính có Internet. Tắt Telegram không tắt còi trên ESP32.'
                    : 'Mở ứng dụng để gửi thông báo Telegram. Còi trên ESP32 vẫn hoạt động khi tắt thông báo.',
                style: TextStyle(fontSize: 12, height: 1.5, color: muted)),
            const Divider(height: 24),
            item(Icons.history_rounded, 'Xem thông báo',
                '${home.events.where((e) => !e.read).length} chưa đọc',
                tap: () => open('notifications'),
                trailing: const Icon(Icons.chevron_right)),
          ])),
          heading('Giao diện'),
          card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Chế độ hiển thị',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            SizedBox(
                width: double.infinity,
                child: SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                          value: ThemeMode.light, label: Text('Sáng')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('Tối')),
                      ButtonSegment(
                          value: ThemeMode.system, label: Text('Tự động')),
                    ],
                    selected: {home.themeMode},
                    onSelectionChanged: (values) =>
                        home.setTheme(values.first))),
            const SizedBox(height: 10),
            Text('Tự động sử dụng giao diện theo thiết bị của bạn.',
                style: TextStyle(fontSize: 12, color: muted)),
          ])),
          heading('Cửa và quyền ra vào'),
          card(item(Icons.contactless_outlined, 'Quản lý cửa và thẻ RFID',
              'Thêm thẻ, đổi tên và thiết lập tự đóng cửa',
              color: const Color(0xFFA78BFA),
              tap: () => open('door'),
              trailing: const Icon(Icons.chevron_right))),
          heading('Thông tin hệ thống'),
          if (home.useBridge)
            card(item(
                Icons.cloud_sync_outlined,
                'Bộ thu nền',
                !home.bridgeReachable
                    ? 'Chưa kết nối · chạy backend/start.ps1'
                    : home.bridgeStatus['database_error']?.toString() ??
                        (home.bridgeStatus['mqtt_connected'] == true
                            ? 'Đã kết nối MQTT · ${home.bridgeStatus['queued'] ?? 0} bản tin chờ lưu'
                            : 'Đang kết nối lại MQTT'),
                color: _mint)),
          const SizedBox(height: 12),
          card(ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              leading:
                  icon(Icons.developer_board_outlined, const Color(0xFF94A3B8)),
              title: const Text('Thiết bị và cảm biến',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: const Text('Thông số kỹ thuật và chẩn đoán',
                  style: TextStyle(fontSize: 12)),
              children: [
                valueRow('Mã thiết bị', home.device ?? 'Chưa xác định'),
                Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                        onPressed: home.device == null
                            ? null
                            : () async {
                                await Clipboard.setData(
                                    ClipboardData(text: home.device!));
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content:
                                              Text('Đã sao chép mã thiết bị')));
                                }
                              },
                        icon: const Icon(Icons.copy_outlined, size: 16),
                        label: const Text('Sao chép mã'))),
                valueRow('Firmware',
                    '${home.data['firmware'] ?? 'Chưa có dữ liệu'}'),
                valueRow(
                    'Wi-Fi ESP32',
                    home.online && rssi is num
                        ? '$rssi dBm'
                        : 'Chưa có dữ liệu mới'),
                valueRow('Máy chủ MQTT', 'broker.emqx.io'),
                valueRow('Ngưỡng gas (ADC)',
                    '${home.data['gas_threshold'] ?? 'Chưa có dữ liệu'}'),
                valueRow('Ngưỡng lửa (ADC)',
                    '${home.data['flame_threshold'] ?? 'Chưa có dữ liệu'}'),
                const SizedBox(height: 8),
                Text(
                    'Ngưỡng do firmware thiết lập. Các giá trị ADC là số đọc cảm biến, không phải nồng độ khí gas hay nhiệt độ.',
                    style: TextStyle(fontSize: 12, height: 1.5, color: muted)),
              ])),
          const SizedBox(height: 12),
          card(item(
              Icons.storage_outlined,
              'Dữ liệu hoạt động',
              home.useBridge
                  ? 'Bộ thu nền lưu lịch sử lên Supabase khi đóng ứng dụng. Máy chạy bộ thu phải bật và có Internet.'
                  : 'Lịch sử được ghi khi ứng dụng đang mở.',
              color: _mint)),
          heading('Trợ giúp'),
          card(item(Icons.support_agent_outlined, 'Liên hệ trợ giúp',
              'Xem hotline hỗ trợ',
              tap: () => _showSupport(context),
              trailing: const Icon(Icons.chevron_right))),
          const SizedBox(height: 22),
          Center(
              child: Text(
                  'Smart Home · Mô hình nhà thông minh\nMột chủ nhà · ESP32 · MQTT · Supabase',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, height: 1.8, color: muted))),
          const SizedBox(height: 12),
        ];
        return LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth < 900) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: sections);
          }
          final groups = <List<Widget>>[];
          for (final item in sections.skip(1)) {
            if (item.key is ValueKey<String> &&
                (item.key as ValueKey<String>)
                    .value
                    .startsWith('settings-section-')) {
              groups.add(<Widget>[]);
            }
            if (groups.isNotEmpty) groups.last.add(item);
          }
          final split = groups.length ~/ 2;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                sections.first,
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: groups
                              .take(split)
                              .expand((group) => group)
                              .toList())),
                  const SizedBox(width: 24),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: groups
                              .skip(split)
                              .expand((group) => group)
                              .toList())),
                ]),
              ]);
        });
      });
}
