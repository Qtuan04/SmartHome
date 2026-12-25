import 'package:dio/dio.dart';
import '../config/telegram_config.dart';

/// Sends each safety episode once; failed requests can retry on telemetry.
class TelegramAlertService {
  final Dio client;
  final DateTime Function() now;
  final String token, chatId;
  final _sent = <String>{};
  final _busy = <String>{};
  final _attempts = <String, DateTime>{};
  final _versions = <String, int>{};
  String? lastError;
  DateTime? lastSentAt;

  TelegramAlertService({
    Dio? client,
    DateTime Function()? now,
    this.token = telegramBotToken,
    this.chatId = telegramChatId,
  }) : client =
           client ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 8),
               sendTimeout: const Duration(seconds: 8),
               receiveTimeout: const Duration(seconds: 8),
             ),
           ),
       now = now ?? DateTime.now;

  Future<void> update(String sensor, String state, String device) async {
    if (state == 'NORMAL') {
      _sent.remove(sensor);
      _attempts.remove(sensor);
      _versions[sensor] = (_versions[sensor] ?? 0) + 1;
      return;
    }
    if (state != 'DETECTED' ||
        _sent.contains(sensor) ||
        _busy.contains(sensor)) {
      return;
    }
    if (token.isEmpty || chatId.isEmpty) {
      lastError =
          'Chưa cấu hình Telegram. Dùng bộ thu nền hoặc cấu hình riêng khi chạy ứng dụng.';
      return;
    }
    final time = now();
    final previous = _attempts[sensor];
    if (previous != null && time.difference(previous).inSeconds < 20) return;
    _attempts[sensor] = time;
    _busy.add(sensor);
    final version = _versions[sensor] ?? 0;
    try {
      final response = await client.post(
        'https://api.telegram.org/bot$token/sendMessage',
        data: {
          'chat_id': chatId,
          'text':
              '🚨 Smart Home\n${sensor == 'gas' ? 'Tín hiệu khí gas đạt ngưỡng cảnh báo.' : 'Cảm biến lửa đang báo động.'}\n'
              'Kiểm tra khu vực cảm biến ngay.\nThiết bị: $device\n'
              'Thời gian: ${time.toLocal().toString().split('.').first}',
        },
      );
      if (response.data is! Map || response.data['ok'] != true) {
        lastError = 'Telegram chưa xác nhận gửi thông báo.';
        return;
      }
      if ((_versions[sensor] ?? 0) == version) _sent.add(sensor);
      lastError = null;
      lastSentAt = now();
    } on DioException catch (e) {
      // Never log the request URL: it contains the bot token.
      lastError =
          'Không gửi được Telegram (HTTP ${e.response?.statusCode ?? 'mất kết nối'}).';
    } catch (_) {
      lastError = 'Không gửi được Telegram.';
    } finally {
      _busy.remove(sensor);
    }
  }
}
