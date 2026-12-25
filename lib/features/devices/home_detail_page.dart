import '../settings/home_settings_panel.dart';
import 'package:flutter/material.dart';
import '../../core/services/smart_home_service.dart';

const _accent = Color(0xFF2DD4BF), _purple = Color(0xFFA78BFA);

class HomeDetailPage extends StatefulWidget {
  final SmartHome home;
  final String kind;
  const HomeDetailPage({super.key, required this.home, required this.kind});
  @override
  State<HomeDetailPage> createState() => _HomeDetailPageState();
}

class _HomeDetailPageState extends State<HomeDetailPage> {
  SmartHome get home => widget.home;
  double? draftSpeed;
  String filter = 'Tất cả';
  bool get doorBasicReady =>
      fresh &&
      home.data['door_ready'] != false &&
      (home.data['manual_controls_version'] == 1 ||
          home.data['door_controls_version'] == 1);
  bool get doorAdvancedReady =>
      doorBasicReady && home.data['door_controls_version'] == 1;
  bool get ready => fresh && home.data['controls_version'] == 2;
  bool get fresh => home.fresh('esp32/device/state');
  bool get fan => widget.kind == 'fan';
  String get title => {
        'fan': 'Quạt',
        'light': 'Đèn phòng',
        'door': 'Cửa chính',
        'settings': 'Cài đặt',
        'notifications': 'Thông báo'
      }[widget.kind]!;
  void send(Map<String, dynamic> values) {
    home.command(values);
    if (home.error != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(home.error!)));
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: home,
      builder: (context, _) => Theme(
            data: ThemeData(
                useMaterial3: true,
                fontFamily: 'Inter',
                brightness: home.themeMode == ThemeMode.light
                    ? Brightness.light
                    : home.themeMode == ThemeMode.system
                        ? MediaQuery.platformBrightnessOf(context)
                        : Brightness.dark,
                colorSchemeSeed: _accent),
            child: Builder(
                builder: (context) => Scaffold(
                      backgroundColor:
                          Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF0B0F14)
                              : const Color(0xFFF1F5F9),
                      appBar: AppBar(
                          title: Text(title,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          backgroundColor: Colors.transparent,
                          actions: [
                            if (widget.kind == 'notifications')
                              TextButton(
                                  onPressed: home.markAllRead,
                                  child: const Text('Đánh dấu đã đọc'))
                          ]),
                      body: SafeArea(
                          child: Center(
                              child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 1000),
                                  child: ListView(
                                      padding: const EdgeInsets.all(16),
                                      children: [
                                        if (!home.online &&
                                            widget.kind != 'settings' &&
                                            widget.kind != 'notifications')
                                          panel(const Text(
                                              'Chưa có dữ liệu mới từ ESP32. Tạm dừng điều khiển.')),
                                        if (home.pending.isNotEmpty)
                                          const LinearProgressIndicator(
                                              color: _accent),
                                        if (widget.kind == 'fan' ||
                                            widget.kind == 'light')
                                          ...device(),
                                        if (widget.kind == 'door') ...door(),
                                        if (widget.kind == 'settings')
                                          ...settings(),
                                        if (widget.kind == 'notifications')
                                          ...notifications(),
                                        if (home.error != null)
                                          Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: Text(home.error!,
                                                  style: const TextStyle(
                                                      color: Colors.orange))),
                                      ])))),
                    )),
          ));
  Widget panel(Widget child) => Builder(
      builder: (context) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF131A22)
                  : Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                  color:
                      Theme.of(context).dividerColor.withValues(alpha: 0.15))),
          child: Material(color: Colors.transparent, child: child)));
  Widget label(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 0, 12),
      child: Text(text.toUpperCase(),
          style: const TextStyle(fontSize: 11, letterSpacing: 1)));
  Widget line(IconData icon, String name, String subtitle,
          {Widget? trailing}) =>
      ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon, color: _accent),
          title: Text(name,
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
          trailing: trailing);
  Widget toggle(String key, IconData icon, String name, String subtitle) =>
      line(icon, name, subtitle,
          trailing: Switch(
              value: home.enabled(key),
              onChanged: ready && !home.pending.containsKey(key)
                  ? (v) => send({key: v})
                  : null));
  String remaining(String key) {
    if (!fresh || home.data[key] is! num) return 'Chưa có lịch hẹn';
    final seconds = (home.data[key] as num).toInt();
    return seconds > 0 ? 'Còn ${(seconds / 60).ceil()} phút' : 'Chưa hẹn tắt';
  }

  Widget chips(Map<String, int> options, String key) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: options.entries
          .map((e) => ActionChip(
              label: Text(e.key),
              onPressed: ready ? () => send({key: e.value}) : null))
          .toList());
  List<Widget> device() {
    final speed =
        draftSpeed ?? (home.data['fan_speed'] as num? ?? 255).toDouble();
    final on = fresh && home.enabled(widget.kind);
    return [
      panel(Column(children: [
        if (fan)
          SizedBox(
              height: 188,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox(
                    width: 170,
                    height: 170,
                    child: CircularProgressIndicator(
                        value: fresh ? speed / 255 : 0,
                        strokeWidth: 12,
                        color: const Color(0xFF38BDF8),
                        backgroundColor: const Color(0xFF24303D),
                        strokeCap: StrokeCap.round)),
                Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(fresh ? '${(speed / 255 * 100).round()}%' : '—',
                      style: const TextStyle(
                          fontSize: 40, fontWeight: FontWeight.w700)),
                  Text(deviceTimerStatus(false),
                      style: const TextStyle(fontSize: 12))
                ])
              ]))
        else ...[
          const SizedBox(height: 12),
          const CircleAvatar(
              radius: 44,
              backgroundColor: Color(0xFF3C310B),
              child: Icon(Icons.lightbulb_outline,
                  color: Color(0xFFFBBF24), size: 38)),
          const SizedBox(height: 16),
          Text(
              !fresh
                  ? 'Chưa có dữ liệu'
                  : on
                      ? 'Đang bật'
                      : 'Đang tắt',
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
        ],
        if (fan) ...[
          Slider(
              value: speed.clamp(215, 255),
              min: 215,
              max: 255,
              divisions: 8,
              onChanged:
                  home.online ? (v) => setState(() => draftSpeed = v) : null,
              onChangeEnd: home.online
                  ? (v) {
                      send({
                        'fan': v > 0 ? 'on' : 'off',
                        'fan_speed': v.round()
                      });
                      setState(() => draftSpeed = null);
                    }
                  : null),
          Wrap(
              spacing: 8,
              children: {'Nhẹ': 215, 'Vừa': 235, 'Mạnh': 255}
                  .entries
                  .map((e) => ChoiceChip(
                      label: Text(e.key),
                      selected: (speed - e.value).abs() < 5,
                      onSelected: home.online
                          ? (_) => send({'fan': 'on', 'fan_speed': e.value})
                          : null))
                  .toList()),
        ],
      ])),
      ...deviceTimers(),
      FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF87171),
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(52)),
          onPressed: home.online
              ? () => send({
                    widget.kind: on ? 'off' : 'on',
                    if (fan && !on)
                      'fan_speed': speed > 0 ? speed.round() : 255,
                  })
              : null,
          icon: const Icon(Icons.power_settings_new),
          label: Text('${on ? 'Tắt' : 'Bật'} ${fan ? 'quạt' : 'đèn'}')),
    ];
  }

  bool get timersReady =>
      home.fresh('esp32/device/state') &&
      home.data['${widget.kind}_timer_version'] == 1;

  List<Widget> deviceTimers() => [
        for (final turnOn in [true, false])
          panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            line(
                turnOn
                    ? (fan ? Icons.air : Icons.lightbulb_outline)
                    : Icons.power_settings_new,
                turnOn ? 'Hẹn bật' : 'Hẹn tắt',
                deviceTimerStatus(turnOn),
                trailing: IconButton(
                  tooltip: turnOn ? 'Hủy hẹn bật' : 'Hủy hẹn tắt',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: timersReady &&
                          !home.pending.containsKey(deviceTimerKey(turnOn)) &&
                          (home.data[turnOn
                                          ? '${widget.kind}_on_remaining_s'
                                          : '${widget.kind}_off_remaining_s']
                                      as num? ??
                                  0) >
                              0
                      ? () => send({deviceTimerKey(turnOn): 0})
                      : null,
                )),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule, size: 18),
                label: const Text('Chọn giờ'),
                onPressed: timersReady &&
                        !home.pending.containsKey(deviceTimerKey(turnOn))
                    ? () => pickDeviceTime(turnOn)
                    : null,
              ),
              TextButton(
                onPressed: timersReady &&
                        !home.pending.containsKey(deviceTimerKey(turnOn))
                    ? () => customTimer(
                        timerKey: deviceTimerKey(turnOn),
                        title: turnOn
                            ? 'Hẹn bật sau (phút)'
                            : 'Hẹn tắt sau (phút)')
                    : null,
                child: const Text('Tùy chỉnh số phút'),
              ),
            ]),
          ])),
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 16),
          child: Text(
              'Hẹn một lần, không lặp hằng ngày. Lịch vẫn chạy khi đóng ứng dụng và bị hủy khi ESP32 mất nguồn hoặc khởi động lại.',
              style: TextStyle(fontSize: 12, color: Colors.grey)),
        ),
        if (home.online && !timersReady)
          const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: Text('Cần nạp firmware hỗ trợ hẹn bật / tắt một lần.',
                  style: TextStyle(fontSize: 12, color: Colors.orange))),
      ];

  String deviceTimerKey(bool on) =>
      '${widget.kind}_${on ? 'on' : 'off'}_timer_s';

  String deviceTimerStatus(bool on) {
    if (!timersReady) return 'Chưa có dữ liệu hẹn giờ';
    final seconds = (home.data[on
                ? '${widget.kind}_on_remaining_s'
                : '${widget.kind}_off_remaining_s'] as num? ??
            0)
        .toInt();
    if (seconds <= 0) return 'Chưa đặt hẹn';
    final target = DateTime.now().add(Duration(seconds: seconds));
    final tomorrow = target.day != DateTime.now().day ? ' ngày mai' : '';
    final clock =
        '${target.hour.toString().padLeft(2, '0')}:${target.minute.toString().padLeft(2, '0')}';
    return '$clock$tomorrow · còn ${(seconds / 60).ceil()} phút';
  }

  Future<void> pickDeviceTime(bool on) async {
    final now = DateTime.now();
    final time = await showTimePicker(
        context: context,
        initialTime:
            TimeOfDay.fromDateTime(now.add(const Duration(minutes: 30))));
    if (time == null || !mounted || !timersReady) return;
    final current = DateTime.now();
    var target = DateTime(
        current.year, current.month, current.day, time.hour, time.minute);
    if (!target.isAfter(current)) {
      target = DateTime(
          current.year, current.month, current.day + 1, time.hour, time.minute);
    }
    send({
      deviceTimerKey(on):
          (target.difference(current).inMilliseconds / 1000).ceil()
    });
  }

  Future<void> customTimer(
      {String? timerKey, String title = 'Hẹn tắt (phút)'}) async {
    var input = '';
    final minutes = await showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(title),
                content: TextField(
                    onChanged: (value) => input = value,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(hintText: '1–1440 phút')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Hủy')),
                  FilledButton(
                      onPressed: () {
                        final n = int.tryParse(input);
                        if (n != null && n >= 1 && n <= 1440) {
                          Navigator.pop(ctx, n);
                        }
                      },
                      child: const Text('Lưu'))
                ]));

    if (minutes != null && mounted) {
      if (timerKey != null && !timersReady) return;
      send({timerKey ?? '${widget.kind}_timer_s': minutes * 60});
    }
  }

  List<Widget> door() {
    final open = home.enabled('door_open');
    final held = home.enabled('door_hold');
    final cards = (home.data['rfid_cards'] is List
            ? home.data['rfid_cards'] as List
            : const [])
        .whereType<Map>()
        .toList();
    final canControl = doorBasicReady && !home.pending.containsKey('door');
    final seconds = (home.data['door_close_s'] as num? ?? 5).toInt();
    final readerReady = doorAdvancedReady &&
        home.data['rfid_ready'] == true &&
        home.data['card_storage_ready'] == true;
    return [
      panel(Column(children: [
        const SizedBox(height: 8),
        CircleAvatar(
            radius: 42,
            backgroundColor: _purple.withValues(alpha: 0.14),
            child: Icon(
                open ? Icons.door_front_door_outlined : Icons.lock_outline,
                size: 38,
                color: _purple)),
        const SizedBox(height: 16),
        Text(
            !fresh
                ? 'Chưa có dữ liệu'
                : open
                    ? 'Lệnh mở cửa'
                    : 'Lệnh đóng cửa',
            style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(held ? 'Đang giữ cửa mở' : doorCloseStatus(),
            style: const TextStyle(fontSize: 12, color: Colors.grey)),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
                  onPressed:
                      canControl && !open ? () => send({'door': 'open'}) : null,
                  icon: const Icon(Icons.lock_open, size: 18),
                  label: const Text('Mở cửa'))),
          const SizedBox(width: 12),
          Expanded(
              child: OutlinedButton.icon(
                  onPressed:
                      canControl && open ? () => send({'door': 'close'}) : null,
                  icon: const Icon(Icons.lock_outline, size: 18),
                  label: const Text('Đóng cửa'))),
        ]),
        const SizedBox(height: 14),
        const Text('Trạng thái theo servo, chưa có cảm biến xác nhận cánh cửa.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Colors.grey)),
      ])),
      if (fresh && !doorAdvancedReady)
        panel(const Text(
            'Nạp firmware mới để tùy chỉnh tự đóng và quản lý thẻ RFID.',
            style: TextStyle(fontSize: 12, color: Colors.orange))),
      panel(Column(children: [
        line(Icons.push_pin_outlined, 'Giữ cửa mở',
            'Tạm dừng tự đóng đến khi bạn bỏ giữ hoặc đóng cửa',
            trailing: Switch.adaptive(
                value: held,
                onChanged: doorAdvancedReady &&
                        !home.pending.containsKey('door_hold') &&
                        !home.pending.containsKey('door')
                    ? (value) => send({'door_hold': value})
                    : null)),
        const Divider(),
        line(Icons.timer_outlined, 'Tự đóng cửa',
            'Sau $seconds giây · cài đặt được lưu trên ESP32',
            trailing: Switch.adaptive(
                value: home.enabled('door_auto_close'),
                onChanged: doorAdvancedReady &&
                        !home.pending.containsKey('door_auto_close')
                    ? (value) => send({'door_auto_close': value})
                    : null)),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final value in [3, 5, 10, 30])
            ChoiceChip(
                label: Text('$value giây'),
                selected: fresh && seconds == value,
                onSelected: doorAdvancedReady &&
                        !home.pending.containsKey('door_close_s')
                    ? (_) => send({'door_close_s': value})
                    : null),
          ActionChip(
              label: const Text('Tùy chỉnh'),
              onPressed:
                  doorAdvancedReady && !home.pending.containsKey('door_close_s')
                      ? chooseDoorDelay
                      : null),
        ]),
      ])),
      if (home.data['door_alarm_version'] == 1)
        panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          line(
              Icons.security_outlined,
              fresh && home.enabled('door_alarm')
                  ? 'Cảnh báo thẻ lạ'
                  : 'Chống quẹt thẻ lạ',
              !fresh
                  ? 'Chờ trạng thái ESP32'
                  : home.enabled('door_alarm')
                      ? 'Còi cửa đang kêu · tự dừng sau 10 giây'
                      : '3 lần trong 60 giây → còi kêu 10 giây. Đã ghi nhận ${home.data['door_denied_count'] ?? 0}/3 lần.'),
          if (fresh && home.enabled('door_alarm'))
            TextButton.icon(
                icon: const Icon(Icons.volume_off_outlined, size: 18),
                label: const Text('Tắt cảnh báo cửa'),
                onPressed: !home.pending.containsKey('door_alarm_clear')
                    ? () => send({'door_alarm_clear': true})
                    : null),
          const Text(
              'Còi ưu tiên cảnh báo khí gas và lửa trước cảnh báo cửa.',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
        ])),
      label('Thẻ RFID · ${cards.length}/8'),
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (home.enabled('rfid_enrolling')) ...[
          const LinearProgressIndicator(color: _accent),
          const SizedBox(height: 12),
          const Text('Đưa thẻ mới đến đầu đọc trong 30 giây.',
              style: TextStyle(fontSize: 13)),
          TextButton(
              onPressed:
                  readerReady ? () => send({'rfid_enroll': false}) : null,
              child: const Text('Hủy thêm thẻ')),
        ],
        if (cards.isEmpty)
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Chưa có thẻ. Bấm Thêm thẻ để đăng ký.',
                  style: TextStyle(fontSize: 12, color: Colors.grey))),
        for (final card in cards)
          ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.credit_card, color: _purple),
              title: Text(card['name']?.toString() ?? 'Thẻ RFID',
                  style: const TextStyle(fontSize: 14)),
              subtitle: Text(card['uid']?.toString() ?? '',
                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
              trailing: PopupMenuButton<String>(
                tooltip: 'Quản lý ${card['name']}',
                enabled: doorAdvancedReady &&
                    !home.pending.containsKey('rfid_delete') &&
                    !home.pending.containsKey('rfid_rename'),
                onSelected: (action) => editDoorCard(card, action),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Đổi tên')),
                  PopupMenuItem(value: 'delete', child: Text('Xóa thẻ'))
                ],
              )),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            icon: const Icon(Icons.add_card, size: 18),
            label: const Text('Thêm thẻ'),
            onPressed: readerReady &&
                    cards.length < 8 &&
                    !home.enabled('rfid_enrolling') &&
                    !home.pending.containsKey('rfid_enroll')
                ? enrollDoorCard
                : null),
        if (doorAdvancedReady && !readerReady)
          const Text('Đầu đọc hoặc bộ nhớ thẻ chưa sẵn sàng.',
              style: TextStyle(fontSize: 12, color: Colors.orange)),
      ])),
      if (fresh &&
          home.data['door_error'] is String &&
          (home.data['door_error'] as String).isNotEmpty)
        panel(Text(home.data['door_error'] as String,
            style: const TextStyle(color: Colors.orange))),
      label('Nhật ký ra vào'),
      ...eventList('An ninh'),
    ];
  }

  String doorCloseStatus() {
    if (!fresh) return 'Đang chờ ESP32';
    if (!home.enabled('door_open')) return 'Sẵn sàng mở bằng app hoặc thẻ RFID';
    if (!home.enabled('door_auto_close')) return 'Tự đóng đang tắt';
    final receivedAt = home.stateReceived['door_close_remaining_s'];
    final elapsed = receivedAt == null
        ? 0
        : DateTime.now().difference(receivedAt).inSeconds;
    final remaining =
        ((home.data['door_close_remaining_s'] as num? ?? 0).toInt() - elapsed)
            .clamp(0, 300);
    return remaining > 0
        ? 'Tự đóng sau $remaining giây'
        : 'Đang chờ trạng thái mới';
  }

  Future<String?> doorInput(String title,
      {String initial = '', bool numeric = false}) async {
    final form = GlobalKey<FormState>();
    var input = initial;
    return showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text(title),
              content: Form(
                  key: form,
                  child: TextFormField(
                    initialValue: initial,
                    autofocus: true,
                    maxLength: numeric ? 3 : 20,
                    keyboardType:
                        numeric ? TextInputType.number : TextInputType.text,
                    decoration: InputDecoration(
                        hintText: numeric ? '1–300 giây' : 'Ví dụ: Tuấn'),
                    onChanged: (value) => input = value,
                    validator: (value) {
                      if (numeric) {
                        final seconds = int.tryParse(value ?? '');
                        if (seconds == null || seconds < 1 || seconds > 300) {
                          return 'Nhập từ 1 đến 300 giây';
                        }
                      } else if ((value ?? '').trim().isEmpty) {
                        return 'Nhập tên cho thẻ';
                      }
                      return null;
                    },
                  )),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Hủy')),
                FilledButton(
                    onPressed: () {
                      if (form.currentState!.validate()) {
                        Navigator.pop(ctx, input.trim());
                      }
                    },
                    child: const Text('Lưu'))
              ],
            ));
  }

  Future<void> chooseDoorDelay() async {
    final input = await doorInput('Tự đóng sau',
        initial: '${home.data['door_close_s'] ?? 5}', numeric: true);
    if (input != null && mounted && doorAdvancedReady) {
      send({'door_close_s': int.parse(input)});
    }
  }

  Future<void> enrollDoorCard() async {
    final name = await doorInput('Tên người dùng thẻ');
    if (name != null && mounted && doorAdvancedReady) {
      send({'rfid_enroll': true, 'rfid_name': name});
    }
  }

  Future<void> editDoorCard(Map card, String action) async {
    final uid = card['uid']?.toString();
    if (uid == null) return;
    if (action == 'rename') {
      final name = await doorInput('Đổi tên thẻ',
          initial: card['name']?.toString() ?? '');
      if (name != null && mounted && doorAdvancedReady) {
        send({'rfid_rename': uid, 'rfid_name': name});
      }
    } else {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                title: const Text('Xóa thẻ RFID?'),
                content: Text('Thẻ ${card['name']} sẽ không còn mở được cửa.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Hủy')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Xóa'))
                ],
              ));
      if (confirmed == true && mounted && doorAdvancedReady) {
        send({'rfid_delete': uid});
      }
    }
  }

  List<Widget> settings() => [
        HomeSettingsPanel(
            home: home,
            open: (kind) {
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => HomeDetailPage(home: home, kind: kind)));
            })
      ];
  List<Widget> notifications() => [
        Row(children: [
          const Icon(Icons.notifications_active_outlined, color: _accent),
          const SizedBox(width: 10),
          Expanded(
              child: Text(
                  home.events.any((e) => !e.read)
                      ? '${home.events.where((e) => !e.read).length} thông báo chưa đọc'
                      : 'Bạn đã đọc tất cả thông báo',
                  style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 16),
        Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ['Tất cả', 'An toàn', 'Thiết bị', 'Ra vào']
                .map((s) => ChoiceChip(
                    label: Text(s),
                    selected: filter == s,
                    onSelected: (_) => setState(() => filter = s)))
                .toList()),
        const SizedBox(height: 18),
        ...eventList(filter == 'Tất cả' ? null : filter),
      ];
  List<Widget> eventList(String? category) {
    final group = {
      'An toàn': 'safety',
      'Thiết bị': 'devices',
      'Ra vào': 'access',
      'An ninh': 'access'
    }[category];
    final events = home.events
        .where((e) =>
            category == null ||
            (group != null ? e.activityGroup == group : e.category == category))
        .toList()
      ..sort((a, b) => b.time.compareTo(a.time));
    if (events.isEmpty) {
      return [
        panel(const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Column(children: [
              Icon(Icons.notifications_none, size: 36, color: _accent),
              SizedBox(height: 12),
              Text('Chưa có thông báo'),
              SizedBox(height: 6),
              Text('Các cập nhật mới sẽ xuất hiện tại đây.',
                  style: TextStyle(fontSize: 12))
            ])))
      ];
    }
    final widgets = <Widget>[];
    String? previousDay;
    final now = DateTime.now();
    for (final e in events) {
      final day = DateUtils.dateOnly(e.time);
      final today = DateUtils.dateOnly(now);
      final dayLabel = day == today
          ? 'Hôm nay'
          : day == today.subtract(const Duration(days: 1))
              ? 'Hôm qua'
              : '${e.time.day}/${e.time.month}/${e.time.year}';
      if (dayLabel != previousDay) {
        widgets.add(Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 10),
            child: Text(dayLabel,
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600))));
        previousDay = dayLabel;
      }
      final safety = e.activityGroup == 'safety';
      final access = e.activityGroup == 'access';
      final color = e.isRecovery
          ? _accent
          : safety
              ? const Color(0xFFFB923C)
              : access
                  ? _purple
                  : const Color(0xFF38BDF8);
      final icon = e.isRecovery
          ? Icons.verified_user_outlined
          : safety
              ? Icons.warning_amber_rounded
              : access
                  ? Icons.door_front_door_outlined
                  : Icons.devices_outlined;
      widgets.add(panel(ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        onTap: () => home.markRead(e),
        leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                color: color.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: color, size: 22)),
        title: Text(e.displayTitle,
            style: TextStyle(
                fontSize: 13,
                fontWeight: e.read ? FontWeight.w500 : FontWeight.w700)),
        subtitle: Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Text(
                '${safety ? 'An toàn' : access ? 'Ra vào' : 'Thiết bị'} · '
                '${e.time.hour.toString().padLeft(2, '0')}:${e.time.minute.toString().padLeft(2, '0')}',
                style: const TextStyle(fontSize: 11))),
        trailing:
            !e.read ? const Icon(Icons.circle, size: 7, color: _accent) : null,
      )));
    }
    return widgets;
  }
}
