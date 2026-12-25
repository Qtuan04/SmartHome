part of 'admin_console.dart';

extension _Diagnostics on _AdminConsoleState {
  Future<void> _showDeviceDetails(
    BuildContext context,
    _Json node,
    Object? reference,
    String climate,
  ) async {
    final device = node['device_id'] as String;
    final homeId = _house?.id;
    Future<_Json> load() {
      final request = Future<_Json>.sync(
        () => _repo.device(device, homeId: homeId),
      );
      request.ignore();
      return request;
    }

    var request = load();
    final action = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            '${node['label'] ?? ''}'.isEmpty ? device : '${node['label']}',
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ('${node['label'] ?? ''}'.isNotEmpty)
                    SelectableText(device),
                  if ('${node['location'] ?? ''}'.isNotEmpty)
                    _reading('Vị trí', '${node['location']}'),
                  if (node['maintenance_due'] != null)
                    _reading(
                      node['servicing_since'] == null
                          ? 'Lịch bảo trì'
                          : 'Đang bảo trì',
                      _dateTime(node['maintenance_due']),
                    ),
                  for (final issue in _BoardSensors(node, reference).problems)
                    Text(
                      issue,
                      style: TextStyle(
                        color: adminWarningColor(Theme.of(context).colorScheme),
                      ),
                    ),
                  _reading(
                    'Dữ liệu MQTT',
                    _deviceStatus(node['last_seen'], reference),
                  ),
                  _reading('Nhận dữ liệu lần cuối', _date(node['last_seen'])),
                  if (homeId == null && _repo is AdminServiceRepository)
                    TextButton.icon(
                      onPressed: () => Navigator.pop(dialog, 'sensors'),
                      icon: const Icon(Icons.sensors),
                      label: Text(
                        node['sensor_topics'] == null
                            ? 'Khai báo cảm biến'
                            : 'Cảm biến đã lắp · ${(node['sensor_topics'] as List).length}',
                      ),
                    ),
                  _reading(
                    'Bản tin trong 24 giờ',
                    '${node['messages_today'] ?? '—'}',
                  ),
                  if (node['climate'] case final _Json reading)
                    _reading(
                      'Nhiệt độ và độ ẩm',
                      '$climate · ${_date(reading['recorded_at'])}',
                    ),
                  const Divider(height: 24),
                  FutureBuilder<_Json>(
                    future: request,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator();
                      }
                      if (!snapshot.hasData) {
                        final error = snapshot.error;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(switch (error) {
                              PostgrestException(
                                code: '22023',
                                :final message,
                              ) =>
                                message,
                              PostgrestException(code: 'PGRST202') =>
                                'Cập nhật SUPABASE_ADMIN.sql để xem chẩn đoán.',
                              _ => 'Chưa tải được chẩn đoán ESP32.',
                            }),
                            TextButton(
                              onPressed: () {
                                final next = load();
                                update(() {
                                  request = next;
                                });
                              },
                              child: const Text('Thử lại'),
                            ),
                          ],
                        );
                      }
                      return _deviceChannels(context, snapshot.requireData);
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Đóng'),
            ),
            if (homeId == null && node['home_id'] == null)
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(dialog, 'assign'),
                child: const Text('Gán vào nhà'),
              )
            else if (homeId == null && node['home_login'] is String)
              TextButton(
                onPressed: () => Navigator.pop(dialog, 'home'),
                child: const Text('Nhà được gán'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'events'),
              child: const Text('Sự kiện của ESP32'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'sensors':
        await _configureSensors(context, node);
      case 'assign':
        await _assignFromDevice(context, device);
      case 'home':
        _openHouseDirectory(node['home_login'] as String);
      case 'events':
        _showEvents(deviceId: device);
    }
  }

  Widget _deviceChannels(BuildContext context, _Json data) {
    final title = Theme.of(context).textTheme.titleMedium;
    final states = _rows(data, 'states');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _reading('Phân bổ nhà', _boardHome(data)),
        const SizedBox(height: 8),
        if (data['gaps'] is List)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Gián đoạn đã kết thúc · 24 giờ'),
            children: [
              if (_rows(data, 'gaps').isEmpty)
                const Text('Chưa ghi nhận hai bản tin cách nhau hơn 2 phút.'),
              for (final g in _rows(data, 'gaps'))
                Text(
                  '${_dateTime(g['previous'])} → ${_dateTime(g['resumed'])}',
                ),
            ],
          ),
        if (_rows(data, 'maintenance_history').isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Bảo trì gần đây'),
            children: [
              for (final j in _rows(data, 'maintenance_history'))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${j['reason']} · ${j['technician']}'),
                  subtitle: Text(
                    '${_date(j['created_at'])} · ${j['result'] ?? 'Chưa hoàn tất'}',
                  ),
                ),
            ],
          ),
        Text('Kênh MQTT', style: title),
        for (final channel in _rows(data, 'channels'))
          _reading(
            _channelName(channel['topic']),
            _channelValue(channel, data['generated_at']),
          ),
        const SizedBox(height: 8),
        Text('Trạng thái cuối đã lưu', style: title),
        if (states.isEmpty)
          const Text('Chưa có trạng thái thiết bị hoặc cảm biến.'),
        for (final state in states)
          _reading(_eventTitle(state), _date(state['occurred_at'])),
      ],
    );
  }
}

