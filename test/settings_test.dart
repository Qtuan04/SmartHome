import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/features/settings/home_settings_panel.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
      'Settings separate local and Telegram preferences and persist them',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = SmartHome(start: false, useBridge: false);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: HomeSettingsPanel(home: home, open: (_) {}))))));
    await tester.pumpAndSettle();
    final telegram = find.widgetWithText(ListTile, 'Cảnh báo qua Telegram');
    await tester.ensureVisible(telegram);
    await tester
        .tap(find.descendant(of: telegram, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(home.telegramEnabled, isFalse);
    expect(home.alertsEnabled, isTrue);
    final restored = SmartHome(start: false, useBridge: false);
    await restored.restorePreferences();
    expect(restored.telegramEnabled, isFalse);
    expect(restored.alertsEnabled, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
    restored.dispose();
  });

  testWidgets('Contact support opens and closes the hotline dialog', (
    tester,
  ) async {
    final home = SmartHome(start: false, useBridge: false);
    addTearDown(home.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: HomeSettingsPanel(home: home, open: (_) {})))));
    await tester.pumpAndSettle();
    final support = find.widgetWithText(ListTile, 'Liên hệ trợ giúp');
    await tester.ensureVisible(support);
    await tester.tap(support);
    await tester.pumpAndSettle();
    final hotline = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('0336666868'),
    );
    expect(hotline, findsOneWidget);
    await tester.tap(find.text('Đóng'));
    await tester.pumpAndSettle();
    expect(hotline, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
