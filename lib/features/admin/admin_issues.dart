part of 'admin_console.dart';

const _sensorTopics = [
  'esp32/mqsensor/data',
  'esp32/flamesensor/data',
  'esp32/dht22/data',
  'esp32/bh1750/data',
];

extension _SensorConfiguration on _AdminConsoleState {
  Future<void> _configureSensors(BuildContext context, _Json node) async {
    final selected =
        (node['sensor_topics'] as List?)?.cast<String>().toSet() ??
        {
          for (final topic in _sensorTopics)
            if (_channel(node, topic)?['last_seen'] != null) topic,
        };
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          title: const Text('Cảm biến đã lắp'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${node['device_id']}'),
              Text(
                node['sensor_topics'] == null
                    ? 'Chưa cấu hình. Đã chọn sẵn các kênh từng gửi mẫu.'
                    : 'Chọn các kênh cần theo dõi mất dữ liệu.',
              ),
              for (final topic in _sensorTopics)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_channelName(topic)),
                  value: selected.contains(topic),
                  onChanged: (v) => update(() {
                    if (v == true) {
                      selected.add(topic);
                    } else {
                      selected.remove(topic);
                    }
                  }),
                ),
              const Text('Cảnh báo khí gas và lửa đã nhận luôn được hiển thị.'),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Lưu cấu hình'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && context.mounted) {
      await _run(context, () async {
        await _serviceRequest({
          'action': 'sensors',
          'device': node['device_id'],
          'topics': selected.toList(),
        });
      }, success: 'Đã cập nhật cảm biến.');
    }
  }
}
