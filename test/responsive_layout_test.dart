import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:iot_controller/features/home/smart_home_screen.dart';
import 'activity_group_history_test.dart' as history_fixtures show fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('assets/fonts/Inter.ttf')))
        .load();
    await (FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
        .load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
      'Desktop dashboard uses sidebar and four cards, all tabs fit and render',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = SmartHome(start: false)..connected = true;
    home.ingest('esp32/device/state', {
      'device': 'esp32_smarthome_layout',
      'light': 'ON',
      'fan': 'OFF',
      'porch_light': 'OFF',
      'porch_auto': true,
      'door_open': false,
      'door_ready': true,
      'manual_controls_version': 1,
      'gas': 'NORMAL',
      'fire': 'NORMAL'
    });
    home.ingest('esp32/dht22/data', {
      'device': home.device,
      'status': 'OK',
      'temp_c': 29.4,
      'hum_pct': 76.4
    });
    home.bridgeReachable = true;
    home.bridgeStatus = {
      'mqtt_connected': true,
      'queued': 0,
      'telegram_configured': true
    };
    final day = DateUtils.dateOnly(DateTime.now());
    final cache = <String, dynamic>{};
    for (final group in ['devices', 'safety', 'access']) {
      final data = history_fixtures.fixture(group, day, false);
      if (group == 'devices') {
        ((data['series'] as List)[2] as Map)['on_seconds'] = 0;
      }
      cache['${home.device}/$group/${day.toIso8601String()}/false'] = data;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('home_activity_cache', jsonEncode(cache));
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        home: RepaintBoundary(
            key: key, child: SmartHomeScreen(controller: home))));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const ValueKey('desktop-nav-0')), findsOneWidget);
    final first = tester.getTopLeft(find.text('Đèn phòng'));
    for (final label in ['Quạt', 'Đèn sân', 'Cửa chính']) {
      expect((tester.getTopLeft(find.text(label)).dy - first.dy).abs(),
          lessThan(2));
    }
    expect(first.dx, greaterThan(232));
    Future<void> capture(String name) async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      void repaint(RenderObject object) {
        object.markNeedsPaint();
        object.visitChildren(repaint);
      }

      repaint(boundary);
      await tester.pump();
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/previews').create(recursive: true);
        await File('build/previews/web-$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    await capture('home');
    for (final (index, name) in [
      (1, 'automation'),
      (2, 'activity'),
      (3, 'settings')
    ]) {
      await tester.tap(find.byKey(ValueKey('desktop-nav-$index')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: name);
      await capture(name);
      if (index == 2) {
        for (final group in ['Thiết bị', 'An toàn', 'Ra vào']) {
          await tester.tap(find.widgetWithText(ChoiceChip, group));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull,
              reason: 'desktop activity $group');
          if (group == 'An toàn') {
            expect(find.byType(LineChart), findsOneWidget);
            await tester.tap(find.widgetWithText(ChoiceChip, 'Cảnh báo'));
            await tester.pumpAndSettle();
          }
          expect(find.byType(BarChart), findsOneWidget);
          final chart = tester.widget<BarChart>(find.byType(BarChart));
          expect(chart.data.barGroups.length, 24);
          expect(chart.data.barGroups[1].barRods, isEmpty,
              reason: 'Missing bucket must stay empty');
          expect(
              tester.getTopLeft(find.text('23h').last).dx -
                  tester.getTopLeft(find.text('0h').last).dx,
              greaterThan(500),
              reason: 'Time axis must span the full day');
          if (group == 'Thiết bị') {
            expect(chart.data.barGroups[2].barRods.single.toY, 0);
          }
          await capture('activity-${{
            'Thiết bị': 'devices',
            'An toàn': 'safety',
            'Ra vào': 'access'
          }[group]}');
        }
      }
    }
    home.setTheme(ThemeMode.light);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop-nav-0')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await capture('home-light');
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  testWidgets(
      'Navigation adapts between mobile, tablet and desktop without overflow',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = SmartHome(start: false);
    for (final width in [390.0, 700.0, 900.0, 1280.0, 1920.0]) {
      tester.view.physicalSize = Size(width, 820);
      await tester
          .pumpWidget(MaterialApp(home: SmartHomeScreen(controller: home)));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar),
          width < 840 ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull, reason: 'width=$width');
    }
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
}
