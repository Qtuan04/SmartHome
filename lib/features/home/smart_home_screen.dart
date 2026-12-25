import '../automation/scene_editor.dart';
import '../../core/services/scene_schedule.dart';
import '../../core/widgets/responsive_home_shell.dart';
import '../settings/home_settings_panel.dart';
import '../assistant/home_ai_page.dart';
import 'dart:async';
import '../devices/home_detail_page.dart';
import '../activity/activity_panel.dart';
import '../security/fire_alarm_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/services/smart_home_service.dart';
import '../../core/widgets/home_palette.dart';

const bg = HomePalette.background,
    card = HomePalette.surface,
    border = HomePalette.border,
    accent = HomePalette.accent,
    muted = HomePalette.muted,
    purple = Color(0xFFA78BFA);

class SmartHomeScreen extends StatefulWidget {
  const SmartHomeScreen({
    super.key,
    this.controller,
    this.assignedDevice,
    this.storageOwner,
    this.chooseHome,
    this.accountName,
    this.onSignOut,
    this.accountPage,
  });
  final SmartHome? controller;
  final String? assignedDevice;
  final String? storageOwner;
  final VoidCallback? chooseHome;
  final String? accountName;
  final Future<void> Function()? onSignOut;
  final WidgetBuilder? accountPage;
  @override
  State<SmartHomeScreen> createState() => _SmartHomeScreenState();
}

