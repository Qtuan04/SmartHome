class ActivityBucket {
  final String entity;
  final DateTime at;
  final bool observed;
  final Map<String, dynamic> values;
  ActivityBucket(this.entity, this.at, this.observed, this.values);
  double? metric(String key) =>
      observed && values[key] is num ? (values[key] as num).toDouble() : null;
}

class ActivityEntry {
  final String id, entity, action, source, name;
  final DateTime at;
  ActivityEntry(
      this.id, this.entity, this.action, this.source, this.name, this.at);

  String get title {
    const devices = {
      'light': 'Đèn phòng',
      'fan': 'Quạt',
      'porch_light': 'Đèn sân',
      'gas': 'Khí gas',
      'fire': 'Lửa'
    };
    if (action == 'on' || action == 'off') {
      return '${devices[entity] ?? entity}: ${action == 'on' ? 'Bật' : 'Tắt'}';
    }
    if (action == 'detected') {
      return '${devices[entity] ?? entity}: Phát hiện cảnh báo';
    }
    if (action == 'cleared') {
      return '${devices[entity] ?? entity}: Trở lại bình thường';
    }
    final label = {
          'opened': 'Cửa đã mở',
          'closed': 'Cửa đã đóng',
          'denied': 'Thẻ lạ bị từ chối',
          'registered': 'Đã thêm thẻ',
          'deleted': 'Đã xóa thẻ',
          'renamed': 'Đã đổi tên thẻ',
          'enroll_expired': 'Hết thời gian thêm thẻ',
          'security_alarm': 'Báo động thẻ lạ',
          'security_cleared': 'Đã dừng báo động cửa'
        }[action] ??
        'Hoạt động cửa';
    final origin = {'app': 'App', 'rfid': 'RFID', 'auto': 'Tự động'}[source];
    return '$label${name.isEmpty ? '' : ' · $name'}${origin == null ? '' : ' · $origin'}';
  }
}

class ActivityHistoryData {
  final List<ActivityBucket> series;
  final List<ActivityEntry> events;
  final Map<String, Map<String, dynamic>> summary;
  final int eventCount;
  final bool hasMoreEvents;
  ActivityHistoryData(this.series, this.events, this.summary, this.eventCount,
      this.hasMoreEvents);

  factory ActivityHistoryData.fromJson(Map<String, dynamic> json) {
    final series = <ActivityBucket>[];
    final events = <ActivityEntry>[];
    final summary = <String, Map<String, dynamic>>{};
    for (final raw
        in (json['series'] is List ? json['series'] as List : const [])
            .whereType<Map>()) {
      final at = DateTime.tryParse(raw['at']?.toString() ?? '');
      if (at != null && raw['entity'] is String) {
        series.add(ActivityBucket(raw['entity'], at.toLocal(),
            raw['observed'] == true, Map<String, dynamic>.from(raw)));
      }
    }
    for (final raw
        in (json['summary'] is List ? json['summary'] as List : const [])
            .whereType<Map>()) {
      if (raw['entity'] is String) {
        summary[raw['entity']] = Map<String, dynamic>.from(raw);
      }
    }
    for (final raw
        in (json['events'] is List ? json['events'] as List : const [])
            .whereType<Map>()) {
      final at = DateTime.tryParse(raw['at']?.toString() ?? '');
      if (at == null) continue;
      final details = raw['details'] is Map ? raw['details'] as Map : const {};
      events.add(ActivityEntry(
          raw['id']?.toString() ?? '',
          raw['entity']?.toString() ?? '',
          raw['action']?.toString() ?? '',
          details['source']?.toString() ?? '',
          details['name']?.toString() ?? '',
          at.toLocal()));
    }
    return ActivityHistoryData(
        series,
        events,
        summary,
        (json['event_count'] as num? ?? events.length).toInt(),
        json['has_more_events'] == true);
  }

  double? metric(String entity, String key) {
    final row = summary[entity];
    return row?['observed'] == true && row?[key] is num
        ? (row![key] as num).toDouble()
        : null;
  }
}

typedef ActivityHistoryLoader = Future<ActivityHistoryData> Function(
    String device, String group, DateTime start, DateTime end, bool monthly);
