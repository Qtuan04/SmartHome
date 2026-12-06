import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:iot_controller/features/activity/activity_panel.dart';
import 'package:iot_controller/features/activity/models/activity_history.dart';
import 'package:iot_controller/features/activity/models/climate_history.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('Fresh cloud history does not show a false collector warning',
      (tester) async {
    final home = SmartHome(start: false)
      ..device = 'esp32_smarthome_saved'
      ..bridgeChecked = true
      ..historyStoredAt = DateTime.now();
    home.bridgeStatus = {
      'mqtt_connected': false
    }; // An old probe must not override fresh cloud evidence.
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: ActivityPanel(
                    home: home,
                    historyLoader: (_, start, end) async =>
                        const ClimateHistoryResult([]))))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa xác nhận được dữ liệu mới'), findsNothing);
    home.historyStoredAt = DateTime.now().subtract(const Duration(minutes: 2));
    home.notifyListeners();
    await tester.pumpAndSettle();
    expect(
        find.textContaining('Chưa xác nhận được dữ liệu mới'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  testWidgets(
      'Current day reloads automatically and retries after bridge recovery',
      (tester) async {
    final home = SmartHome(start: false)..device = 'esp32_smarthome_saved';
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: ActivityPanel(
                    home: home,
                    historyLoader: (_, start, end) async {
                      calls++;
                      return const ClimateHistoryResult([]);
                    })))));
    await tester.pumpAndSettle();
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(calls, 2);
    home.bridgeReachable = true;
    home.notifyListeners();
    await tester.pumpAndSettle();
    expect(calls, 3);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  test(
      'Restart restores identity, history period and samples without live telemetry',
      () async {
    final original = SmartHome(start: false)..device = 'esp32_smarthome_saved';
    final yesterday =
        DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 1));
    final sample = ClimateHour.reading(original.device!, yesterday, 28, 70);
    original.climateHistory[sample.key] = sample;
    original.setActivityPeriod(yesterday, true);
    original.setActivityGroup('safety');
    await original.savePreferences();
    original.dispose();
    final restored = SmartHome(start: false);
    await restored.restorePreferences();
    expect(restored.device, 'esp32_smarthome_saved');
    expect(restored.online, isFalse);
    expect(restored.activityDate, yesterday);
    expect(restored.activityMonthly, isTrue);
    expect(restored.activityGroup, 'safety');
    expect(restored.climateHistory[sample.key]?.count, 1);
    restored.dispose();
  });
  test('Older installations recover identity from saved history cache',
      () async {
    SharedPreferences.setMockInitialValues({
      'home_activity_cache': jsonEncode({
        'esp32_smarthome_cached/devices/2026-11-18T00:00:00.000/false': {},
      })
    });
    final home = SmartHome(start: false);
    await home.restorePreferences();
    expect(home.device, 'esp32_smarthome_cached');
    home.dispose();
  });
  testWidgets('Reopened activity loads stored day even while ESP32 is offline',
      (tester) async {
    final yesterday =
        DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 1));
    SharedPreferences.setMockInitialValues({
      'home_device': 'esp32_smarthome_saved',
      'home_activity_date': yesterday.toIso8601String(),
      'home_activity_group': 'devices',
    });
    final home = SmartHome(start: false);
    await home.restorePreferences();
    String? loadedDevice, loadedGroup;
    DateTime? loadedDate;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: ActivityPanel(
                    home: home,
                    historyLoader: (device, start, end) async =>
                        const ClimateHistoryResult([]),
                    activityLoader: (device, group, start, end, monthly) async {
                      loadedDevice = device;
                      loadedGroup = group;
                      loadedDate = start;
                      return ActivityHistoryData([], [], {}, 0, false);
                    })))));
    await tester.pumpAndSettle();
    expect(loadedDevice, 'esp32_smarthome_saved');
    expect(loadedGroup, 'devices');
    expect(loadedDate, yesterday);
    expect(home.online, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
}
