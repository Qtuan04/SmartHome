import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import '../../features/activity/models/climate_history.dart';
import '../../features/activity/models/activity_history.dart';

class SupabaseService {
  static const String supabaseUrl = 'https://bkimtfvngnwmifmjrgjt.supabase.co';
  static const String supabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJraW10ZnZuZ253bWlmbWpyZ2p0Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzUwODk4MDAsImV4cCI6MjA5MDY2NTgwMH0.kvfpj6gZXRHpxO2tOkWrYeCEO8zrbmdJtuL1NaeQ0v0';

  static late Dio _dio;
  static bool isInitialized = false;

  @visibleForTesting
  static void setHttpClientForTesting(Dio client) {
    _dio = client;
    isInitialized = true;
  }

  // Persist only messages accepted by SmartHome's device filter.
  // All failures stay inside this method so MQTT and local alarms keep working.
  static Future<void> saveMqttMessage(
      String topic, Map<String, dynamic> value) async {
    final metadata = <String, dynamic>{
      'device_id': value['device'],
      'uptime_seconds': value['ts'],
    };
    try {
      await _dio.post('/mqtt_messages', data: {
        ...metadata,
        'topic': topic,
        'payload': value,
      });
      // Other sensors and outputs are indexed by the MQTT database trigger.
      // Only climate keeps a separate table for existing temperature charts.
      if (topic == 'esp32/dht22/data' && value['status'] == 'OK') {
        await _dio.post('/dht_data', data: {
          ...metadata,
          'temperature': value['temp_c'],
          'humidity': value['hum_pct'],
        });
      }
    } catch (e) {
      debugPrint('Supabase MQTT persistence failed ($topic): $e');
    }
  }

  static void initialize() {
    isInitialized = true;
    _dio = Dio(BaseOptions(
      baseUrl: '$supabaseUrl/rest/v1',
      headers: {
        'apikey': supabaseAnonKey,
        'Authorization': 'Bearer $supabaseAnonKey',
        'Content-Type': 'application/json',
        'Prefer': 'return=representation',
      },
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ));

    // Log chi tiết để debug
    _dio.interceptors.add(InterceptorsWrapper(
      onError: (error, handler) {
        debugPrint(
            '❌ Supabase Error: ${error.response?.statusCode} | ${error.message}');
        debugPrint('   URL: ${error.requestOptions.uri}');
        debugPrint('   Body: ${error.response?.data}');
        handler.next(error);
      },
    ));

    debugPrint('✅ Supabase ready: $supabaseUrl');
  }

  static Future<ActivityHistoryData> getActivityHistory(String device,
      String group, DateTime start, DateTime end, bool monthly) async {
    final json =
        await getActivityHistoryJson(device, group, start, end, monthly);
    return ActivityHistoryData.fromJson(json);
  }

  // Single-owner app: recover history identity even before ESP32 reconnects.
  static Future<DateTime?> latestHistorySavedAt(String device) async {
    final response = await _dio.get('/mqtt_messages', queryParameters: {
      'select': 'created_at',
      'device_id': 'eq.$device',
      'order': 'created_at.desc',
      'limit': 1,
    });
    final rows = response.data;
    if (rows is! List || rows.isEmpty) return null;
    return DateTime.tryParse(rows.first['created_at']?.toString() ?? '');
  }

  static Future<String?> latestHistoryDevice() async {
    final response = await _dio.get('/mqtt_messages', queryParameters: {
      'select': 'device_id',
      'device_id': 'like.esp32_smarthome_*',
      'order': 'id.desc',
      'limit': 1,
    });
    if (response.data is! List || (response.data as List).isEmpty) return null;
    final id = response.data.first['device_id'];
    return id is String && id.startsWith('esp32_smarthome_') ? id : null;
  }

  static Future<Map<String, dynamic>> getActivityHistoryJson(String device,
      String group, DateTime start, DateTime end, bool monthly) async {
    final response = await _dio.post('/rpc/home_activity_history', data: {
      'p_device': device,
      'p_group': group,
      'p_start': start.toUtc().toIso8601String(),
      'p_end': end.toUtc().toIso8601String(),
      'p_bucket': monthly ? 'day' : 'hour',
      'p_timezone': 'Asia/Bangkok',
    });
    return Map<String, dynamic>.from(response.data as Map);
  }

  static Future<ClimateHistoryResult> getClimateHistory(
      {required String device,
      required DateTime start,
      required DateTime end,
      bool Function()? isCurrent}) async {
    final now = DateTime.now();
    final frozenEnd = end.isAfter(now) ? now : end;
    final params = <String, dynamic>{
      'select': 'temperature,humidity,created_at',
      'device_id': 'eq.$device',
      'and':
          '(created_at.gte.${start.toUtc().toIso8601String()},created_at.lt.${frozenEnd.toUtc().toIso8601String()})',
      'order': 'created_at.desc,id.desc',
      'limit': 1000,
    };
    final first = await _dio.get('/dht_data',
        queryParameters: params,
        options: Options(headers: {'Prefer': 'count=exact'}));
    final rows = List<dynamic>.of(first.data as List);
    final total = int.tryParse(
        first.headers.value('content-range')?.split('/').last ?? '');
    final pageSize = rows.isEmpty ? 1000 : rows.length;
    const maxRows = 100000;
    var partial = false;
    if (rows.isNotEmpty && total != null && total > rows.length) {
      final wanted = total > maxRows ? maxRows : total;
      final pageCount = (wanted / pageSize).ceil();
      for (var page = 1; page < pageCount; page += 3) {
        if (isCurrent != null && !isCurrent()) {
          return const ClimateHistoryResult([]);
        }
        final batch = <Future<Response>>[];
        for (var index = page; index < page + 3 && index < pageCount; index++) {
          batch.add(_dio.get('/dht_data', queryParameters: {
            ...params,
            'limit': pageSize,
            'offset': index * pageSize,
          }));
        }
        try {
          final responses = await Future.wait(batch);
          for (final response in responses) {
            rows.addAll(response.data as List);
          }
        } catch (_) {
          partial = true;
          break;
        }
      }
      partial = partial || rows.length < total;
    } else if (total == null && rows.length >= 1000) {
      partial = true;
    }
    final hours = <String, ClimateHour>{};
    for (final row in rows.whereType<Map>()) {
      final time = DateTime.tryParse(row['created_at']?.toString() ?? '');
      final t = row['temperature'], h = row['humidity'];
      if (time == null ||
          t is! num ||
          h is! num ||
          !t.isFinite ||
          !h.isFinite ||
          h < 0 ||
          h > 100) {
        continue;
      }
      final sample =
          ClimateHour.reading(device, time, t.toDouble(), h.toDouble());
      final existing = hours[sample.key];
      if (existing == null) {
        hours[sample.key] = sample;
      } else {
        existing.add(t.toDouble(), h.toDouble());
      }
    }
    return ClimateHistoryResult(hours.values.toList(), partial: partial);
  }
}
