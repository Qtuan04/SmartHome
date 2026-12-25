import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/features/home/smart_home_screen.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('MQTT uses firmware alarm strings and rejects other devices', () {
    final home = SmartHome(start: false);
    home.connected = true;
    home.ingest('esp32/mqsensor/data', {
      'device': 'esp32_smarthome_123',
      'gas': 'NORMAL',
      'mq_ao': 820,
      'threshold': 1500
    });
    expect(home.online, isTrue);
    expect(home.data['gas'], 'NORMAL');
    home.ingest('esp32/flamesensor/data', {
      'device': 'esp32_smarthome_123',
      'fire': 'DETECTED',
      'flame_d0': 0,
      'flame_a0': 500
    });
    expect(home.data['fire'], 'DETECTED');
    home.ingest('esp32/device/state',
        {'device': 'esp32_smarthome_other', 'light': 'ON'});
    expect(home.data.containsKey('light'), isFalse);
    home.ingest('esp32/device/state', {
      'device': 'esp32_smarthome_123',
      'light': 'OFF',
      'rack_retracted': true
    });
    expect(home.enabled('light'), isFalse);
    expect(home.enabled('rack_retracted'), isTrue);
    home.dispose();
  });
  test('Offline commands fail without changing device state', () {
    final home = SmartHome(start: false);
    expect(home.command({'light': 'on'}), isFalse);
    expect(home.data.containsKey('light'), isFalse);
    home.dispose();
  });
  testWidgets('Four tabs render at phone width without Face ID',
      (tester) async {
    tester.view.resetPhysicalSize();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = SmartHome(start: false);
    await tester
        .pumpWidget(MaterialApp(home: SmartHomeScreen(controller: home)));
    expect(find.text('Smart Home'), findsOneWidget);
    expect(find.text('● Ngoại tuyến'), findsOneWidget);
    for (final label in ['Tự động', 'Hoạt động', 'Cài đặt']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Kết nối hệ thống'), findsOneWidget);
    expect(find.text('Đăng xuất'), findsNothing);
    expect(find.text('Đổi mật khẩu'), findsNothing);
    expect(find.text('Quản lý thành viên'), findsNothing);
    expect(find.text('Face ID'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
}