class _SmartHomeScreenState extends State<SmartHomeScreen> {
  late final SmartHome home = widget.controller ?? SmartHome(
    assignedDevice: widget.assignedDevice, storageOwner: widget.storageOwner);
  bool get lightTheme =>
      home.themeMode == ThemeMode.light ||
      (home.themeMode == ThemeMode.system &&
          MediaQuery.platformBrightnessOf(context) == Brightness.light);
  Color get bg =>
      lightTheme ? HomePalette.lightBackground : HomePalette.background;
  Color get card => lightTheme ? Colors.white : HomePalette.surface;
  int tab = 0;
  OverlayEntry? fireOverlay;
  DateTime clockTime = DateTime.now();
  Timer? clockTimer;
  @override
  void initState() {
    super.initState();
    clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = DateTime.now();
      if (mounted &&
          (now.minute != clockTime.minute ||
              now.hour != clockTime.hour ||
              now.day != clockTime.day)) {
        setState(() => clockTime = now);
      }
    });
    home.addListener(syncFireOverlay);
    syncFireOverlay();
  }

  void syncFireOverlay() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (home.fireEmergency && fireOverlay == null) {
        fireOverlay = OverlayEntry(
            builder: (_) =>
                Positioned.fill(child: FireAlarmScreen(home: home)));
        Overlay.of(context, rootOverlay: true).insert(fireOverlay!);
      } else if (!home.fireEmergency && fireOverlay != null) {
        fireOverlay!.remove();
        fireOverlay!.dispose();
        fireOverlay = null;
      }
    });
  }

  @override
  void dispose() {
    clockTimer?.cancel();
    home.removeListener(syncFireOverlay);
    fireOverlay?.remove();
    fireOverlay?.dispose();
    if (widget.controller == null) home.dispose();
    super.dispose();
  }

  String value(String key, String unit, String topic) =>
      home.fresh('esp32/$topic/data') && home.data[key] != null
          ? '${home.data[key]}$unit'
          : '—';
  bool get stateFresh => home.fresh('esp32/device/state');
  String state(String key, String on, String off) =>
      !home.stateFresh(key) || !home.data.containsKey(key)
          ? 'Chưa có dữ liệu'
          : home.enabled(key)
              ? on
              : off;
  void send(Map<String, dynamic> command) {
    home.command(command);
    if (home.error != null) {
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
                brightness: lightTheme ? Brightness.light : Brightness.dark,
                scaffoldBackgroundColor: bg,
                colorScheme: ColorScheme.fromSeed(
                    brightness: lightTheme ? Brightness.light : Brightness.dark,
                    seedColor: accent,
                    primary: accent,
                    surface: card,
                    onPrimary: const Color(0xFF04201C)),
                fontFamily: 'Inter',
                dividerColor: lightTheme ? const Color(0xFFE2E8F0) : border,
                textTheme: TextTheme(
                    bodyMedium: TextStyle(
                        color: lightTheme
                            ? const Color(0xFF131A22)
                            : const Color(0xFFF1F5F9)))),
            child: ResponsiveHomeShell(
              selected: tab,
              onSelected: (index) => setState(() => tab = index),
              title: ['Smart Home', 'Tự động', 'Hoạt động', 'Cài đặt'][tab],
              subtitle: tab == 0
                  ? '${home.online ? '● Trực tuyến' : '● Ngoại tuyến'}   ◷ ${clockTime.hour.toString().padLeft(2, '0')}:${clockTime.minute.toString().padLeft(2, '0')}'
                  : [
                      '',
                      'Quy tắc và lịch của nhà bạn',
                      'Dữ liệu và sự kiện từ thiết bị',
                      'Tài khoản và tùy chọn ngôi nhà'
                    ][tab],
              online: home.online,
              actions: [
                if (widget.chooseHome != null)
                  IconButton(tooltip: 'Nhà và thiết bị', icon: const Icon(Icons.home_work_outlined),
                    onPressed: widget.chooseHome),
                if ((!kIsWeb || home.bridgeMatches) &&
                    MediaQuery.sizeOf(context).width >= 1100)
                  FilledButton.tonalIcon(
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => HomeAiPage(home: home))),
                      icon: const Icon(Icons.auto_awesome, size: 18),
                      label: const Text('Trợ lý AI'))
                else if (!kIsWeb || home.bridgeMatches)
                  IconButton(
                      tooltip: 'Trợ lý AI',
                      onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => HomeAiPage(home: home))),
                      icon: const Icon(Icons.auto_awesome, color: accent)),
                IconButton(
                    tooltip: 'Thông báo',
                    onPressed: () => details('notifications'),
                    icon: Badge(
                        isLabelVisible: home.events.any((event) => !event.read),
                        label: Text(
                            '${home.events.where((event) => !event.read).length}'),
                        child: const Icon(Icons.notifications_outlined))),
              ],
              children: [
                ...[house, automation, activity, account][tab]()
              ],
            ),
          ));
  Widget box(Widget child, {Color? color}) => Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: color ?? card,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: border)),
      child: child);
  Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 12),
      child: Text(text.toUpperCase(),
          style:
              const TextStyle(color: muted, fontSize: 11, letterSpacing: 1.2)));
  Widget row(IconData icon, String title, String sub,
          {Widget? trailing, Color color = accent, VoidCallback? tap}) =>
      Material(
          type: MaterialType.transparency,
          child: ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: tap,
              leading: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: color, size: 22)),
              title: Text(title,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle:
                  Text(sub, style: const TextStyle(fontSize: 11, color: muted)),
              trailing: trailing));
  List<Widget> house() {
    final alarm = home.data['gas'] == 'DETECTED' ||
        home.data['fire'] == 'DETECTED' ||
        (home.stateFresh('door_alarm') && home.enabled('door_alarm'));
    return [
      Row(children: [
        Expanded(
          flex: 3,
          child: overviewCard(
            tint: alarm ? const Color(0xFFF87171) : accent,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(
                    alarm
                        ? Icons.shield_outlined
                        : Icons.verified_user_outlined,
                    color: alarm ? const Color(0xFFF87171) : accent,
                    size: 24),
                const SizedBox(width: 8),
                const Text('Giám sát',
                    style:
                        TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              ]),
              const Spacer(),
              Text(
                !home.online
                    ? 'Chờ kết nối'
                    : alarm
                        ? 'Cảnh báo'
                        : home.fresh('esp32/mqsensor/data') &&
                                home.fresh('esp32/flamesensor/data')
                            ? 'Không báo'
                            : 'Đang kiểm tra',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: alarm
                        ? const Color(0xFFF87171)
                        : lightTheme
                            ? const Color(0xFF0F766E)
                            : accent),
              ),
              const SizedBox(height: 4),
              Text('Khí gas, lửa và cửa',
                  style: TextStyle(
                      fontSize: 10,
                      color: lightTheme ? const Color(0xFF64748B) : muted)),
            ]),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: Semantics(
            button: true,
            label: 'Nhiệt độ và độ ẩm',
            child: Material(
              color: card,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => info('Nhiệt độ & độ ẩm',
                    'Nhiệt độ: ${value('temp_c', '°C', 'dht22')}\nĐộ ẩm: ${value('hum_pct', '%', 'dht22')}\nCảm biến DHT22 cập nhật mỗi 5 giây.'),
                child: overviewCard(
                    child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    climateReading(
                        Icons.thermostat_outlined,
                        'Nhiệt độ',
                        value('temp_c', '°C', 'dht22'),
                        const Color(0xFFF59E0B)),
                    Divider(height: 12, color: border.withValues(alpha: 0.5)),
                    climateReading(
                        Icons.water_drop_outlined,
                        'Độ ẩm',
                        value('hum_pct', '%', 'dht22'),
                        const Color(0xFF38BDF8)),
                  ],
                )),
              ),
            ),
          ),
        ),
      ]),
      Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 16),
          child: Row(children: [
            const Expanded(
                child: Text('Thiết bị',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
            Text('Điều khiển nhanh',
                style: TextStyle(
                    color: lightTheme ? const Color(0xFF64748B) : muted,
                    fontSize: 12)),
          ])),
      LayoutBuilder(
          builder: (context, c) => Wrap(spacing: 12, runSpacing: 12, children: [
                deviceTile(
                    c.maxWidth,
                    Icons.lightbulb_outline,
                    'Đèn phòng',
                    state('light', 'Đang bật', 'Đang tắt'),
                    'light',
                    () =>
                        send({'light': home.enabled('light') ? 'off' : 'on'})),
                deviceTile(
                    c.maxWidth,
                    Icons.air,
                    'Quạt',
                    state('fan', 'Đang chạy', 'Đang tắt'),
                    'fan',
                    () => send({
                          'fan': home.enabled('fan') ? 'off' : 'on',
                          'fan_speed': 255
                        })),
                deviceTile(
                    c.maxWidth,
                    Icons.wb_sunny_outlined,
                    'Đèn sân',
                    state('porch_light', 'Đang bật', 'Đang tắt'),
                    'porch_light',
                    () => info('Đèn sân',
                        'Tự bật dưới 60 lux, tắt từ 80 lux. Cảm biến ánh sáng điều khiển trực tiếp trên ESP32.')),
                deviceTile(
                    c.maxWidth,
                    Icons.lock_outline,
                    'Cửa chính',
                    state('door_open', 'Lệnh mở', 'Lệnh đóng'),
                    'door_open',
                    () => details('door')),
              ])),
      if (home.pending.isNotEmpty)
        const Text('Đang chờ thiết bị xác nhận…',
            style: TextStyle(color: accent)),
      if (home.error != null)
        Text(home.error!, style: const TextStyle(color: Color(0xFFFBBF24))),
    ];
  }

  Widget overviewCard({required Widget child, Color? tint}) => Ink(
        height: MediaQuery.sizeOf(context).width >= 840 ? 180 : 140,
        padding:
            EdgeInsets.all(MediaQuery.sizeOf(context).width >= 840 ? 20 : 14),
        decoration: BoxDecoration(
          color: tint == null
              ? card
              : Color.alphaBlend(
                  tint.withValues(alpha: lightTheme ? 0.07 : 0.10), card),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: tint?.withValues(alpha: 0.25) ??
                  (lightTheme ? const Color(0xFFE2E8F0) : border)),
        ),
        child: child,
      );

  Widget climateReading(
          IconData icon, String label, String reading, Color tint) =>
      Row(children: [
        Icon(icon, size: 18, color: tint),
        const SizedBox(width: 7),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: TextStyle(
                  fontSize: 10,
                  color: lightTheme ? const Color(0xFF64748B) : muted)),
          FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(reading,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w700))),
        ])),
      ]);
  Widget deviceTile(double width, IconData icon, String title, String sub,
      String key, VoidCallback tap) {
    final deviceColor = HomePalette.device(key, light: lightTheme);
    final active = home.enabled(key);
    final extra = ['porch_light', 'door_open'].contains(key);
    final controlled = key == 'light' || key == 'fan' || extra;
    final pendingKey = key == 'door_open' ? 'door' : key;
    final ready = home.online &&
        (!extra ||
            (home.stateFresh(key) &&
                home.data['manual_controls_version'] == 1 &&
                home.data.containsKey(key))) &&
        (key != 'door_open' || home.data['door_ready'] != false) &&
        !home.pending.containsKey(pendingKey);
    void toggle() {
      if (key == 'porch_light') {
        send({'porch_light': active ? 'off' : 'on'});
      } else if (key == 'door_open') {
        send({'door': active ? 'close' : 'open'});
      } else {
        tap();
      }
    }

    return SizedBox(
        width: width >= 960 ? (width - 36) / 4 : (width - 12) / 2,
        child: Material(
            color: active
                ? Color.alphaBlend(
                    deviceColor.withValues(alpha: lightTheme ? 0.09 : 0.12),
                    card)
                : card,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: ready ? toggle : null,
                child: Container(
                    height: 176,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                        border: Border.all(
                            color: active
                                ? deviceColor.withValues(alpha: 0.4)
                                : lightTheme
                                    ? const Color(0xFFE2E8F0)
                                    : border),
                        borderRadius: BorderRadius.circular(20)),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    deviceColor.withValues(
                                        alpha: active ? 0.26 : 0.17),
                                    deviceColor.withValues(alpha: 0.06)
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(
                                    color: deviceColor.withValues(alpha: 0.22)),
                              ),
                              child: Icon(icon, color: deviceColor, size: 27),
                            ),
                            const Spacer(),
                            if (home.pending.containsKey(pendingKey))
                              const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                            else
                              Icon(Icons.circle,
                                  size: 7, color: active ? deviceColor : border)
                          ]),
                          const Spacer(),
                          Text(title,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          if (controlled)
                            SizedBox(
                              height: 36,
                              child: Row(children: [
                                Text(
                                    !home.stateFresh(key)
                                        ? '—'
                                        : key == 'door_open'
                                            ? (active ? 'Lệnh mở' : 'Lệnh đóng')
                                            : active
                                                ? 'Bật'
                                                : 'Tắt',
                                    style: const TextStyle(fontSize: 12)),
                                const Spacer(),
                                Switch.adaptive(
                                  value: active,
                                  onChanged: ready ? (_) => toggle() : null,
                                ),
                              ]),
                            ),
                          if (extra &&
                              home.data['manual_controls_version'] != 1)
                            const Text('Cần cập nhật firmware',
                                style: TextStyle(fontSize: 10, color: muted)),
                        ])))));
  }

  Future<void> configureScene(String name) async {
    await home.refreshScenes();
    if (!mounted) return;
    await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 560),
        backgroundColor: card,
        builder: (_) => SceneEditor(home: home, name: name));
  }

  void info(String title, String text) => showModalBottomSheet(
      context: context,
      backgroundColor: card,
      builder: (_) => SafeArea(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    Text(text),
                    const SizedBox(height: 24)
                  ]))));
  void details(String key) => Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => HomeDetailPage(home: home, kind: key)));

  Widget automationTile(IconData icon, String title, String subtitle,
          Color color, VoidCallback onTap) =>
      Material(
          color: card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: const BorderSide(color: border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
              onTap: onTap,
              child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                  color: color.withValues(alpha: .13),
                                  borderRadius: BorderRadius.circular(14)),
                              child: Icon(icon, color: color, size: 22)),
                          const SizedBox(width: 12),
                          Expanded(
                              child: Text(title,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700))),
                          Icon(Icons.chevron_right_rounded,
                              color: color, size: 20),
                        ]),
                        const SizedBox(height: 12),
                        Text(subtitle,
                            style: const TextStyle(
                                color: muted, fontSize: 12, height: 1.5)),
                      ]))));

  List<Widget> automation() {
    final porchReady = home.stateFresh('porch_auto') &&
        home.data['manual_controls_version'] == 1 &&
        !home.pending.containsKey('porch_auto');
    final safetyFresh = home.stateFresh('gas') && home.stateFresh('fire');
    final detected =
        home.data['gas'] == 'DETECTED' || home.data['fire'] == 'DETECTED';
    final safetyColor = detected
        ? const Color(0xFFF87171)
        : safetyFresh
            ? accent
            : const Color(0xFFFBBF24);
    final status = detected
        ? (safetyFresh ? 'Đang cảnh báo' : 'Cần kiểm tra')
        : safetyFresh
            ? 'Không báo'
            : 'Chờ dữ liệu';
    Widget scene(String name, IconData icon, Color color,
        {bool compact = false}) {
      final values = home.scenes[name]!;
      String action(String key) => sceneHasTimer(values, key, 'on')
          ? 'Hẹn bật'
          : values[key] == 'on'
              ? 'Bật'
              : values[key] == 'off'
                  ? 'Tắt'
                  : 'Chưa chọn';
      final speed = values['fan_speed'] == 215
          ? 'nhẹ'
          : values['fan_speed'] == 235
              ? 'vừa'
              : 'mạnh';
      final timer = (values['fan_off_timer_s'] as int? ?? 0) ~/ 60;
      final scheduled = sceneDevices.any((device) => ['on', 'off']
          .any((direction) => sceneHasTimer(values, device, direction)));
      final last = home.sceneRuns[name];
      if (compact) {
        return Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: color.withValues(alpha: .28))),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon, color: color, size: 20),
                const Spacer(),
                SizedBox(
                    width: 28,
                    height: 28,
                    child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: 'Chỉnh sửa $name',
                        onPressed: () => configureScene(name),
                        icon: const Icon(Icons.more_horiz, size: 18)))
              ]),
              const SizedBox(height: 6),
              Text(name,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700)),
              if (scheduled)
                const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Có hẹn giờ',
                        style: TextStyle(color: muted, fontSize: 10))),
              SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                      style: TextButton.styleFrom(
                          foregroundColor: color,
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact),
                      onPressed: home.pending.isEmpty
                          ? () => home.runScene(name)
                          : null,
                      icon: const Icon(Icons.play_arrow_rounded, size: 16),
                      label:
                          const Text('Chạy', style: TextStyle(fontSize: 12)))),
            ]));
      }
      return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: color.withValues(alpha: 0.28))),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: color, size: 20)),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(name,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w700))),
              IconButton(
                  tooltip: 'Chỉnh sửa $name',
                  onPressed: () => configureScene(name),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.more_horiz, size: 20))
            ]),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                  child: Text(
                      'Đèn: ${action('light')} · Quạt: ${values['fan'] == 'on' ? speed : action('fan')}${timer > 0 ? '\nTắt quạt sau $timer phút' : ''}',
                      style: const TextStyle(
                          color: muted, fontSize: 12, height: 1.5))),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      foregroundColor: color,
                      backgroundColor: color.withValues(alpha: .12)),
                  onPressed:
                      home.pending.isEmpty ? () => home.runScene(name) : null,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Chạy')),
            ]),
            if (home.sceneResults[name] != null)
              Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(home.sceneResults[name]!,
                      style: const TextStyle(fontSize: 12, color: muted))),
            if (last != null)
              Text(
                  'Lần chạy: ${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 12, color: muted)),
          ]));
    }

    final scenes = <Widget>[
      heading('Ngữ cảnh'),
      const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
              'Chỉnh giờ bật / tắt trong dấu ⋯, rồi bấm Chạy để áp dụng.',
              style: TextStyle(color: muted, fontSize: 12))),
      LayoutBuilder(builder: (_, constraints) {
        final compact = constraints.maxWidth < 650;
        final cards = [
          scene('Về nhà', Icons.home_rounded, accent, compact: compact),
          scene('Rời nhà', Icons.logout_rounded, const Color(0xFF38BDF8),
              compact: compact),
          scene('Đi ngủ', Icons.bedtime_outlined, purple, compact: compact)
        ];
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) SizedBox(width: compact ? 8 : 14),
            Expanded(child: cards[i])
          ]
        ]);
      }),
      if (MediaQuery.sizeOf(context).width < 840 &&
          home.sceneResults.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
                home.sceneResults.entries
                    .map((entry) => '${entry.key}: ${entry.value}')
                    .join('\n'),
                style: const TextStyle(color: muted, fontSize: 12))),
      const SizedBox(height: 14),
    ];
    final deviceSettings = <Widget>[
      heading('Thiết lập thiết bị'),
      IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: automationTile(
                Icons.lightbulb_outline,
                'Đèn phòng',
                'Hẹn bật / tắt theo giờ hoặc số phút',
                const Color(0xFFFBBF24),
                () => details('light'))),
        const SizedBox(width: 12),
        Expanded(
            child: automationTile(
                Icons.air_rounded,
                'Quạt',
                'Chọn tốc độ và hẹn bật / tắt',
                const Color(0xFF38BDF8),
                () => details('fan'))),
      ])),
      const SizedBox(height: 12),
      box(row(Icons.lock_outline, 'Cửa chính', 'Thẻ RFID và thiết lập tự đóng',
          color: purple,
          tap: () => details('door'),
          trailing: const Icon(Icons.chevron_right, size: 22))),
      box(row(
          Icons.wb_sunny_outlined,
          'Đèn sân tự động',
          home.stateFresh('porch_auto')
              ? home.enabled('porch_auto')
                  ? 'Bật dưới 60 lux · tắt từ 80 lux'
                  : 'Đang dùng điều khiển thủ công'
              : 'Chờ trạng thái từ ESP32',
          color: const Color(0xFFFB923C),
          trailing: Switch.adaptive(
              value: home.enabled('porch_auto'),
              onChanged:
                  porchReady ? (on) => send({'porch_auto': on}) : null))),
    ];
    final safetySettings = <Widget>[
      heading('An toàn trong nhà'),
      Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
              color: safetyColor.withValues(alpha: lightTheme ? .07 : .09),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: safetyColor.withValues(alpha: .25))),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.shield_outlined, color: safetyColor, size: 25),
              const SizedBox(width: 10),
              const Expanded(
                  child: Text('Bảo vệ gas & lửa',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700)))
            ]),
            const SizedBox(height: 16),
            Text(status,
                style: TextStyle(
                    color: safetyColor,
                    fontSize: 21,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
                detected
                    ? safetyFresh
                        ? 'Cảm biến đang báo phát hiện gas hoặc lửa. Kiểm tra khu vực ngay.'
                        : 'Lần cập nhật trước có cảnh báo. Chưa có dữ liệu mới để xác nhận đã hết.'
                    : safetyFresh
                        ? 'Chưa phát hiện gas hoặc lửa trong lần cập nhật mới nhất.'
                        : 'Chưa đủ dữ liệu mới từ cảm biến gas và lửa.',
                style:
                    const TextStyle(color: muted, fontSize: 12, height: 1.6)),
            Divider(height: 28, color: safetyColor.withValues(alpha: .2)),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.volume_up_outlined, color: safetyColor, size: 19),
              const SizedBox(width: 9),
              const Expanded(
                  child: Text('Có gas hoặc lửa → ESP32 kích hoạt còi',
                      style: TextStyle(fontSize: 12, height: 1.5)))
            ]),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.send_outlined, color: safetyColor, size: 18),
              const SizedBox(width: 9),
              Expanded(
                  child: Text(
                      home.useBridge
                          ? !home.bridgeReachable
                              ? 'Chưa kết nối bộ thu nền'
                              : home.telegramEnabled
                                  ? 'Telegram bật trên bộ thu nền'
                                  : 'Telegram đang tắt'
                          : home.telegramEnabled
                              ? 'Telegram đang bật · cần mở ứng dụng'
                              : 'Telegram đang tắt trong Cài đặt',
                      style: const TextStyle(
                          color: muted, fontSize: 12, height: 1.5)))
            ]),
            const SizedBox(height: 8),
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                    onPressed: () => details('notifications'),
                    label: const Text('Xem thông báo'),
                    icon: const Icon(Icons.arrow_forward, size: 16))),
          ])),
    ];
    return [
      ...scenes,
      LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 1000) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [...deviceSettings, ...safetySettings]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              flex: 2,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: deviceSettings)),
          const SizedBox(width: 24),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: safetySettings)),
        ]);
      }),
    ];
  }

  List<Widget> activity() => [ActivityPanel(home: home)];
  List<Widget> account() => [
    if (widget.accountPage case final page?)
      Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Builder(
          builder: (context) => ListTile(
            leading: const Icon(Icons.account_circle_outlined),
            title: const Text('Tài khoản'),
            subtitle: Text(widget.accountName ?? 'Hồ sơ và bảo mật'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final theme = Theme.of(context);
              Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => Theme(data: theme, child: Builder(builder: page)),
              ));
            },
          ),
        ),
      )
    else if (widget.onSignOut != null)
      ListTile(
        leading: const Icon(Icons.account_circle_outlined),
        title: const Text('Tài khoản'),
        subtitle: Text(widget.accountName ?? ''),
        trailing: TextButton(
          onPressed: () async {
            try {
              await widget.onSignOut!();
            } catch (_) {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Chưa đăng xuất được. Vui lòng thử lại.')),
              );
            }
          },
          child: const Text('Đăng xuất'),
        ),
      ),
    HomeSettingsPanel(home: home, open: details),
  ];
}