String _deviceStatus(Object? seen, Object? reference) => seen == null
    ? 'Chưa có dữ liệu'
    : _fresh(seen, reference)
    ? 'Vừa gửi dữ liệu'
    : 'Chưa gửi trong 2 phút';

String _channelName(Object? topic) => switch (topic) {
  'esp32/sys/status' => 'Hệ thống và Wi-Fi',
  'esp32/device/state' => 'Trạng thái thiết bị',
  'esp32/dht22/data' => 'Cảm biến DHT22',
  'esp32/bh1750/data' => 'Độ sáng BH1750',
  'esp32/mqsensor/data' => 'Cảm biến khí gas',
  'esp32/flamesensor/data' => 'Cảm biến lửa',
  'esp32/door/event' => 'Sự kiện cửa và RFID',
  _ => '$topic',
};

bool _isSensorChannel(Object? topic) => switch (topic) {
  'esp32/dht22/data' ||
  'esp32/bh1750/data' ||
  'esp32/mqsensor/data' ||
  'esp32/flamesensor/data' => true,
  _ => false,
};

String? _sensorChannelIssue(_Json channel, Object? reference) {
  if (!_isSensorChannel(channel['topic'])) return null;
  final seen = DateTime.tryParse('${channel['last_seen']}');
  final now = DateTime.tryParse('$reference');
  if (seen == null || now == null || seen.isAfter(now)) return null;
  if (!_fresh(channel['last_seen'], reference)) return 'Quá 2 phút chưa gửi';
  if (channel['status'] == 'FAIL') return 'Cảm biến báo lỗi đọc';
  return null;
}

String _channelValue(_Json channel, Object? reference) {
  final seen = channel['last_seen'];
  if (seen == null) return 'Chưa có bản tin';
  return [
    _date(seen),
    if (_sensorChannelIssue(channel, reference) case final issue?)
      issue
    else if (channel['topic'] != 'esp32/door/event' && !_fresh(seen, reference))
      'Dữ liệu cũ',
    if (channel['status'] == 'FAIL' && !_fresh(seen, reference))
      'Mẫu cuối báo lỗi đọc',
    if (channel['rssi'] != null) 'Wi-Fi ${channel['rssi']} dBm',
    if (channel['firmware'] != null) 'Firmware ${channel['firmware']}',
    if (channel['lux'] != null) '${channel['lux']} lx',
    if (channel['topic'] == 'esp32/sys/status' &&
        channel['uptime_seconds'] != null)
      'Uptime ${channel['uptime_seconds']} giây',
  ].join(' · ');
}

Widget _reading(String label, String value) => Padding(
  padding: const EdgeInsets.only(top: 7),
  child: SelectableText('$label\n$value'),
);
