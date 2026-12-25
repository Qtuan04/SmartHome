part of 'admin_console.dart';

String _boardHome(_Json n) {
  final name = '${n['home_name'] ?? ''}'.trim();
  return name.isNotEmpty
      ? name
      : n['home_login'] == null
      ? 'Chưa gán nhà'
      : 'Nhà của ${n['home_login']}';
}

class _BoardSensors {
  _BoardSensors(_Json node, Object? now) {
    final installed = node['sensor_topics'] as List?;
    declared = installed != null;
    for (final topic in _sensorTopics) {
      final ch = _channel(node, topic);
      if (installed != null
          ? !installed.contains(topic)
          : ch?['last_seen'] == null) {
        continue;
      }
      total++;
      final issue = ch?['last_seen'] == null
          ? 'Chưa có dữ liệu'
          : _sensorChannelIssue(ch!, now);
      if (issue != null) problems.add('${_channelName(topic)} · $issue');
    }
  }
  late final bool declared;
  int total = 0;
  final problems = <String>[];
  String get summary => total == 0
      ? (declared ? 'Không lắp' : 'Chưa xác định')
      : '${total - problems.length}/$total kênh đạt';
}

extension _FleetActions on _AdminConsoleState {
  Future<void> _boardProfile(BuildContext context, _Json n) async {
    var name = '${n['label'] ?? ''}', place = '${n['location'] ?? ''}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Tên và vị trí ESP32'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText('${n['device_id']}'),
              TextFormField(
                initialValue: name,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Tên thiết bị'),
                onChanged: (v) => name = v.trim(),
              ),
              TextFormField(
                initialValue: place,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Vị trí lắp đặt'),
                onChanged: (v) => place = v.trim(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _run(context, () async {
        await _serviceRequest({
          'action': 'device_profile',
          'device': n['device_id'],
          'label': name,
          'location': place,
          'revision': n['profile_revision'],
        });
      }, success: 'Đã cập nhật ESP32.');
    }
  }

  Future<void> _moveBoard(BuildContext context, _Json n, bool detach) async {
    _Json? directory;
    await _run(context, () async {
      directory = await _repo.homes();
    }, refresh: false);
    if (!context.mounted || directory == null) return;
    final homes = _rows(directory!, 'homes').map(_House.new).toList();
    final id = n['device_id'] as String;
    final from = homes
        .where((h) => h.id == n['home_id'] && h.nodes.contains(id))
        .firstOrNull;
    final options = homes.where((h) => h != from && !h.locked);
    if (from == null || from.locked || (!detach && options.isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            from == null || from.locked
                ? 'Nhà đang khóa hoặc ESP32 đã đổi nhà.'
                : 'Chưa có nhà khác khả dụng.',
          ),
        ),
      );
      return;
    }
    _House? to;
    if (!detach) {
      to = await showDialog<_House>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: const Text('Chuyển ESP32 đến'),
          children: [
            for (final h in options)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, h),
                child: Text('${h.name} · ${h.code} · ${h.login}'),
              ),
          ],
        ),
      );
      if (to == null || !context.mounted) return;
    }
    final ok = await _confirm(
      context,
      detach ? 'Bỏ gán ESP32' : 'Chuyển nhà',
      '$id · ${from.name} (${from.code}) → ${to == null ? 'Chưa gán nhà' : '${to.name} (${to.code})'}. Lịch sử vẫn gắn với mã ESP32. Khi gán lại, lịch sử cũ có thể được xem trong phạm vi nhà mới. Tên và vị trí thiết bị được giữ nguyên.',
      detach ? 'Bỏ gán' : 'Chuyển nhà',
    );
    if (ok && context.mounted) {
      await _run(context, () async {
        await _serviceRequest({
          'action': 'move_device',
          'device': id,
          'source': from.id,
          'destination': to?.id,
          'source_revision': from.revision,
          'destination_revision': to?.revision,
        });
      }, success: 'Đã cập nhật liên kết ESP32.');
    }
  }

  Widget _boardMenu(BuildContext context, _Json n) {
    final id = n['device_id'] as String;
    final manage = _house == null && _repo is AdminServiceRepository;
    final modern = manage && n['device_profiles_ready'] == true;
    return PopupMenuButton<String>(
      tooltip: 'Thao tác ESP32',
      enabled: !_busy,
      itemBuilder: (_) => [
        if (modern)
          const PopupMenuItem(value: 'profile', child: Text('Tên và vị trí')),
        if (manage && n['home_id'] == null)
          const PopupMenuItem(value: 'assign', child: Text('Gán vào nhà')),
        if (modern && n['home_id'] != null) ...[
          const PopupMenuItem(value: 'move', child: Text('Chuyển nhà')),
          const PopupMenuItem(value: 'detach', child: Text('Bỏ gán')),
        ],
        if (manage)
          const PopupMenuItem(
            value: 'sensors',
            child: Text('Khai báo cảm biến'),
          ),
        const PopupMenuItem(value: 'events', child: Text('Lịch sử sự kiện')),
      ],
      onSelected: (value) async {
        switch (value) {
          case 'profile':
            await _boardProfile(context, n);
          case 'assign':
            await _assignFromDevice(context, id);
          case 'move':
          case 'detach':
            await _moveBoard(context, n, value == 'detach');
          case 'sensors':
            await _configureSensors(context, n);
          case 'events':
            _showEvents(deviceId: id);
        }
      },
    );
  }
}

class _FleetMetrics extends StatelessWidget {
  const _FleetMetrics({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      if (size.maxWidth >= MediaQuery.textScalerOf(context).scale(720)) {
        return _AdaptiveGrid(maxColumns: 5, minWidth: 130, children: children);
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final child in children)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(142),
                    child: child,
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
