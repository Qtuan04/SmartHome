import 'dart:async';
import 'package:dio/dio.dart';
import '../../core/services/smart_home_service.dart';
import '../../core/config/backend_config.dart';

class HomeAiPlan {
  final String? id;
  final String reply;
  final Map<String, dynamic> command;
  final Set<String> timerDevices;
  final String description;
  HomeAiPlan(
    this.reply,
    this.command,
    this.timerDevices,
    this.description, {
    this.id,
  });

  factory HomeAiPlan.fromJson(Map<String, dynamic> json) {
    if (json['reply'] is! String ||
        (json['reply'] as String).length > (json['actions'] is List && (json['actions'] as List).isEmpty ? 32000 : 2000) ||
        (json['reply'] as String).trim().isEmpty ||
        json['actions'] is! List ||
        (json['actions'] as List).length > 2) {
      throw const FormatException('Phản hồi AI không hợp lệ.');
    }
    final commands = <String, dynamic>{};
    final devices = <String>{}, timers = <String>{};
    final descriptions = <String>[];
    for (final raw in json['actions']) {
      const keys = {'device', 'power', 'speed', 'on_minutes', 'off_minutes'};
      if (raw is! Map ||
          raw.length != keys.length ||
          !keys.every(raw.containsKey)) {
        throw const FormatException('Lệnh AI không hợp lệ.');
      }
      final device = raw['device'];
      if (!['light', 'fan'].contains(device) ||
          !devices.add(device as String) ||
          !['on', 'off', 'keep'].contains(raw['power']) ||
          ![null, 'low', 'medium', 'high'].contains(raw['speed'])) {
        throw const FormatException('Thiết bị hoặc thao tác chưa được hỗ trợ.');
      }
      final name = device == 'light' ? 'đèn phòng' : 'quạt';
      final speed = raw['speed'];
      if (speed != null && (device != 'fan' || raw['power'] != 'on')) {
        throw const FormatException('Tốc độ quạt không hợp lệ.');
      }
      final before = commands.length;
      if (raw['power'] != 'keep') {
        commands[device] = raw['power'];
        descriptions.add('${raw['power'] == 'on' ? 'Bật' : 'Tắt'} $name');
        if (device == 'fan' && raw['power'] == 'on') {
          commands['fan_speed'] =
              {'low': 215, 'medium': 235, 'high': 255}[speed] ?? 255;
          descriptions.add(
            'Mức ${{'low': 'Nhẹ', 'medium': 'Vừa', 'high': 'Mạnh'}[speed] ?? 'Mạnh'}',
          );
        }
      }
      for (final direction in ['on', 'off']) {
        final minutes = raw['${direction}_minutes'];
        if (minutes == null) continue;
        if (minutes is! int || minutes < 0 || minutes > 1440) {
          throw const FormatException('Thời gian hẹn phải từ 0 đến 1440 phút.');
        }
        timers.add(device);
        commands['${device}_${direction}_timer_s'] = minutes * 60;
        final verb = direction == 'on' ? 'bật' : 'tắt';
        descriptions.add(
          minutes == 0
              ? 'Hủy hẹn $verb $name'
              : 'Hẹn $verb $name sau $minutes phút',
        );
      }
      if (commands.length == before) {
        throw const FormatException('Lệnh AI không có thao tác.');
      }
    }
    return HomeAiPlan(
      json['reply'],
      commands,
      timers,
      descriptions.join(' · '),
      id: json['id'] is String ? json['id'] : null,
    );
  }
}

