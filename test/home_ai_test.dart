import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/features/assistant/home_ai_page.dart';
import 'package:iot_controller/features/assistant/home_ai_service.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';

Map<String, dynamic> action([Map<String, dynamic> extra = const {}]) => {
  'device': 'fan',
  'power': 'on',
  'speed': 'low',
  'on_minutes': null,
  'off_minutes': 20,
  ...extra,
};
HomeAiPlan plan(List<Map<String, dynamic>> actions) =>
    HomeAiPlan.fromJson({'reply': 'Đề xuất điều khiển.', 'actions': actions});

class AiHome extends SmartHome {
  final sent = <Map<String, dynamic>>[];
  String? ack = 'ai-request';
  AiHome() : super(start: false) {
    connected = true;
    lastSeen = DateTime.now();
    received['esp32/device/state'] = DateTime.now();
    data.addAll({
      'manual_controls_version': 1,
      'fan_timer_version': 1,
      'light_timer_version': 1,
    });
  }
  @override
  bool command(Map<String, dynamic> values) {
    sent.add(values);
    requests['ai-request'] = values.keys.toList();
    if (ack != null) {
      scheduleMicrotask(() {
        lastAcknowledgedRequestId = ack;
        notifyListeners();
      });
    }
    return true;
  }
}

class FakeAI extends HomeAiService {
  bool bridgeAck = false;
  @override
  Future<bool> bridgeAcknowledged(String request, String? device) async =>
      bridgeAck;
  @override
  Future<HomeAiPlan> ask(
    String message,
    SmartHome home, {
    List<Map<String, String>> history = const [],
  }) async => HomeAiPlan.fromJson({
    'reply': 'Chưa có dữ liệu nhiệt độ mới.',
    'actions': [],
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter.ttf'));
    await font.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });
  test('AI chat sends requests only to the bridge for the selected ESP32', () async {
    final home = SmartHome(start: false, assignedDevice: 'selected');
    addTearDown(home.dispose);
    final client = Dio(BaseOptions(baseUrl: 'http://localhost:8787'));
    addTearDown(client.close);
    final paths = <String>[];
    var bridgeDevice = 'other';
    client.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      paths.add(request.path);
      handler.resolve(Response(
        requestOptions: request,
        data: request.path == '/bridge'
            ? {'device': bridgeDevice}
            : {'reply': 'Xin chào', 'actions': []},
      ));
    }));
    final service = HomeAiService(client: client);

    await expectLater(service.ask('Xin chào', home), throwsException);
    expect(paths, ['/bridge']);

    bridgeDevice = 'selected';
    expect((await service.ask('Xin chào', home)).reply, 'Xin chào');
    expect(paths, ['/bridge', '/bridge', '/chat']);
  });
  test(
    'AI plan allows only supported commands with bounded integer timers',
    () {
      final parsed = plan([action()]);
      expect(parsed.command, {
        'fan': 'on',
        'fan_speed': 215,
        'fan_off_timer_s': 1200,
      });
      expect(
        plan([
          action({'power': 'keep', 'speed': null, 'off_minutes': 0}),
        ]).command,
        {'fan_off_timer_s': 0},
      );
      for (final invalid in [
        [
          action({'device': 'door'}),
        ],
        [
          action({'speed': 'turbo'}),
        ],
        [
          action({'off_minutes': 1441}),
        ],
        [
          action({'off_minutes': 1.5}),
        ],
        [
          action({'off_minutes': -1}),
        ],
        [action(), action()],
        [
          action({'device': 'light'}),
        ],
        [
          action({'door': 'open'}),
        ],
      ]) {
        expect(() => plan(invalid), throwsFormatException);
      }
    },
  );
  test('Snapshot omits stale sensor values', () {
    final home = SmartHome(start: false)..data['temp_c'] = 31;
    expect(HomeAiService().snapshot(home)['temp_c'], isNull);
    home.dispose();
  });
  test(
    'Execution requires exact ESP32 acknowledgement and preflights whole plan',
    () async {
      final home = AiHome();
      final service = FakeAI();
      await service.execute(plan([action()]), home);
      expect(home.sent.single['fan_speed'], 215);
      home.requests.clear();
      home.ack = 'another-request';
      home.lastAcknowledgedRequestId = null;
      await expectLater(
        service.execute(
          plan([action()]),
          home,
          timeout: const Duration(milliseconds: 15),
        ),
        throwsException,
      );
      home.requests.clear();
      home.data['fan_timer_version'] = 0;
      final count = home.sent.length;
      await expectLater(
        service.execute(plan([action()]), home),
        throwsException,
      );
      expect(home.sent.length, count);
      home.dispose();
    },
  );
  testWidgets('Collector confirms when web misses MQTT reply', (tester) async {
    final home = AiHome()..ack = null;
    final service = FakeAI()..bridgeAck = true;
    var confirmed = false;
    final result = service
        .execute(plan([action()]), home)
        .then((_) => confirmed = true);
    await tester.pump(const Duration(seconds: 3));
    await result;
    expect(confirmed, isTrue);
    expect(home.requests, isEmpty);
    home.dispose();
  });
  testWidgets(
    'AI chat fits phone, handles read-only response, and renders preview',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final home = SmartHome(start: false);
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: HomeAiPage(home: home, service: FakeAI()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory('build/previews').create(recursive: true);
        await File(
          'build/previews/ai.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File(
          'build/previews/ai-web.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      await tester.tap(find.text('Nhà đang bao nhiêu độ?'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có dữ liệu nhiệt độ mới.'), findsNothing);
      await tester.tap(find.byTooltip('Gửi yêu cầu'));
      await tester.pumpAndSettle();
      expect(find.text('Chưa có dữ liệu nhiệt độ mới.'), findsOneWidget);
      expect(home.requests, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      home.dispose();
    },
  );
}
