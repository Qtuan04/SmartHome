import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'supabase_service.dart';
import '../../features/activity/models/climate_history.dart';
import 'telegram_alert_service.dart';
import 'bridge_service.dart';
import 'scene_schedule.dart';
import '../mqtt/mqtt_client_factory.dart'
    if (dart.library.html) '../mqtt/mqtt_client_factory_web.dart'
    if (dart.library.io) '../mqtt/mqtt_client_factory_mobile.dart';

class HomeEvent {
  final String title, category;
  final String? id;
  final String? group;
  String get displayTitle {
    const translations = {
      'Khí gas: DETECTED': 'Tín hiệu khí gas đạt ngưỡng cảnh báo',
      'Khí gas: NORMAL': 'Cảm biến khí gas đã hết cảnh báo',
      'Lửa: DETECTED': 'Phát hiện lửa',
      'Lửa: NORMAL': 'Cảm biến không còn phát hiện lửa',
      'Đèn phòng: ON': 'Đã bật đèn phòng',
      'Đèn phòng: OFF': 'Đã tắt đèn phòng',
      'Quạt: ON': 'Đã bật quạt',
      'Quạt: OFF': 'Đã tắt quạt',
      'Đèn sân: ON': 'Đã bật đèn sân',
      'Đèn sân: OFF': 'Đã tắt đèn sân',
    };
    return translations[title] ?? title;
  }

  bool get isRecovery =>
      activityGroup == 'safety' && title.endsWith(': NORMAL');
  String get activityGroup {
    if (group != null) return group!;
    final lower = title.toLowerCase();
    if (category == 'An ninh' ||
        lower.contains('thẻ') ||
        lower.contains('cửa') ||
        lower.contains('rfid')) {
      return 'access';
    }
    if (category == 'Cảnh báo' ||
        lower.contains('gas') ||
        lower.contains('lửa')) {
      return 'safety';
    }
    return 'devices';
  }

  final DateTime time;
  bool read;
  HomeEvent(this.title, this.category,
      {DateTime? time, this.read = false, this.id, this.group})
      : time = time ?? DateTime.now();
}

class SmartHome extends ChangeNotifier {
  final bool useBridge;
  final BridgeService bridge;
  Map<String, dynamic> bridgeStatus = {};
  bool bridgeReachable = false, bridgeUpdating = false;
  DateTime? historyStoredAt, historyProbeAt;
  bool get historyStorageFresh {
    final age = historyStoredAt == null
        ? null
        : DateTime.now().difference(historyStoredAt!).inSeconds;
    return age != null && age >= -5 && age <= 45;
  }

  Timer? bridgeTicker;
  bool get canConfigureTelegram =>
      !useBridge || (bridgeReachable && !bridgeUpdating);
  final TelegramAlertService? telegram;
  MqttClient? client;
  StreamSubscription? subscription;
  Timer? ticker;
  bool connected = false, connecting = false, disposed = false;
  String? device;
  final String? assignedDevice;
  final String? storageOwner;
  bool get bridgeMatches => assignedDevice == null ||
      (bridgeReachable && bridgeStatus['device'] == assignedDevice);
  String preferenceKey(String key) => assignedDevice == null
      ? key : '$key/$storageOwner/$assignedDevice';
  DateTime? lastSeen;
  final Map<String, dynamic> data = {};
  final Map<String, DateTime> received = {};
  final Map<String, DateTime> stateReceived = {};
  final Map<String, DateTime> pending = {};
  final Map<String, dynamic> pendingValues = {};
  final List<HomeEvent> events = [];
  final List<double> temperatures = [], gasValues = [];
  final Map<String, ClimateHour> climateHistory = {};
  DateTime? lastClimateSave;
  String? error;
  ThemeMode themeMode = ThemeMode.dark;
  bool alertsEnabled = true;
  bool telegramEnabled = true;
  DateTime activityDate = DateUtils.dateOnly(DateTime.now());
  bool _followCurrentActivityPeriod = true;
  bool activityMonthly = false;
  String activityGroup = 'climate';
  final Map<String, Map<String, dynamic>> scenes = {
    'Về nhà': {'light': 'on', 'fan': 'on', 'fan_speed': 235},
    'Rời nhà': {'light': 'off', 'fan': 'off'},
    'Đi ngủ': {'light': 'off', 'fan': 'on', 'fan_speed': 215},
  };

