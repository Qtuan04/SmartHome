import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:iot_controller/core/services/scene_schedule.dart';

class SceneHome extends SmartHome {
  Map<String, dynamic>? sent;
  SceneHome() : super(start: false, useBridge: false);
  @override
  bool command(Map<String, dynamic> values) {
    sent = values;
    requests['app_scene_test'] = values.keys.toList();
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Clock schedules resolve at Run time and cross midnight correctly', () {
    final scene = {
      'light': 'on',
      'light_on_at_minute': 18 * 60,
      'light_off_at_minute': 19 * 60
    };
    expect(sceneCommand(scene, DateTime(2026, 11, 22, 17)),
        {'light': 'off', 'light_on_timer_s': 3600, 'light_off_timer_s': 7200});
    expect(
        sceneCommand(scene, DateTime(2026, 11, 22, 17, 30))['light_on_timer_s'],
        1800);
    final night = sceneCommand({
      'fan': 'off',
      'fan_on_at_minute': 23 * 60,
      'fan_off_at_minute': 6 * 60
    }, DateTime(2026, 11, 22, 22));
    expect(night['fan_on_timer_s'], 3600);
    expect(night['fan_off_timer_s'], 8 * 3600);
    expect(
        () => sceneCommand(
            {'fan_on_timer_s': 600, 'fan_off_timer_s': 300}, DateTime.now()),
        throwsFormatException);
    expect(() => sceneCommand({'light_on_timer_s': -1}, DateTime.now()),
        throwsFormatException);
    expect(
        sceneCommand(
            {'light_on_timer_s': 600}, DateTime.now())['light_off_timer_s'],
        0);
  });
  test('Scene waits for its own acknowledgement; offline never publishes',
      () async {
    final home = SceneHome();
    await home.runScene('Về nhà');
    expect(home.sent, isNull);
    home.connected = true;
    home.lastSeen = DateTime.now();
    home.received['esp32/device/state'] = DateTime.now();
    home.data['manual_controls_version'] = 1;
    final running = home.runScene('Về nhà');
    expect(home.sent, {'light': 'on', 'fan': 'on', 'fan_speed': 235});
    expect(home.sceneResults['Về nhà'], 'Đang chờ ESP32');
    expect(home.sceneRuns, isEmpty);
    home.lastAcknowledgedRequestId = 'other';
    home.notifyListeners();
    expect(home.sceneRuns, isEmpty);
    home.lastAcknowledgedRequestId = 'app_scene_test';
    home.notifyListeners();
    await running;
    expect(home.sceneResults['Về nhà'], 'ESP32 đã xác nhận');
    expect(home.sceneRuns['Về nhà'], isNotNull);
    home.dispose();
  });
  test('Scene timers require firmware support before sending', () async {
    final home = SceneHome()
      ..connected = true
      ..lastSeen = DateTime.now();
    home.received['esp32/device/state'] = DateTime.now();
    home.data['manual_controls_version'] = 1;
    home.scenes['Đi ngủ'] = {
      'fan': 'on',
      'fan_speed': 215,
      'fan_off_timer_s': 600
    };
    await home.runScene('Đi ngủ');
    expect(home.sent, isNull);
    expect(home.sceneResults['Đi ngủ'], contains('firmware'));
    home.dispose();
  });
}
