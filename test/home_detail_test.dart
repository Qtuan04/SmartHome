import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/features/devices/home_detail_page.dart';
import 'package:iot_controller/features/home/smart_home_screen.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:iot_controller/features/automation/scene_editor.dart';

class RecordingHome extends SmartHome {
  final List<Map<String, dynamic>> commands = [];
  RecordingHome() : super(start: false, useBridge: false);
  @override
  bool command(Map<String, dynamic> values) {
    commands.add(values);
    return true;
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  RecordingHome fixture() {
    final home = RecordingHome()..connected = true;
    home.ingest('esp32/device/state', {
      'device': 'esp32_smarthome_test',
      'controls_version': 2,
      'fan': 'ON',
      'fan_speed': 153,
      'light': 'ON',
      'light_schedule': true,
      'light_on_min': 1080,
      'light_off_min': 1380,
      'light_days': 127,
      'door_open': false,
      'door_ready': true,
      'manual_controls_version': 1,
      'door_controls_version': 1,
      'door_auto_close': true,
      'door_close_s': 5,
      'door_hold': false,
      'rfid_ready': true,
      'card_storage_ready': true,
      'rfid_cards': [
        {'uid': 'AABBCCDD', 'name': 'Tuấn'}
      ],
      'rfid_registered': true,
      'gas_threshold': 1500,
      'flame_threshold': 1000,
      'clock_ready': true
    });
    return home;
  }

  test('Acknowledgement must match request ID', () {
    final home = fixture();
    home.pending['fan_auto'] = DateTime.now();
    home.requests['r1'] = ['fan_auto'];
    home.ingest('esp32/device/state',
        {'device': home.device, 'fan_auto': false, 'request_id': 'old'});
    expect(home.pending.containsKey('fan_auto'), isTrue);
    home.ingest('esp32/device/state',
        {'device': home.device, 'fan_auto': true, 'request_id': 'r1'});
    expect(home.pending, isEmpty);
    home.dispose();
  });
  test('Legacy output reply confirms commands without request ID', () {
    final home = SmartHome(start: false)..connected = true;
    home.ingest(
        'esp32/dht22/data', {'device': 'esp32_smarthome_test', 'temp_c': 29.6});
    home.pending['fan'] = DateTime.now();
    home.pendingValues['fan'] = 'on';
    home.requests['legacy'] = ['fan'];
    home.ingest('esp32/dht22/data', {'device': home.device, 'temp_c': 30});
    expect(home.pending.containsKey('fan'), isTrue);
    home.ingest('esp32/device/state', {'device': home.device, 'fan': 'OFF'});
    expect(home.pending.containsKey('fan'), isTrue);
    home.ingest('esp32/device/state', {'device': home.device, 'fan': 'ON'});
    expect(home.pending, isEmpty);
    expect(home.requests, isEmpty);
    home.dispose();
  });
  test('Scene choices persist across app sessions', () async {
    final home = RecordingHome();
    await home.saveScene('Đi ngủ', {'light': 'on', 'fan': 'off'});
    final restored = RecordingHome();
    await restored.restorePreferences();
    expect(restored.scenes['Đi ngủ'], {'light': 'on', 'fan': 'off'});
    home.dispose();
    restored.dispose();
  });

  testWidgets(
      'Quick controls use fresh individual states without a full snapshot',
      (tester) async {
    final home = RecordingHome()..connected = true;
    home.ingest('esp32/sys/status', {
      'device': 'esp32_smarthome_test',
      'light': 'OFF',
      'fan': 'OFF',
      'fan_speed': 0,
    });
    await tester
        .pumpWidget(MaterialApp(home: SmartHomeScreen(controller: home)));
    expect(home.fresh('esp32/device/state'), isFalse);
    final switches = find.byType(Switch);
    await tester.ensureVisible(switches.first);
    await tester.pumpAndSettle();
    await tester.tap(switches.first);
    expect(home.commands.last, {'light': 'on'});
    await tester.tap(switches.at(1));
    expect(home.commands.last, {'fan': 'on', 'fan_speed': 255});
    home.stateReceived['light'] =
        DateTime.now().subtract(const Duration(seconds: 30));
    home.notifyListeners();
    await tester.pump();
    expect(tester.widget<Switch>(switches.first).onChanged, isNotNull);
    await tester.tap(find.text('Đèn phòng'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(home.commands.last, {'light': 'on'});
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });

  testWidgets('Outdoor controls send manual commands and allow automatic mode',
      (tester) async {
    final home = fixture();
    home.ingest('esp32/device/state', {
      'device': home.device,
      'manual_controls_version': 1,
      'porch_light': 'OFF',
      'rack_retracted': false,
      'porch_auto': true,
      'rack_auto': true,
    });
    await tester
        .pumpWidget(MaterialApp(home: SmartHomeScreen(controller: home)));
    final switches = find.byType(Switch);
    await tester.ensureVisible(switches.at(2));
    await tester.pumpAndSettle();
    await tester.tap(switches.at(2));
    await tester.pump();
    expect(home.commands.last, {'porch_light': 'on'});
    await tester.ensureVisible(switches.at(3));
    await tester.pumpAndSettle();
    await tester.tap(switches.at(3));
    await tester.pump();
    expect(home.commands.last, {'door': 'open'});
    home.data['door_open'] = true;
    home.notifyListeners();
    await tester.pump();
    await tester.tap(switches.at(3));
    expect(home.commands.last, {'door': 'close'});
    expect(find.text('Tự động: Bật'), findsNothing);
    await tester.tap(find.text('Tự động').last);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Về nhà')).dy,
        tester.getTopLeft(find.text('Đi ngủ')).dy);
    await tester.scrollUntilVisible(find.byType(Switch), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    expect(home.commands.last, {'porch_auto': false});
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });

  testWidgets('Scenes and device settings are available only in Automation',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = fixture();
    final previewKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        builder: (_, child) => RepaintBoundary(key: previewKey, child: child!),
        theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Inter',
            brightness: Brightness.dark,
            colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF2DD4BF),
                brightness: Brightness.dark)),
        home: SmartHomeScreen(controller: home)));
    expect(find.text('Cảm biến'), findsNothing);
    expect(find.text('Giàn phơi'), findsNothing);
    expect(find.byType(Switch), findsNWidgets(4));
    expect(find.text('Về nhà'), findsNothing);
    expect(find.text('Nhiệt độ'), findsOneWidget);
    expect(find.text('Độ ẩm'), findsOneWidget);
    await tester.tap(find.text('Tự động').last);
    await tester.pumpAndSettle();
    expect(find.text('Phát hiện mưa'), findsNothing);
    expect(find.text('Có vật gần dưới 16 cm'), findsNothing);
    expect(find.text('Tự động ngay trên thiết bị'), findsNothing);
    expect(find.text('QUY TẮC ĐANG HOẠT ĐỘNG'), findsNothing);
    expect(find.text('Thẻ RFID hợp lệ'), findsNothing);
    await tester.scrollUntilVisible(find.text('Chờ dữ liệu'), 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Chờ dữ liệu'), findsOneWidget);
    home.data['gas'] = 'DETECTED';
    home.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Cần kiểm tra'), findsOneWidget);
    home.data['gas'] = 'NORMAL';
    home.data['fire'] = 'NORMAL';
    home.stateReceived['gas'] = DateTime.now();
    home.stateReceived['fire'] = DateTime.now();
    home.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Bình thường'), findsOneWidget);
    await tester.runAsync(() async {
      final image = await (previewKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary)
          .toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/previews').create(recursive: true);
      await File('build/previews/automation.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });

    await tester.scrollUntilVisible(find.text('Về nhà'), -250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byTooltip('Chỉnh sửa Về nhà'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Chỉnh sửa Về nhà'));
    await tester.pumpAndSettle();
    expect(home.commands, isEmpty);
    expect(find.text('Lưu thiết lập'), findsOneWidget);
    expect(find.text('Hủy các hẹn giờ cũ'), findsNothing);
    expect(find.text('Giữ nguyên'), findsNothing);
    expect(find.text('Bật khi chạy'), findsNWidgets(2));
    expect(find.text('Tắt quạt sau (phút)'), findsNothing);
    void repaint(RenderObject object) {
      object.markNeedsPaint();
      object.visitChildren(repaint);
    }

    repaint(previewKey.currentContext!.findRenderObject()!);
    await tester.pump();
    await tester.runAsync(() async {
      final boundary = previewKey.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/previews/scene-editor.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
    await tester.tap(find.widgetWithText(SwitchListTile, 'Đèn phòng'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Quạt'));
    await tester.pumpAndSettle();
    expect(find.text('Tắt khi chạy'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Lưu thiết lập'));
    await tester.tap(find.text('Lưu thiết lập'));
    await tester.pumpAndSettle();
    expect(home.commands, isEmpty);
    expect(home.scenes['Về nhà'], {'light': 'off', 'fan': 'off'});
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  testWidgets('Scene editor saves independent light and fan on/off times',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = fixture();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: SceneEditor(home: home, name: 'Về nhà'))));
    Future<void> delay(String device, String direction, String minutes) async {
      final picker = find.byKey(ValueKey('$device-$direction-none'));
      await tester.ensureVisible(picker);
      await tester.pumpAndSettle();
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sau số phút').last);
      await tester.pumpAndSettle();
      final input = find.byKey(ValueKey('scene-$device-$direction-minutes'));
      await tester.ensureVisible(input);
      await tester.enterText(input, minutes);
      await tester.pumpAndSettle();
    }

    await delay('light', 'on', '10');
    await delay('light', 'off', '5');
    await delay('fan', 'on', '5');
    await delay('fan', 'off', '30');
    await tester.ensureVisible(find.text('Lưu thiết lập'));
    await tester.tap(find.text('Lưu thiết lập'));
    await tester.pumpAndSettle();
    expect(find.text('Đèn phòng: hẹn tắt phải sau hẹn bật.'), findsOneWidget);
    expect(home.scenes['Về nhà']!.containsKey('light_on_timer_s'), false);
    final input = find.byKey(const ValueKey('scene-light-off-minutes'));
    await tester.ensureVisible(input);
    await tester.enterText(input, '20');
    await tester.ensureVisible(find.text('Lưu thiết lập'));
    await tester.tap(find.text('Lưu thiết lập'));
    await tester.pumpAndSettle();
    expect(home.scenes['Về nhà'], {
      'light': 'off',
      'fan': 'off',
      'light_on_timer_s': 600,
      'light_off_timer_s': 1200,
      'fan_on_timer_s': 300,
      'fan_off_timer_s': 1800
    });
    expect(home.commands, isEmpty);
    final restored = RecordingHome();
    await restored.restorePreferences();
    expect(restored.scenes['Về nhà'], home.scenes['Về nhà']);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
    restored.dispose();
  });
  test(
      'First alarm is recorded, notification preference leaves sensor state intact',
      () {
    final home = fixture();
    home.ingest('esp32/mqsensor/data', {
      'device': home.device,
      'gas': 'DETECTED',
      'mq_ao': 1700,
      'threshold': 1500
    });
    expect(home.events.single.category, 'Cảnh báo');
    home.setAlerts(false);
    home.ingest('esp32/mqsensor/data', {
      'device': home.device,
      'gas': 'NORMAL',
      'mq_ao': 700,
      'threshold': 1500
    });
    expect(home.events.length, 1);
    expect(home.data['gas'], 'NORMAL');
    home.dispose();
  });
  test('Notification history and preferences persist', () async {
    final home = fixture();
    home.ingest('esp32/door/event', {'device': home.device, 'event': 'denied'});
    expect(home.events.single.title, 'Thẻ lạ bị từ chối');
    home.markAllRead();
    home.setTheme(ThemeMode.light);
    home.setAlerts(false);
    await home.savePreferences();
    final restored = SmartHome(start: false);
    await restored.restorePreferences();
    expect(restored.events.single.read, isTrue);
    expect(restored.themeMode, ThemeMode.light);
    expect(restored.alertsEnabled, isFalse);
    home.dispose();
    restored.dispose();
  });
  for (final kind in ['light', 'fan']) {
    testWidgets('$kind uses independent one-shot on and off timers',
        (tester) async {
      final home = fixture();
      home.ingest('esp32/device/state', {
        'device': home.device,
        '${kind}_timer_version': 1,
        '${kind}_on_remaining_s': 600,
        '${kind}_off_remaining_s': 1200,
      });
      await tester.pumpWidget(
          MaterialApp(home: HomeDetailPage(home: home, kind: kind)));
      await tester.pumpAndSettle();
      expect(find.text('Lịch hằng ngày'), findsNothing);
      expect(find.byType(FilterChip), findsNothing);
      expect(find.text('Hẹn bật'), findsOneWidget);
      expect(find.text('Hẹn tắt'), findsOneWidget);
      await tester.ensureVisible(find.text('Chọn giờ').first);
      await tester.tap(find.text('Chọn giờ').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
          home.commands.last['${kind}_on_timer_s'], inInclusiveRange(1, 86400));
      for (var index = 0; index < 2; index++) {
        final button = find.text('Tùy chỉnh số phút').at(index);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '15');
        await tester.tap(find.text('Lưu'));
        await tester.pumpAndSettle();
        expect(home.commands.last,
            {index == 0 ? '${kind}_on_timer_s' : '${kind}_off_timer_s': 900});
      }
      final cancel = find.byTooltip('Hủy hẹn bật');
      await Scrollable.ensureVisible(tester.element(cancel), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(cancel);
      await tester.pump();
      expect(home.commands.last, {'${kind}_on_timer_s': 0});
      home.connected = false;
      home.notifyListeners();
      await tester.pumpAndSettle();
      for (final button
          in tester.widgetList<OutlinedButton>(find.byType(OutlinedButton))) {
        expect(button.onPressed, isNull);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      home.dispose();
    });
  }
  testWidgets('Door sends open close hold and persisted auto-close settings',
      (tester) async {
    final home = fixture();
    await tester.pumpWidget(
        MaterialApp(home: HomeDetailPage(home: home, kind: 'door')));
    await tester.pumpAndSettle();
    expect(find.textContaining('chưa có cảm biến'), findsOneWidget);
    await tester.tap(find.text('Mở cửa'));
    expect(home.commands.last, {'door': 'open'});
    home.ingest(
        'esp32/device/state', {'device': home.device, 'door_open': true});
    await tester.pump();
    await tester.tap(find.text('Đóng cửa'));
    expect(home.commands.last, {'door': 'close'});
    await tester.ensureVisible(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    expect(home.commands.last, {'door_hold': true});
    await tester.ensureVisible(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).at(1));
    expect(home.commands.last, {'door_auto_close': false});
    await tester.ensureVisible(find.text('10 giây'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 giây'));
    expect(home.commands.last, {'door_close_s': 10});
    await tester.tap(find.text('Tùy chỉnh'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '0');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập từ 1 đến 300 giây'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '12');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(home.commands.last, {'door_close_s': 12});
    home.connected = false;
    home.notifyListeners();
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch).first).onChanged, isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });

  testWidgets('RFID enrollment rename and deletion are explicit commands',
      (tester) async {
    final home = fixture();
    await tester.pumpWidget(
        MaterialApp(home: HomeDetailPage(home: home, kind: 'door')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Thêm thẻ'), 200);
    await Scrollable.ensureVisible(tester.element(find.text('Thêm thẻ')),
        alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm thẻ'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Mẹ');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(home.commands.last, {'rfid_enroll': true, 'rfid_name': 'Mẹ'});
    await tester.tap(find.byTooltip('Quản lý Tuấn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đổi tên'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Tuấn mới');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(home.commands.last,
        {'rfid_rename': 'AABBCCDD', 'rfid_name': 'Tuấn mới'});
    await tester.tap(find.byTooltip('Quản lý Tuấn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa thẻ'));
    await tester.pumpAndSettle();
    expect(home.commands.last.containsKey('rfid_delete'), isFalse);
    await tester.tap(find.text('Xóa'));
    await tester.pumpAndSettle();
    expect(home.commands.last, {'rfid_delete': 'AABBCCDD'});
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });

  test('Door history identifies source and deduplicates repeated events',
      () async {
    final home = fixture();
    final event = {
      'device': home.device,
      'event_id': 'boot1_1',
      'event': 'opened',
      'source': 'rfid',
      'name': 'Tuấn'
    };
    home.ingest('esp32/door/event', event);
    home.ingest('esp32/door/event', event);
    expect(home.events.length, 1);
    expect(home.events.single.title, 'Cửa đã mở · Tuấn · Thẻ RFID');
    await home.savePreferences();
    final restored = SmartHome(start: false);
    await restored.restorePreferences();
    expect(restored.events.single.id, 'boot1_1');
    home.dispose();
    restored.dispose();
  });
  test('RFID security alarm stays distinct from fire emergency', () {
    final home = fixture();
    home.ingest('esp32/door/event', {
      'device': home.device,
      'event_id': 'alarm1',
      'event': 'security_alarm',
      'source': 'rfid'
    });
    expect(home.events.first.category, 'Cảnh báo');
    expect(home.fireEmergency, isFalse);
    home.ingest(
        'esp32/flamesensor/data', {'device': home.device, 'fire': 'DETECTED'});
    home.ingest('esp32/door/event', {
      'device': home.device,
      'event_id': 'alarm2',
      'event': 'security_cleared',
      'source': 'app'
    });
    expect(home.fireEmergency, isTrue);
    home.dispose();
  });

  testWidgets('Door alarm stop command does not mute gas or fire',
      (tester) async {
    final home = fixture();
    home.ingest('esp32/device/state', {
      'device': home.device,
      'door_alarm_version': 1,
      'door_alarm': true,
      'door_denied_count': 3
    });
    await tester.pumpWidget(
        MaterialApp(home: HomeDetailPage(home: home, kind: 'door')));
    await tester.pumpAndSettle();
    final stop = find.text('Tắt cảnh báo cửa');
    await tester.scrollUntilVisible(stop, 200);
    await Scrollable.ensureVisible(tester.element(stop), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(stop);
    expect(home.commands.last, {'door_alarm_clear': true});
    expect(home.commands.last.containsKey('buzzer_mute_s'), isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  testWidgets('Detail pages fit phone width and emit hardware commands',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = fixture();
    for (final kind in ['fan', 'light', 'door', 'settings', 'notifications']) {
      final key = GlobalKey();
      await tester.pumpWidget(MaterialApp(
          home: RepaintBoundary(
              key: key, child: HomeDetailPage(home: home, kind: kind))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: kind);
      if (kind == 'fan') {
        expect(find.text('Tự động theo nhiệt độ'), findsNothing);
        expect(find.text('Chế độ ngủ'), findsNothing);
        await tester.tap(find.text('Nhẹ'));
        await tester.pump();
        expect(home.commands.last, {'fan': 'on', 'fan_speed': 215});
        await tester.tap(find.text('Vừa'));
        await tester.pump();
        expect(home.commands.last, {'fan': 'on', 'fan_speed': 235});
        await tester.tap(find.text('Mạnh'));
        await tester.pump();
        expect(home.commands.last, {'fan': 'on', 'fan_speed': 255});
      }
      if (kind == 'door') {
        expect(find.textContaining('Face ID'), findsNothing);
        await tester.tap(find.text('Mở cửa'));
        await tester.pump();
        expect(home.commands.last, {'door': 'open'});
      }
      if (kind == 'settings') {
        home.connected = false;
        home.notifyListeners();
        await tester.pumpAndSettle();
        final sliders = tester.widgetList<Slider>(find.byType(Slider));
        expect(sliders.every((s) => s.onChanged == null), isTrue);
        home.connected = true;
        home.notifyListeners();
        await tester.pumpAndSettle();
      }
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final img = await boundary.toImage(pixelRatio: 1);
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/previews').create(recursive: true);
        await File('build/previews/$kind.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        img.dispose();
      });
    }
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
}