  Future<void> saveScene(String name, Map<String, dynamic> values) async {
    if (disposed) return;
    if (useBridge && !bridgeMatches) {
      throw StateError('Bộ thu chưa kết nối với ESP32 này.');
    }
    if (useBridge) await bridge.saveScene(name, values);
    scenes[name] = Map.of(values);
    await savePreferences();
    if (!disposed) notifyListeners();
  }

  final Map<String, String> sceneResults = {};
  final Map<String, DateTime> sceneRuns = {};
  Future<void> refreshScenes() async {
    if (!useBridge || !bridgeMatches || disposed) return;
    try {
      final saved = await bridge.scenes();
      for (final name in scenes.keys) {
        if (saved[name] is Map) {
          scenes[name] = Map<String, dynamic>.from(saved[name]);
        }
      }
      if (!disposed) notifyListeners();
    } catch (_) {}
  }

  Future<void> runScene(String name) async {
    if (!online || !fresh('esp32/device/state') || pending.isNotEmpty) {
      sceneResults[name] = 'Chưa sẵn sàng · kiểm tra kết nối';
      notifyListeners();
      return;
    }
    late final Map<String, dynamic> actions;
    try {
      actions = sceneCommand(scenes[name]!, DateTime.now());
    } on FormatException catch (exception) {
      sceneResults[name] = exception.message;
      notifyListeners();
      return;
    }
    if (actions.isEmpty) {
      sceneResults[name] = 'Chưa chọn hành động';
      notifyListeners();
      return;
    }
    if (data['manual_controls_version'] != 1 ||
        actions.keys.any((key) =>
            key.endsWith('_timer_s') &&
            data['${key.split('_').first}_timer_version'] != 1)) {
      sceneResults[name] = 'Cần firmware hỗ trợ xác nhận / hẹn giờ';
      notifyListeners();
      return;
    }
    final previous = requests.keys.toSet();
    if (!command(actions)) {
      sceneResults[name] = 'Không gửi được lệnh';
      notifyListeners();
      return;
    }
    final ids = requests.keys.where((id) => !previous.contains(id)).toList();
    sceneResults[name] = 'Đang chờ ESP32';
    notifyListeners();
    final completion = Completer<void>();
    void check() {
      if (ids.length == 1 &&
          lastAcknowledgedRequestId == ids.single &&
          !completion.isCompleted) {
        completion.complete();
      }
    }

    addListener(check);
    try {
      check();
      await completion.future.timeout(const Duration(seconds: 10));
      sceneRuns[name] = DateTime.now();
      sceneResults[name] = 'ESP32 đã xác nhận';
    } catch (_) {
      sceneResults[name] = 'Chưa có xác nhận · kiểm tra thiết bị';
    } finally {
      removeListener(check);
      if (!disposed) notifyListeners();
    }
  }

