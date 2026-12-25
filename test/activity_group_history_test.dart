import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/features/activity/models/activity_history.dart';
import 'package:iot_controller/features/activity/activity_group_history.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';

Map<String, dynamic> fixture(String group, DateTime start, bool monthly) {
  final entities = group == 'devices'
      ? ['light', 'fan', 'porch_light']
      : group == 'safety'
      ? ['gas', 'fire']
      : ['door'];
  return {
    'summary': [
      for (final entity in entities)
        {
          'entity': entity,
          'observed': true,
          'on_seconds': entity == 'fan' ? 3600 : 150,
          'on_count': 2,
          'off_count': 1,
          'alerts': entity == 'fire' ? 2 : 1,
          'avg_value': entity == 'fire' ? 1800 : 900,
          'opened': 3,
          'rfid_opened': 2,
          'app_opened': 1,
          'denied': 3,
          'security_alarms': 1,
        },
    ],
    'series': [
      for (final entity in entities)
        for (var i = 0; i < 3; i++)
          {
            'entity': entity,
            'at': start
                .add(Duration(hours: monthly ? i * 24 : i))
                .toUtc()
                .toIso8601String(),
            'observed': i != 1,
            'on_seconds': entity == 'fan'
                ? 1800
                : i == 0
                ? 120
                : 30,
            'on_count': i == 0 ? 2 : 0,
            'off_count': i == 2 ? 1 : 0,
            'avg_value': i == 0 ? 1000 : 1800,
            'alerts': i == 0 ? 1 : 0,
            'opened': i == 0 ? 2 : 1,
            'denied': i == 0 ? 3 : 0,
            'security_alarms': i == 0 ? 1 : 0,
          },
    ],
    'events': [
      {
        'id': '1',
        'entity': entities.first,
        'action': group == 'devices'
            ? 'on'
            : group == 'safety'
            ? 'detected'
            : 'opened',
        'at': start.add(const Duration(minutes: 10)).toUtc().toIso8601String(),
        'details': {'name': 'Tuấn', 'source': 'rfid'},
      },
    ],
    'event_count': 1,
    'has_more_events': false,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));
  SmartHome home() => SmartHome(start: false)
    ..connected = true
    ..device = 'esp32_smarthome_history';

  testWidgets(
    'Gas readings remain visible without alerts and refresh on alarm',
    (tester) async {
      final controller = home()..data['gas'] = 'NORMAL';
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ActivityGroupHistory(
                home: controller,
                group: 'safety',
                loader: (_, group, start, end, monthly) async {
                  calls++;
                  return ActivityHistoryData.fromJson({
                    'summary': [
                      {
                        'entity': 'gas',
                        'observed': true,
                        'samples': 12,
                        'alerts': 0,
                        'avg_value': 0,
                      },
                    ],
                    'series': [
                      {
                        'entity': 'gas',
                        'observed': true,
                        'at': start.toUtc().toIso8601String(),
                        'avg_value': 0,
                        'alerts': 0,
                      },
                    ],
                    'events': [],
                  });
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LineChart), findsOneWidget);
      expect(find.textContaining('Đã lưu 12 mẫu cảm biến'), findsOneWidget);
      expect(
        find.text('Chưa có dữ liệu đã lưu trong khoảng này.'),
        findsNothing,
      );
      final before = calls;
      controller.data['gas'] = 'DETECTED';
      controller.notifyListeners();
      await tester.pumpAndSettle();
      expect(calls, before + 1);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'Device total matches fractional chart minutes and log follows selection',
    (tester) async {
      final controller = home();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ActivityGroupHistory(
                home: controller,
                group: 'devices',
                loader: (_, group, start, end, monthly) async {
                  final data = fixture(group, start, monthly);
                  (data['events'] as List).add({
                    'id': 'fan1',
                    'entity': 'fan',
                    'action': 'off',
                    'at': start.toUtc().toIso8601String(),
                  });
                  return ActivityHistoryData.fromJson(data);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 phút 30 giây'), findsOneWidget);
      var chart = tester.widget<BarChart>(find.byType(BarChart));
      final totalMinutes = chart.data.barGroups
          .expand((g) => g.barRods)
          .fold<double>(0, (sum, rod) => sum + rod.toY);
      expect(totalMinutes, 2.5);
      final group = chart.data.barGroups.firstWhere((g) => g.x == 2);
      final tooltip = chart.data.barTouchData.touchTooltipData.getTooltipItem(
        group,
        2,
        group.barRods.single,
        0,
      );
      expect(tooltip!.text, contains('30 giây'));
      expect(tooltip.text, isNot(contains('lượt')));
      expect(find.text('Đèn phòng: Bật'), findsOneWidget);
      expect(find.text('Quạt: Tắt'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Quạt'));
      await tester.pumpAndSettle();
      expect(find.text('1 giờ'), findsOneWidget);
      chart = tester.widget<BarChart>(find.byType(BarChart));
      expect(
        chart.data.barGroups
            .expand((g) => g.barRods)
            .fold<double>(0, (sum, rod) => sum + rod.toY),
        60,
      );
      expect(find.text('Đèn phòng: Bật'), findsNothing);
      expect(find.text('Quạt: Tắt'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Lượt bật'));
      await tester.pumpAndSettle();
      chart = tester.widget<BarChart>(find.byType(BarChart));
      expect(
        chart.data.barGroups
            .expand((g) => g.barRods)
            .fold<double>(0, (sum, rod) => sum + rod.toY),
        2,
      );
      expect(find.text('Lần bật ghi nhận'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('Short device runs use seconds on chart and summary', (
    tester,
  ) async {
    final controller = home();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ActivityGroupHistory(
              home: controller,
              group: 'devices',
              loader: (_, group, start, end, monthly) async =>
                  ActivityHistoryData.fromJson({
                    'summary': [
                      {
                        'entity': 'light',
                        'observed': true,
                        'on_seconds': 45,
                        'on_count': 1,
                        'off_count': 1,
                      },
                    ],
                    'series': [
                      {
                        'entity': 'light',
                        'at': start.toUtc().toIso8601String(),
                        'observed': true,
                        'on_seconds': 45,
                        'on_count': 1,
                        'off_count': 1,
                      },
                    ],
                  }),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('45 giây'), findsOneWidget);
    expect(find.text('Thời gian bật ghi nhận · giây'), findsOneWidget);
    expect(
      tester
          .widget<BarChart>(find.byType(BarChart))
          .data
          .barGroups
          .first
          .barRods
          .single
          .toY,
      45,
    );
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  test(
    'Unknown buckets stay unknown and door events identify their source',
    () {
      final result = ActivityHistoryData.fromJson(
        fixture('access', DateTime(2026, 11, 18), false),
      );
      expect(result.series[1].metric('opened'), isNull);
      expect(result.series[2].metric('denied'), 0);
      expect(result.events.single.title, 'Lệnh mở cửa · Tuấn · RFID');
      expect(result.metric('door', 'opened'), 3);
      expect(result.metric('other', 'opened'), isNull);
    },
  );

  for (final group in ['devices', 'safety', 'access']) {
    testWidgets('$group history fits phone and loads selected day/month', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = home();
      final calls = <(DateTime, DateTime, bool)>[];
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Inter',
            brightness: Brightness.dark,
            colorSchemeSeed: const Color(0xFF2DD4BF),
          ),
          home: Scaffold(
            body: RepaintBoundary(
              key: key,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ActivityGroupHistory(
                  home: controller,
                  group: group,
                  loader: (device, selected, start, end, month) async {
                    expect(device, 'esp32_smarthome_history');
                    expect(selected, group);
                    calls.add((start, end, month));
                    return ActivityHistoryData.fromJson(
                      fixture(group, start, month),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls.length, 1);
      expect(calls.first.$2.difference(calls.first.$1).inHours, 24);
      if (group == 'devices') {
        expect(find.text('2 phút 30 giây'), findsOneWidget);
        await tester.tap(find.text('Quạt'));
        await tester.pumpAndSettle();
        expect(find.text('1 giờ'), findsOneWidget);
      } else if (group == 'safety') {
        await tester.tap(find.text('Lửa'));
        await tester.pumpAndSettle();
        expect(find.text('1800.0'), findsOneWidget);
        await tester.tap(find.text('Cảnh báo'));
        await tester.pumpAndSettle();
        expect(find.text('Lượt cảnh báo ghi nhận'), findsOneWidget);
      } else {
        expect(find.text('Mở bằng RFID: 2 · Mở bằng app: 1'), findsOneWidget);
        await tester.tap(find.widgetWithText(ChoiceChip, 'Thẻ lạ'));
        await tester.pumpAndSettle();
        expect(find.text('Lượt quẹt thẻ lạ'), findsOneWidget);
      }
      await capture(tester, key, 'activity_$group');
      await Scrollable.ensureVisible(
        tester.element(find.text('Tháng')),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.text('Tháng'));
      await tester.pumpAndSettle();
      expect(calls.last.$3, true);
      expect(calls.last.$1.day, 1);
      expect(calls.last.$2.day, 1);
      final monthStart = calls.last.$1;
      await Scrollable.ensureVisible(
        tester.element(find.byTooltip('Hoạt động trước')),
        alignment: 0.5,
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Hoạt động trước'));
      await tester.pumpAndSettle();
      expect(calls.last.$1.isBefore(monthStart), true);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    });
  }

  testWidgets('SQL setup errors leave local logs scoped to the selected date', (
    tester,
  ) async {
    final controller = home();
    controller.events.add(
      HomeEvent('Nhật ký cũ trên máy', 'An ninh', group: 'access'),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ActivityGroupHistory(
              home: controller,
              group: 'access',
              loader: (_, __, ___, ____, _____) =>
                  Future.error(StateError('RPC is not installed')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('SUPABASE_ALL_IN_ONE.sql'), findsOneWidget);
    expect(find.text('Nhật ký cũ trên máy'), findsOneWidget);
    await Scrollable.ensureVisible(
      tester.element(find.byTooltip('Hoạt động trước')),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Hoạt động trước'));
    await tester.pumpAndSettle();
    expect(find.text('Nhật ký cũ trên máy'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('Late history cannot overwrite a newer selected period', (
    tester,
  ) async {
    final controller = home();
    final first = Completer<ActivityHistoryData>();
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ActivityGroupHistory(
              home: controller,
              group: 'devices',
              loader: (_, __, start, end, month) {
                calls++;
                return calls == 1
                    ? first.future
                    : Future.value(
                        ActivityHistoryData.fromJson(
                          fixture('devices', start, month),
                        ),
                      );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await Scrollable.ensureVisible(
      tester.element(find.text('Tháng')),
      alignment: 0.5,
    );
    await tester.pump();
    await tester.tap(find.text('Tháng'));
    await tester.pumpAndSettle();
    final old = fixture('devices', DateTime.now(), false);
    (old['summary'] as List).first['on_seconds'] = 999999;
    first.complete(ActivityHistoryData.fromJson(old));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('2 phút 30 giây'), findsOneWidget);
    expect(find.textContaining('277 giờ'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('Cached history remains visible when server is unavailable', (
    tester,
  ) async {
    final now = DateUtils.dateOnly(DateTime.now());
    final controller = home();
    final key = '${controller.device}/devices/${now.toIso8601String()}/false';
    final prefs = await SharedPreferences.getInstance();
    // JSON cache uses the same stable RPC response format as the server.
    await prefs.setString(
      'home_activity_cache',
      await encodeCache(key, fixture('devices', now, false)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ActivityGroupHistory(
              home: controller,
              group: 'devices',
              loader: (_, __, ___, ____, _____) =>
                  Future.error(StateError('offline')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2 phút 30 giây'), findsOneWidget);
    expect(find.textContaining('Đang xem bản lưu'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

Future<String> encodeCache(String key, Map<String, dynamic> value) async {
  // Kept separate from the widget to exercise persistent response decoding.
  return jsonEncode({key: value});
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  void repaint(RenderObject node) {
    node.visitChildren(repaint);
    node.markNeedsPaint();
  }

  repaint(boundary);
  await tester.pump();
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/previews').create(recursive: true);
    await File(
      'build/previews/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
