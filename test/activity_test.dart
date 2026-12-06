import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/features/activity/activity_panel.dart';
import 'package:iot_controller/features/activity/models/climate_history.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';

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

  SmartHome fixture() {
    final home = SmartHome(start: false)..connected = true;
    home.ingest('esp32/dht22/data', {
      'device': 'esp32_smarthome_activity',
      'status': 'OK',
      'temp_c': 29.4,
      'hum_pct': 76.4
    });
    final now = DateTime.now();
    for (var hour = 0; hour < now.hour; hour++) {
      final sample = ClimateHour.reading(
          home.device!,
          DateTime(now.year, now.month, now.day, hour),
          26 + hour / 8,
          70 + hour / 4);
      home.climateHistory[sample.key] = sample;
    }
    home.events.addAll([
      HomeEvent('Đèn phòng: ON', 'Thiết bị'),
      HomeEvent('Khí gas: DETECTED', 'Cảnh báo'),
      HomeEvent('Cảnh báo: quẹt thẻ lạ 3 lần', 'Cảnh báo', group: 'access'),
    ]);
    return home;
  }

  test('Hourly gaps remain missing and real zero temperatures are preserved',
      () {
    final date = DateTime(2026, 11, 16);
    final samples = [
      ClimateHour.reading('a', DateTime(2026, 11, 16, 8), 0, 60),
      ClimateHour.reading('a', DateTime(2026, 11, 16, 10), 20, 80),
      ClimateHour.reading('b', DateTime(2026, 11, 16, 8), 99, 99),
    ];
    final points =
        climatePoints(samples, 'a', date, monthly: false, humidity: false);
    expect(points[8].value, 0);
    expect(points[9].value, isNull);
    expect(points[10].value, 20);
    expect(points.where((point) => point.value != null).length, 2);
  });

  test('Month uses weighted daily averages and correct leap month length', () {
    final morning = ClimateHour.reading('a', DateTime(2024, 2, 2, 8), 10, 40)
      ..add(10, 40);
    final evening = ClimateHour.reading('a', DateTime(2024, 2, 2, 20), 40, 100);
    final points = climatePoints([morning, evening], 'a', DateTime(2024, 2),
        monthly: true, humidity: false);
    expect(points.length, 29);
    expect(points[0].value, isNull);
    expect(points[1].value, 20);
    expect(points[1].samples, 3);
    final humidity = climatePoints([morning, evening], 'a', DateTime(2024, 2),
        monthly: true, humidity: true);
    expect(humidity[1].value, 60);
  });

  test('Climate cache persists per device and keeps the current average',
      () async {
    final home = fixture();
    home.ingest('esp32/dht22/data', {
      'device': home.device,
      'status': 'OK',
      'temp_c': 30.6,
      'hum_pct': 79.6
    });
    final currentHour =
        ClimateHour.reading(home.device!, DateTime.now(), 0, 0).key;
    expect(home.climateHistory[currentHour]!.temperature, closeTo(30, 0.001));
    await home.savePreferences();
    final restored = SmartHome(start: false);
    await restored.restorePreferences();
    expect(restored.climateHistory[currentHour]!.humidity, closeTo(78, 0.001));
    expect(restored.events.first.activityGroup, 'devices');
    home.dispose();
    restored.dispose();
  });

  testWidgets('Activity groups separate devices safety and RFID events',
      (tester) async {
    final home = fixture();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: ActivityPanel(home: home)))));
    await tester.pumpAndSettle();
    expect(find.text('Cảm biến nhiệt độ'), findsOneWidget);
    expect(find.text('Tất cả'), findsNothing);
    await tester.tap(find.text('Thiết bị'));
    await tester.pumpAndSettle();
    expect(find.text('Đèn phòng: ON'), findsOneWidget);
    expect(find.text('Khí gas: DETECTED'), findsNothing);
    await tester.tap(find.text('An toàn'));
    await tester.pumpAndSettle();
    expect(find.text('Khí gas: DETECTED'), findsOneWidget);
    expect(find.text('Cảnh báo: quẹt thẻ lạ 3 lần'), findsNothing);
    await tester.tap(find.text('Ra vào'));
    await tester.pumpAndSettle();
    expect(find.text('Cảnh báo: quẹt thẻ lạ 3 lần'), findsOneWidget);
    expect(find.text('Khí gas: DETECTED'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });

  testWidgets('Climate layout switches humidity day month and fits phone width',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final home = fixture();
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
            useMaterial3: true,
            fontFamily: 'Inter',
            brightness: Brightness.dark),
        home: Scaffold(
            body: RepaintBoundary(
                key: boundaryKey,
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ActivityPanel(home: home))))));
    await tester.pumpAndSettle();
    expect(find.text('29.4°C'), findsWidgets);
    await capture(tester, boundaryKey, 'activity_temperature');
    await tester.tap(find.text('Độ ẩm'));
    await tester.pumpAndSettle();
    expect(find.text('76.4%'), findsWidgets);
    expect(find.text('Biểu đồ độ ẩm'), findsOneWidget);
    await capture(tester, boundaryKey, 'activity_humidity');
    await tester.tap(find.text('Tháng'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Trung bình theo ngày'), findsOneWidget);
    await tester.tap(find.byTooltip('Khoảng trước'));
    await tester.pumpAndSettle();
    expect(
        find.text('Chưa có dữ liệu cho khoảng thời gian này.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });

  testWidgets('Old history responses cannot replace a newer selected period',
      (tester) async {
    final home = fixture();
    final first = Completer<ClimateHistoryResult>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: ActivityPanel(
                    home: home,
                    historyLoader: (_, start, end) {
                      calls++;
                      return calls == 1
                          ? first.future
                          : Future.value(const ClimateHistoryResult([]));
                    })))));
    await tester.pump();
    final month = find.text('Tháng');
    await Scrollable.ensureVisible(tester.element(month), alignment: 0.5);
    await tester.pump();
    await tester.tap(month);
    await tester.pumpAndSettle();
    first.complete(const ClimateHistoryResult([], partial: true));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(
        find.textContaining('Lịch sử máy chủ chưa tải đầy đủ'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
}

Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
  final repaint =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  void repaintAll(RenderObject node) {
    node.visitChildren(repaintAll);
    node.markNeedsPaint();
  }

  repaintAll(repaint);
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final picture = await boundary.toImage(pixelRatio: 1);
    final bytes = await picture.toByteData(format: ui.ImageByteFormat.png);
    await Directory('build/previews').create(recursive: true);
    await File('build/previews/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
    picture.dispose();
  });
}
