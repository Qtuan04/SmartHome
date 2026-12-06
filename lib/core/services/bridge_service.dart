import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../config/backend_config.dart';

class BridgeService {
  final Dio client;
  BridgeService({Dio? client})
      : client = client ??
            Dio(BaseOptions(
                baseUrl: resolveBackendUrl(),
                connectTimeout: const Duration(seconds: 3),
                receiveTimeout: const Duration(seconds: 3)));
  Future<Map<String, dynamic>> scenes() async =>
      Map<String, dynamic>.from((await client.get('/scenes')).data);
  Future<void> saveScene(String name, Map<String, dynamic> actions) async {
    await client.post('/scenes', data: {'name': name, 'actions': actions});
  }

  Future<Map<String, dynamic>> status() async {
    try {
      return Map<String, dynamic>.from((await client.get('/bridge')).data);
    } on DioException catch (error) {
      if (kDebugMode) {
        debugPrint(
            'Bridge probe ${client.options.baseUrl}: HTTP ${error.response?.statusCode} ${error.type} ${error.error}');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> setTelegram(bool enabled) async =>
      Map<String, dynamic>.from(
          (await client.post('/bridge/telegram', data: {'enabled': enabled}))
              .data);
}
