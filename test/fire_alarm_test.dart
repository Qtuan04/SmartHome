import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/features/security/fire_alarm_screen.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:iot_controller/features/home/smart_home_screen.dart';

class AlarmHome extends SmartHome {
  final List<Map<String, dynamic>> commands = [];
  AlarmHome() : super(start: false);
  @override
  bool command(Map<String, dynamic> values) {
    commands.add(values);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  AlarmHome fixture() {
    final home = AlarmHome()..connected = true;
    home.ingest('esp32/device/state', {
      'device': 'esp32_smarthome_alarm',
      'controls_version': 2,
      'alarm_controls_version': 1,
      'buzzer_muted': false
    });
    return home;
  }

  test(
      'Fire remains latched offline and ignores disabled notifications and other devices',
      () {
    final home = fixture()..alertsEnabled = false;
    home.ingest(
        'esp32/flamesensor/data', {'device': home.device, 'fire': 'DETECTED'});
    expect(home.fireEmergency, isTrue);
    home.connected = false;
    expect(home.fireEmergency, isTrue);
    home.ingest('esp32/flamesensor/data',
        {'device': 'esp32_smarthome_other', 'fire': 'NORMAL'});
    expect(home.fireEmergency, isTrue);
    home.ingest(
        'esp32/device/state', {'device': home.device, 'fire': 'NORMAL'});
    expect(home.fireEmergency, isFalse);
    home.dispose();
  });
  testWidgets('Call opens only tel:114 on tap and mute sends hardware command',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = fixture();
    Uri? launched;
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        home: RepaintBoundary(
            key: key,
            child: FireAlarmScreen(
                home: home,
                dialer: (uri) async {
                  launched = uri;
                  return true;
                }))));
    await tester.pumpAndSettle();
    expect(launched, isNull);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Gọi 114'));
    await tester.pumpAndSettle();
    expect(launched.toString(), 'tel:114');
    await tester.tap(find.text('Yêu cầu tắt còi'));
    expect(home.commands.single, {'buzzer_mute_s': 60});
    await tester.runAsync(() async {
      final img = await (key.currentContext!.findRenderObject()
              as RenderRepaintBoundary)
          .toImage();
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/previews').create(recursive: true);
      await File('build/previews/fire.png')
          .writeAsBytes(bytes!.buffer.asUint8List());
      img.dispose();
    });
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  testWidgets('Fire covers pushed detail pages and clears only on normal',
      (tester) async {
    final home = fixture();
    await tester
        .pumpWidget(MaterialApp(home: SmartHomeScreen(controller: home)));
    await tester.longPress(find.text('Quạt').first);
    await tester.pumpAndSettle();
    home.ingest(
        'esp32/flamesensor/data', {'device': home.device, 'fire': 'DETECTED'});
    await tester.pumpAndSettle();
    expect(find.text('Phát hiện lửa'), findsOneWidget);
    home.connected = false;
    home.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.textContaining('Mất kết nối. Chưa xác nhận'), findsOneWidget);
    home.ingest(
        'esp32/flamesensor/data', {'device': home.device, 'fire': 'NORMAL'});
    await tester.pumpAndSettle();
    expect(find.text('Phát hiện lửa'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  testWidgets(
      'Failed dialer gives fallback, mute requires fresh firmware state',
      (tester) async {
    final home = fixture();
    home.data.remove('alarm_controls_version');
    await tester.pumpWidget(MaterialApp(
        home: FireAlarmScreen(home: home, dialer: (_) async => false)));
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNull);
    await tester.tap(find.text('Gọi 114'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Không mở được trình gọi điện'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
}
