import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:iot_controller/core/services/bridge_service.dart';
import 'package:iot_controller/core/services/supabase_service.dart';
import 'package:iot_controller/core/services/telegram_alert_service.dart';

class FakeBridge extends BridgeService {
  bool enabled = true;
  @override
  Future<Map<String, dynamic>> status() async =>
      {'telegram_enabled': enabled, 'mqtt_connected': true};
  @override
  Future<Map<String, dynamic>> setTelegram(bool value) async {
    enabled = value;
    return status();
  }
}

class RecordHttp implements HttpClientAdapter {
  int calls = 0;
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? stream,
      Future<void>? cancel) async {
    calls++;
    return ResponseBody.fromString('{"ok":true}', 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Bridge mode prevents app-side Supabase and Telegram duplicates',
      () async {
    final adapter = RecordHttp();
    final dio = Dio()..httpClientAdapter = adapter;
    SupabaseService.setHttpClientForTesting(dio);
    final home = SmartHome(
        start: false,
        telegram:
            TelegramAlertService(client: dio, token: 'test', chatId: 'test'));
    home.ingest('esp32/mqsensor/data',
        {'device': 'esp32_smarthome_test', 'gas': 'DETECTED'});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(adapter.calls, 0);
    expect(home.events, isNotEmpty);
    home.dispose();
  });
  test('Telegram switch synchronizes with persistent background preference',
      () async {
    final bridge = FakeBridge();
    final home = SmartHome(start: false, bridge: bridge);
    expect(home.canConfigureTelegram, isFalse);
    await home.refreshBridgeStatus();
    expect(home.canConfigureTelegram, isTrue);
    await home.setTelegram(false);
    expect(bridge.enabled, isFalse);
    expect(home.telegramEnabled, isFalse);
    final reopened = SmartHome(start: false, bridge: bridge);
    await reopened.refreshBridgeStatus();
    expect(reopened.telegramEnabled, isFalse);
    home.dispose();
    reopened.dispose();
  });
}
