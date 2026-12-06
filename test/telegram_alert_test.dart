import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/core/services/telegram_alert_service.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TelegramAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool fail = false;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      fail ? '{"ok":false}' : '{"ok":true}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Missing Telegram credentials never send a request', () async {
    final adapter = TelegramAdapter();
    final service = TelegramAlertService(
      client: Dio()..httpClientAdapter = adapter,
      token: '',
      chatId: '',
    );
    await service.update('gas', 'DETECTED', 'esp32_smarthome_test');
    expect(adapter.requests, isEmpty);
    expect(service.lastError, contains('Chưa cấu hình'));
  });
  test(
    'Independent safety episodes, duplicate suppression and failed retry',
    () async {
      final adapter = TelegramAdapter();
      var time = DateTime(2026, 11, 18);
      final service = TelegramAlertService(
        client: Dio()..httpClientAdapter = adapter,
        now: () => time,
        token: 'test',
        chatId: 'test',
      );
      await service.update('gas', 'NORMAL', 'device');
      expect(adapter.requests, isEmpty);
      await service.update('gas', 'DETECTED', 'device');
      await service.update('gas', 'DETECTED', 'device');
      await service.update('fire', 'DETECTED', 'device');
      expect(adapter.requests.length, 2);
      await service.update('gas', 'NORMAL', 'device');
      adapter.fail = true;
      await service.update('gas', 'DETECTED', 'device');
      expect(service.lastError, isNotNull);
      await service.update('gas', 'DETECTED', 'device');
      expect(adapter.requests.length, 3);
      time = time.add(const Duration(seconds: 21));
      adapter.fail = false;
      await service.update('gas', 'DETECTED', 'device');
      expect(adapter.requests.length, 4);
      expect(service.lastError, isNull);
    },
  );
  test(
    'Active SmartHome forwards gas and fire, rejects another device',
    () async {
      SharedPreferences.setMockInitialValues({});
      final adapter = TelegramAdapter();
      final home = SmartHome(
        start: false,
        useBridge: false,
        telegram: TelegramAlertService(
          client: Dio()..httpClientAdapter = adapter,
          token: 'test',
          chatId: 'test',
        ),
      );
      home.ingest('esp32/mqsensor/data', {
        'device': 'esp32_smarthome_test',
        'gas': 'DETECTED',
      });
      home.ingest('esp32/device/state', {
        'device': 'esp32_smarthome_test',
        'gas': 'DETECTED',
        'fire': 'DETECTED',
      });
      home.ingest('esp32/mqsensor/data', {
        'device': 'esp32_smarthome_other',
        'gas': 'DETECTED',
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(adapter.requests.length, 2);
      home.dispose();
    },
  );
}