  bool fireEmergency = false;
  DateTime? fireStartedAt;
  final Map<String, List<String>> requests = {};
  int requestSequence = 0;
  String? lastAcknowledgedRequestId;
  bool get online =>
      connected &&
      lastSeen != null &&
      DateTime.now().difference(lastSeen!).inSeconds < 20;
  bool fresh(String topic) =>
      online &&
      received[topic] != null &&
      DateTime.now().difference(received[topic]!).inSeconds < 20;
  bool enabled(String key) => data[key] == 'ON' || data[key] == true;
  bool stateFresh(String key) =>
      online &&
      stateReceived[key] != null &&
      DateTime.now().difference(stateReceived[key]!).inSeconds < 20;
  SmartHome(
      {bool start = true,
      this.assignedDevice,
      this.storageOwner,
      TelegramAlertService? telegram,
      this.useBridge =
          const bool.fromEnvironment('USE_BRIDGE', defaultValue: true),
      BridgeService? bridge})
      : device = assignedDevice,
        bridge = bridge ?? BridgeService(),
        telegram = telegram ?? (start ? TelegramAlertService() : null) {
    if (start) {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    // Hydrate history before MQTT can trigger writes to local storage.
    try {
      await restorePreferences();
    } catch (_) {
      debugPrint('Không khôi phục được bộ nhớ cục bộ. Sẽ tải lịch sử máy chủ.');
    }
    if (disposed) return;
    if (useBridge) {
      unawaited(refreshBridgeStatus().then((_) => refreshScenes()));
      bridgeTicker = Timer.periodic(const Duration(seconds: 8), (_) {
        unawaited(refreshBridgeStatus().then((_) => refreshScenes()));
      });
    }
    unawaited(connect());
    if (device == null && SupabaseService.isInitialized) {
      unawaited(_restoreHistoryDevice());
    }
    ticker = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_followCurrentActivityPeriod) {
        activityDate = DateUtils.dateOnly(DateTime.now());
      }
      final expired = pending.keys
          .where((k) => DateTime.now().difference(pending[k]!).inSeconds > 8)
          .toList();
      for (final k in expired) {
        pending.remove(k);
        pendingValues.remove(k);
        error = 'Thiết bị chưa xác nhận lệnh. Hãy kiểm tra kết nối.';
      }
      requests.removeWhere(
          (_, keys) => keys.every((key) => !pending.containsKey(key)));
      if (!connected && !connecting) connect();
      notifyListeners();
    });
  }

  Future<void> refreshBridgeStatus() async {
    try {
      final status = await bridge.status();
      if (disposed) return;
      if (assignedDevice != null && status['device'] != assignedDevice) {
        bridgeStatus = {};
        throw StateError('Bộ thu thuộc ESP32 khác.');
      }
      bridgeStatus = status;
      bridgeReachable = true;
      final saved =
          DateTime.tryParse(status['last_saved_at']?.toString() ?? '');
      if (saved != null) historyStoredAt = saved;
      if (status['telegram_enabled'] is bool) {
        telegramEnabled = status['telegram_enabled'];
      }
    } catch (_) {
      if (disposed) return;
      bridgeReachable = false;
      if (SupabaseService.isInitialized &&
          device != null &&
          (historyProbeAt == null ||
              DateTime.now().difference(historyProbeAt!).inSeconds >= 30)) {
        historyProbeAt = DateTime.now();
        try {
          historyStoredAt = await SupabaseService.latestHistorySavedAt(device!);
        } catch (_) {}
      }
    }
    if (disposed) return;
    bridgeChecked = true;
    notifyListeners();
  }

  bool bridgeChecked = false;

  Future<void> _restoreHistoryDevice() async {
    try {
      final savedDevice = await SupabaseService.latestHistoryDevice();
      if (disposed || device != null || savedDevice == null) return;
      device = savedDevice;
      await savePreferences();
      if (!disposed) notifyListeners();
    } catch (_) {/* MQTT discovery can still provide the device later. */}
  }

  void log(String title, String category,
      {String? id, DateTime? time, String? group}) {
    events.insert(
        0, HomeEvent(title, category, id: id, time: time, group: group));
    if (events.length > 200) events.removeLast();
    savePreferences();
  }

  Future<void> connect() async {
    if (connecting || disposed) return;
    connecting = true;
    try {
      await subscription?.cancel();
      client?.onDisconnected = null;
      client?.disconnect();
      client = createMqttClient('broker.emqx.io',
          'home_app_${DateTime.now().microsecondsSinceEpoch}');
      client!
        ..keepAlivePeriod = 20
        ..setProtocolV311();
      client!.onDisconnected = () {
        connected = false;
        if (!disposed) notifyListeners();
      };
      await client!.connect();
      if (disposed) {
        client!.disconnect();
        return;
      }
      connected =
          client!.connectionStatus?.state == MqttConnectionState.connected;
      if (connected) {
        for (final t in [
          'dht22/data',
          'mqsensor/data',
          'flamesensor/data',
          'bh1750/data',
          'device/state',
          'sys/status',
          'door/event'
        ]) {
          client!.subscribe('esp32/$t', MqttQos.atMostOnce);
        }
        subscription = client!.updates?.listen((messages) {
          for (final message in messages) {
            if (message.payload is! MqttPublishMessage) continue;
            try {
              final value = jsonDecode(MqttPublishPayload.bytesToStringAsString(
                  (message.payload as MqttPublishMessage).payload.message));
              if (value is Map<String, dynamic>) ingest(message.topic, value);
            } catch (_) {/* Ignore invalid MQTT payloads. */}
          }
        });
      }
    } catch (_) {
      connected = false;
    }
    connecting = false;
    if (!disposed) notifyListeners();
  }

  void ingest(String topic, Map<String, dynamic> value) {
    final id = value['device'];
    if (id is! String || !id.startsWith('esp32_smarthome_')) return;
    if (device == null) {
      device = id;
      unawaited(savePreferences());
    }
    if (id != device) return;
    if (!useBridge &&
        (topic == 'esp32/mqsensor/data' ||
            topic == 'esp32/flamesensor/data' ||
            topic == 'esp32/device/state')) {
      for (final sensor in ['gas', 'fire']) {
        final state = value[sensor];
        if (state is String &&
            telegram != null &&
            (telegramEnabled || state == 'NORMAL')) {
          unawaited(telegram!.update(sensor, state, id).then((_) {
            if (telegram!.lastError != null) debugPrint(telegram!.lastError);
            if (!disposed) notifyListeners();
          }));
        }
      }
    }
    if (!useBridge && SupabaseService.isInitialized) {
      unawaited(SupabaseService.saveMqttMessage(topic, value));
    }
    if (topic == 'esp32/flamesensor/data' || topic == 'esp32/device/state') {
      if (value['fire'] == 'DETECTED' && !fireEmergency) {
        fireEmergency = true;
        fireStartedAt = DateTime.now();
      } else if (value['fire'] == 'NORMAL') {
        fireEmergency = false;
        fireStartedAt = null;
      }
    }
    if (topic.endsWith('mqsensor/data')) {
      data['gas_threshold'] = value['threshold'];
    }
    if (topic == 'esp32/door/event') {
      final eventId = value['event_id']?.toString();
      if (eventId == null || !events.any((event) => event.id == eventId)) {
        final name = value['name']?.toString() ?? '';
        final action = {
              'denied': 'Thẻ lạ bị từ chối',
              'security_alarm': 'Cảnh báo: quẹt thẻ lạ 3 lần',
              'security_cleared': 'Đã dừng cảnh báo cửa',
              'registered': 'Đã đăng ký thẻ RFID',
              'deleted': 'Đã xóa thẻ RFID',
              'renamed': 'Đã đổi tên thẻ RFID',
              'enroll_expired': 'Hết thời gian thêm thẻ',
              'closed': 'Lệnh đóng cửa',
              'opened': 'Lệnh mở cửa',
            }[value['event']] ??
            'Sự kiện cửa';
        final source = {
          'app': 'App',
          'rfid': 'Thẻ RFID',
          'auto': 'Tự động'
        }[value['source']];
        log('$action${name.isEmpty ? '' : ' · $name'}${source == null ? '' : ' · $source'}',
            value['event'] == 'security_alarm' ? 'Cảnh báo' : 'An ninh',
            id: eventId,
            group: 'access',
            time: value['epoch_s'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                        (value['epoch_s'] as num).toInt() * 1000,
                        isUtc: true)
                    .toLocal()
                : null);
      }
    }
    if (topic.endsWith('flamesensor/data')) {
      data['flame_threshold'] = value['threshold'];
    }
    final request = value['request_id']?.toString();
    if (request != null && requests.containsKey(request)) {
      lastAcknowledgedRequestId = request;
      for (final key in requests.remove(request)!) {
        pending.remove(key);
        pendingValues.remove(key);
      }
    }
    // Older sketches return state without echoing request_id.
    // Only acknowledge explicit basic output states, never sensor traffic.
    if (request == null &&
        data['controls_version'] == null &&
        (topic == 'esp32/device/state' || topic == 'esp32/sys/status')) {
      for (final key in ['light', 'fan']) {
        final expected = pendingValues[key];
        if (pending.containsKey(key) &&
            expected is String &&
            value[key] is String &&
            (value[key] as String).toLowerCase() == expected.toLowerCase()) {
          pending.remove(key);
          pendingValues.remove(key);
        }
      }
      requests.removeWhere(
          (_, keys) => keys.every((key) => !pending.containsKey(key)));
    }
    lastSeen = DateTime.now();
    received[topic] = lastSeen!;
    for (final entry in value.entries) {
      stateReceived[entry.key] = lastSeen!;
      if (['light', 'fan', 'porch_light', 'door_open', 'gas', 'fire']
              .contains(entry.key) &&
          data[entry.key] != entry.value &&
          !(entry.key == 'door_open' &&
              (value['door_controls_version'] == 1 ||
                  data['door_controls_version'] == 1))) {
        if ((data.containsKey(entry.key) ||
                (['gas', 'fire'].contains(entry.key) &&
                    entry.value == 'DETECTED')) &&
            (!['gas', 'fire'].contains(entry.key) || alertsEnabled)) {
          log(
              '${_label(entry.key)}: ${entry.value}',
              ['gas', 'fire'].contains(entry.key)
                  ? 'Cảnh báo'
                  : entry.key == 'door_open'
                      ? 'An ninh'
                      : ['porch_light'].contains(entry.key)
                          ? 'Tự động'
                          : 'Thiết bị',
              group: ['gas', 'fire'].contains(entry.key)
                  ? 'safety'
                  : entry.key == 'door_open'
                      ? 'access'
                      : 'devices');
        }
      }
      data[entry.key] = entry.value;
    }
    if (value['status'] == 'FAIL' && topic.endsWith('dht22/data')) {
      data.remove('temp_c');
      data.remove('hum_pct');
    }
    if (value['status'] == 'FAIL' && topic.endsWith('bh1750/data')) {
      data.remove('lux');
    }
    for (final pair in [('temp_c', temperatures), ('mq_ao', gasValues)]) {
      if (value[pair.$1] is num) {
        pair.$2.add((value[pair.$1] as num).toDouble());
        if (pair.$2.length > 60) pair.$2.removeAt(0);
      }
    }
    if (topic == 'esp32/dht22/data' &&
        value['status'] == 'OK' &&
        value['temp_c'] is num &&
        value['hum_pct'] is num) {
      final t = (value['temp_c'] as num).toDouble();
      final h = (value['hum_pct'] as num).toDouble();
      if (t.isFinite && h.isFinite && h >= 0 && h <= 100) {
        final sample = ClimateHour.reading(id, DateTime.now(), t, h);
        final existing = climateHistory[sample.key];
        if (existing == null) {
          climateHistory[sample.key] = sample;
        } else {
          existing.add(t, h);
        }
        final cutoff = DateTime.now().subtract(const Duration(days: 62));
        climateHistory.removeWhere((_, hour) => hour.time.isBefore(cutoff));
        if (lastClimateSave == null ||
            DateTime.now().difference(lastClimateSave!).inMinutes >= 1) {
          lastClimateSave = DateTime.now();
          unawaited(savePreferences());
        }
      }
    }
    notifyListeners();
  }

  void mergeClimateHistory(Iterable<ClimateHour> hours) {
    for (final hour in hours) {
      final existing = climateHistory[hour.key];
      if (existing == null || hour.count > existing.count) {
        climateHistory[hour.key] = hour;
      }
    }
    if (!disposed) notifyListeners();
  }

  String _label(String k) =>
      {
        'light': 'Đèn phòng',
        'fan': 'Quạt',
        'porch_light': 'Đèn sân',
        'door_open': 'Cửa chính',
        'gas': 'Khí gas',
        'fire': 'Lửa'
      }[k] ??
      k;
  void confirmCommand(String request) {
    lastAcknowledgedRequestId = request;
    for (final key in requests.remove(request) ?? <String>[]) {
      pending.remove(key);
      pendingValues.remove(key);
    }
    error = null;
    if (!disposed) notifyListeners();
  }

  bool command(Map<String, dynamic> values) {
    if (disposed || (assignedDevice != null && device != assignedDevice)) return false;
    if (!online) {
      error = 'Chưa nhận được tín hiệu ESP32. Không thể gửi lệnh.';
      notifyListeners();
      return false;
    }
    try {
      values = Map<String, dynamic>.of(values);
      if (values['fan'] == 'on' &&
          (values['fan_speed'] is! num || (values['fan_speed'] as num) <= 0)) {
        values['fan_speed'] = 255;
      } else if (values['fan'] == 'on' && values['fan_speed'] is num) {
        values['fan_speed'] =
            (values['fan_speed'] as num).round().clamp(215, 255);
      }
      final request =
          'app_${DateTime.now().microsecondsSinceEpoch}_${requestSequence++}';
      final b = MqttClientPayloadBuilder()
        ..addString(
            jsonEncode({...values, 'device': device, 'request_id': request}));
      client!.publishMessage('esp32/light/cmd', MqttQos.atMostOnce, b.payload!);
      for (final key in values.keys) {
        // Original firmware confirms fan ON/OFF but does not report PWM speed.
        if (key == 'fan_speed' &&
            data['controls_version'] == null &&
            !data.containsKey('fan_speed')) {
          continue;
        }
        pending[key] = DateTime.now();
        pendingValues[key] = values[key];
      }
      requests[request] = values.keys.where(pending.containsKey).toList();
      error = null;
      notifyListeners();
      return true;
    } catch (_) {
      error = 'Gửi lệnh thất bại';
      notifyListeners();
      return false;
    }
  }

  Future<void> restorePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (disposed) return;
    final index = prefs.getInt('home_theme') ?? ThemeMode.dark.index;
    themeMode = ThemeMode.values[index.clamp(0, 2)];
    alertsEnabled = prefs.getBool('home_alerts') ?? true;
    telegramEnabled = prefs.getBool('home_telegram') ?? true;
    final savedDevice = prefs.getString('home_device');
    if (savedDevice != null && savedDevice.startsWith('esp32_smarthome_')) {
      device ??= savedDevice;
    }
    final savedDate =
        DateTime.tryParse(prefs.getString('home_activity_date') ?? '');
    _followCurrentActivityPeriod =
        prefs.getBool('home_activity_follow_current') ?? true;
    if (!_followCurrentActivityPeriod && savedDate != null &&
        !savedDate.isAfter(DateUtils.dateOnly(DateTime.now()))) {
      activityDate = DateUtils.dateOnly(savedDate);
    }
    activityMonthly = prefs.getBool('home_activity_monthly') ?? false;
    final savedGroup = prefs.getString('home_activity_group');
    if (['climate', 'devices', 'safety', 'access'].contains(savedGroup)) {
      activityGroup = savedGroup!;
    }
    try {
      final saved = jsonDecode(prefs.getString(preferenceKey('home_scenes')) ?? '{}');
      if (saved is Map) {
        for (final name in scenes.keys) {
          final scene = saved[name];
          if (scene is Map) {
            scenes[name] = Map<String, dynamic>.from(scene);
          }
        }
      }
    } catch (_) {}
    for (final raw in prefs.getStringList(preferenceKey('home_events')) ?? <String>[]) {
      try {
        final e = jsonDecode(raw);
        events.add(HomeEvent(e['title'], e['category'],
            time: DateTime.parse(e['time']),
            read: e['read'] == true,
            group: e['group'] as String?,
            id: e['id'] as String?));
      } catch (_) {}
    }
    try {
      final saved = jsonDecode(prefs.getString(preferenceKey('home_climate_hours')) ?? '[]');
      if (saved is List) {
        final cutoff = DateTime.now().subtract(const Duration(days: 62));
        for (final raw in saved.whereType<Map>()) {
          final hour = ClimateHour.fromJson(raw);
          if (hour != null && !hour.time.isBefore(cutoff)) {
            final current = climateHistory[hour.key];
            if (current == null || current.count < hour.count) {
              climateHistory[hour.key] = hour;
            }
          }
        }
      }
    } catch (_) {}
    if (device == null && climateHistory.isNotEmpty) {
      final hours = climateHistory.values.toList()
        ..sort((a, b) => b.time.compareTo(a.time));
      device = hours.first.device;
    }
    if (device == null) {
      try {
        final cache =
            jsonDecode(prefs.getString('home_activity_cache') ?? '{}');
        if (cache is Map) {
          for (final key in cache.keys.toList().reversed) {
            final candidate = key.toString().split('/').first;
            if (candidate.startsWith('esp32_smarthome_')) {
              device = candidate;
              break;
            }
          }
        }
      } catch (_) {}
    }
    events.sort((a, b) => b.time.compareTo(a.time));
    if (events.length > 200) events.removeRange(200, events.length);
    notifyListeners();
  }

  Future<void> savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (assignedDevice == null && device != null) await prefs.setString('home_device', device!);
    await prefs.setString('home_activity_date', activityDate.toIso8601String());
    await prefs.setBool('home_activity_monthly', activityMonthly);
    await prefs.setBool(
        'home_activity_follow_current', _followCurrentActivityPeriod);
    await prefs.setString('home_activity_group', activityGroup);
    await prefs.setString(
        preferenceKey('home_climate_hours'),
        jsonEncode(
            climateHistory.values.map((hour) => hour.toJson()).toList()));
    await prefs.setInt('home_theme', themeMode.index);
    await prefs.setBool('home_alerts', alertsEnabled);
    await prefs.setBool('home_telegram', telegramEnabled);
    await prefs.setString(preferenceKey('home_scenes'), jsonEncode(scenes));
    await prefs.setStringList(
        preferenceKey('home_events'),
        events
            .map((e) => jsonEncode({
                  'group': e.group,
                  'id': e.id,
                  'title': e.title,
                  'category': e.category,
                  'time': e.time.toIso8601String(),
                  'read': e.read
                }))
            .toList());
  }

  void setTheme(ThemeMode mode) {
    themeMode = mode;
    savePreferences();
    notifyListeners();
  }

  void setActivityPeriod(DateTime date, bool monthly) {
    activityDate = DateUtils.dateOnly(date);
    activityMonthly = monthly;
    final today = DateTime.now();
    _followCurrentActivityPeriod = monthly
        ? date.year == today.year && date.month == today.month
        : DateUtils.isSameDay(date, today);
    unawaited(savePreferences());
    notifyListeners();
  }

  void setActivityGroup(String group) {
    activityGroup = group;
    unawaited(savePreferences());
    notifyListeners();
  }

  void setAlerts(bool value) {
    alertsEnabled = value;
    savePreferences();
    notifyListeners();
  }

  Future<void> setTelegram(bool value) async {
    if (useBridge) {
      if (!canConfigureTelegram) return;
      bridgeUpdating = true;
      notifyListeners();
      try {
        final status = await bridge.setTelegram(value);
        if (disposed) return;
        bridgeStatus = status;
        bridgeReachable = true;
        telegramEnabled = status['telegram_enabled'] == true;
      } catch (_) {
        if (disposed) return;
        bridgeReachable = false;
      } finally {
        bridgeUpdating = false;
        if (!disposed) notifyListeners();
      }
      return;
    }
    telegramEnabled = value;
    savePreferences();
    notifyListeners();
  }

  void markAllRead() {
    for (final e in events) {
      e.read = true;
    }
    savePreferences();
    notifyListeners();
  }

  void markRead(HomeEvent event) {
    event.read = true;
    savePreferences();
    notifyListeners();
  }

  @override
  void dispose() {
    disposed = true;
    bridgeTicker?.cancel();
    ticker?.cancel();
    subscription?.cancel();
    client?.onDisconnected = null;
    client?.disconnect();
    super.dispose();
  }
}