class HomeAiService {
  static String get backendUrl => resolveBackendUrl();
  final Dio client;
  HomeAiService({Dio? client})
    : client =
          client ??
          Dio(
            BaseOptions(
              baseUrl: backendUrl,
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 90),
            ),
          );

  Map<String, dynamic> snapshot(SmartHome home) => {
    'online': home.online,
    for (final key in [
      'temp_c',
      'hum_pct',
      'light',
      'fan',
      'porch_light',
      'door_open',
      'fan_speed',
      'gas',
      'fire',
    ])
      key: home.stateFresh(key) ? home.data[key] : null,
  };

  Future<HomeAiPlan> ask(
    String message,
    SmartHome home, {
    List<Map<String, String>> history = const [],
  }) async {
    final now = DateTime.now();
    final offset = now.timeZoneOffset.inMinutes;
    final localTime =
        '${now.toIso8601String()}${offset < 0 ? '-' : '+'}'
        '${(offset.abs() ~/ 60).toString().padLeft(2, '0')}:${(offset.abs() % 60).toString().padLeft(2, '0')}';
    try {
      final device = home.assignedDevice;
      if (device != null) {
        final bridge = await client.get(
          '/bridge',
          options: Options(receiveTimeout: const Duration(seconds: 5)),
        );
        final status = bridge.data;
        if (status is! Map || status['device'] != device) {
          throw Exception('Backend trợ lý đang kết nối với ESP32 khác. '
              'Hãy kiểm tra cấu hình bộ thu của nhà đang chọn.');
        }
      }
      final response = await client.post(
        '/chat',
        data: {
          'message': message,
          'snapshot': snapshot(home),
          'client_now': localTime,
          'history': history,
        },
      );
      if (response.data is! Map) {
        throw const FormatException('Phản hồi AI không hợp lệ.');
      }
      return HomeAiPlan.fromJson(Map<String, dynamic>.from(response.data));
    } on DioException catch (error) {
      final body = error.response?.data;
      if (body is Map && body['error'] is String) {
        throw Exception(body['error']);
      }
      throw Exception(
        'Không kết nối được backend trợ lý. Hãy kiểm tra backend trên máy tính '
        'và địa chỉ AI_BACKEND_URL của app.',
      );
    }
  }

  Future<bool> bridgeAcknowledged(String request, String? device) async {
    if (device == null) return false;
    try {
      final response = await client.get(
        '/bridge',
        options: Options(
          receiveTimeout: const Duration(seconds: 2),
          sendTimeout: const Duration(seconds: 2),
        ),
      );
      final body = response.data;
      if (body is! Map ||
          body['device'] != device ||
        body['command_acks'] is! List) {
        return false;
    }
      return (body['command_acks'] as List).whereType<Map>().any(
        (row) => row['device'] == device && row['request_id'] == request,
      );
    } catch (_) {
      return false;
    }
  }

  Future<String?> execute(
    HomeAiPlan plan,
    SmartHome home, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (plan.command.isEmpty) return null;
    if (!home.online || !home.fresh('esp32/device/state')) {
      throw Exception('ESP32 chưa có dữ liệu mới. Chưa gửi lệnh.');
    }
    if (home.data['manual_controls_version'] != 1) {
      throw Exception('Firmware chưa hỗ trợ xác nhận điều khiển cho trợ lý.');
    }
    for (final device in plan.timerDevices) {
      if (home.data['${device}_timer_version'] != 1) {
        throw Exception('Thiết bị chưa hỗ trợ hẹn giờ. Chưa gửi lệnh.');
      }
    }
    if (home.pending.isNotEmpty) {
      throw Exception('Có lệnh đang chờ thiết bị. Hãy thử lại sau.');
    }
    final previous = home.requests.keys.toSet();
    if (!home.command(plan.command)) {
      throw Exception(home.error ?? 'Không gửi được lệnh.');
    }
    final requests = home.requests.keys
        .where((key) => !previous.contains(key))
        .toList();
    if (requests.length != 1) {
      throw Exception(
        'Đã gửi nhưng chưa theo dõi được xác nhận. Hãy kiểm tra thiết bị.',
      );
    }
    final request = requests.single;
    final completion = Completer<void>();
    void check() {
      if (home.lastAcknowledgedRequestId == request &&
          !completion.isCompleted) {
        completion.complete();
      }
    }

    home.addListener(check);
    bool checkingBridge = false;
    final backup = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (checkingBridge || completion.isCompleted) return;
      checkingBridge = true;
      final confirmed = await bridgeAcknowledged(request, home.device);
      checkingBridge = false;
      if (confirmed && !completion.isCompleted) {
        completion.complete();
        home.confirmCommand(request);
      }
    });
    try {
      check();
      await completion.future.timeout(timeout);
      return request;
    } on TimeoutException {
      throw Exception(
        'Đã gửi nhưng ESP32 chưa xác nhận. Hãy kiểm tra trạng thái trước khi thử lại.',
      );
    } finally {
      backup.cancel();
      home.removeListener(check);
    }
  }

  Future<bool> report(
    HomeAiPlan plan,
    String status, {
    String? requestId,
  }) async {
    if (plan.id == null) return true;
    try {
      await client.post(
        '/ai/result',
        data: {'id': plan.id, 'status': status, 'request_id': requestId},
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> audit() async {
    final response = await client.get('/ai/audit');
    return (response.data as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }
}
