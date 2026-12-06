import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/core/services/supabase_service.dart';

class RecordingAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    requests.add(options);
    return ResponseBody.fromString('{}', 201, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType]
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('Current telemetry never writes to archived tables', () async {
    final adapter = RecordingAdapter();
    final client = Dio(BaseOptions(baseUrl: 'https://example.invalid/rest/v1'))
      ..httpClientAdapter = adapter;
    SupabaseService.setHttpClientForTesting(client);
    for (final topic in [
      'esp32/mqsensor/data',
      'esp32/flamesensor/data',
      'esp32/bh1750/data',
      'esp32/device/state',
      'esp32/door/event'
    ]) {
      await SupabaseService.saveMqttMessage(topic, {
        'device': 'esp32_smarthome_test',
        'ts': 10,
        'light': 'ON',
        'fan': 'OFF',
        'gas': 'NORMAL',
        'fire': 'NORMAL',
        'lux': 76,
      });
    }
    expect(adapter.requests.map((request) => request.path).toList(),
        List.filled(5, '/mqtt_messages'));
    expect((adapter.requests.first.data as Map)['device_id'],
        'esp32_smarthome_test');
    await SupabaseService.saveMqttMessage('esp32/dht22/data', {
      'device': 'esp32_smarthome_test',
      'ts': 15,
      'status': 'OK',
      'temp_c': 28.4,
      'hum_pct': 81,
    });
    expect(adapter.requests.map((request) => request.path).toList(),
        [...List.filled(6, '/mqtt_messages'), '/dht_data']);
    expect((adapter.requests.last.data as Map)['temperature'], 28.4);
    expect((adapter.requests.last.data as Map)['humidity'], 81);
    await SupabaseService.saveMqttMessage('esp32/dht22/data', {
      'device': 'esp32_smarthome_test',
      'ts': 20,
      'status': 'FAIL',
    });
    expect(adapter.requests.last.path, '/mqtt_messages');
    expect(adapter.requests.length, 8);
    client.close();
  });
}
