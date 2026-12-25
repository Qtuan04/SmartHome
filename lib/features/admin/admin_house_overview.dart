part of 'admin_console.dart';

extension _HouseOverview on _AdminConsoleState {
  Widget _houseOverview(BuildContext context, _Json data, _House house) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reference = data['generated_at'];
    final nodes = _nodes(data);
    final memberNames = {house.login, ...house.members};
    final outputs = {'light', 'fan', 'porch_light', 'door'};
    final deviceCount = nodes.fold<int>(0, (count, node) {
      final entities = _rows(node, 'states').map((state) => state['entity']);
      return count +
          outputs.intersection(entities.whereType<String>().toSet()).length;
    });
    final sensorCount = nodes.fold<int>(
      0,
      (count, node) => count + _BoardSensors(node, reference).total,
    );
    final attention = [
      for (final node in nodes)
        if (_DeviceHealth.from(node['last_seen'], reference) !=
                _DeviceHealth.fresh ||
            _BoardSensors(node, reference).problems.isNotEmpty ||
            node['servicing_since'] != null)
          node,
    ];
    final fresh = nodes
        .where((node) => _fresh(node['last_seen'], reference))
        .length;
    final signals = [
      if (data['safety_signals'] is List)
        ..._rows(
          data,
          'safety_signals',
        ).where((signal) => signal['state'] == true)
      else
        for (final node in nodes)
          for (final state in _rows(node, 'states'))
            if (state['state'] == true &&
                (state['entity'] == 'gas' || state['entity'] == 'fire'))
              {...state, 'device_id': node['device_id'], 'kind': 'safety'},
    ];
    final doors = [
      for (final node in nodes)
        if (_channel(node, 'esp32/device/state') case final channel?
            when channel['door_alarm'] == true)
          (node: node, at: channel['last_seen']),
    ];
    final alerts = signals.length + doors.length;
    final recent = _rows(data, 'events').take(5);

    Widget alertRow(
      String label,
      Object? device,
      Object? at,
      VoidCallback open,
    ) {
      final current = _fresh(at, reference);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          Icons.warning_amber_rounded,
          color: current ? colors.error : adminWarningColor(colors),
        ),
        title: Text(current ? label : '$label · Chưa có mẫu mới'),
        subtitle: Text('$device · ${_dateTime(at)}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: open,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (alerts > 0) ...[
          _Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tín hiệu cần kiểm tra',
                  style: theme.textTheme.titleLarge,
                ),
                for (final signal in signals)
                  alertRow(
                    signal['entity'] == 'gas'
                        ? 'Đã phát hiện khí gas'
                        : 'Đã phát hiện lửa',
                    signal['device_id'],
                    signal['occurred_at'],
                    () => _showEvents(
                      deviceId: signal['device_id'] as String?,
                      alertsOnly: true,
                      hours: 0,
                      entity: data['entity_filters'] == true
                          ? signal['entity'] as String? ?? ''
                          : '',
                    ),
                  ),
                for (final door in doors)
                  alertRow(
                    'Cảnh báo cửa',
                    door.node['device_id'],
                    door.at,
                    () => _showEvents(
                      deviceId: door.node['device_id'] as String,
                      kind: 'access',
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        Wrap(
          spacing: 8,
          children: [
            Text('Tài khoản chủ nhà', style: theme.textTheme.labelLarge),
            Text(house.login, style: theme.textTheme.labelLarge),
          ],
        ),
        const SizedBox(height: 12),
        _AdaptiveGrid(
          maxColumns: 4,
          minWidth: 138,
          children: [
            _Metric(
              icon: Icons.developer_board_outlined,
              color: fresh < house.nodes.length
                  ? adminWarningColor(colors)
                  : colors.primary,
              label: 'ESP32 gửi trong 2 phút',
              value: house.nodes.isEmpty
                  ? '—'
                  : '$fresh / ${house.nodes.length}',
              actionLabel: nodes.isEmpty ? null : 'Xem ESP32',
              onTap: nodes.isEmpty ? null : _openDeviceFilter,
            ),
            _Metric(
              icon: Icons.power_outlined,
              color: colors.primary,
              label: 'Thiết bị đã ghi nhận',
              value: '$deviceCount',
              onTap: null,
            ),
            _Metric(
              icon: Icons.sensors,
              color: colors.tertiary,
              label: 'Kênh cảm biến',
              value: '$sensorCount',
              onTap: null,
            ),
            _Metric(
              icon: Icons.group_outlined,
              color: colors.primary,
              label: 'Thành viên',
              value: _legacyHouse ? '—' : '${memberNames.length}',
              actionLabel: _legacyHouse ? null : 'Xem danh sách',
              onTap: _legacyHouse
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      builder: (dialog) => AlertDialog(
                        title: const Text('Thành viên trong nhà'),
                        scrollable: true,
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final name in memberNames)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.person_outline),
                                title: Text(name),
                                subtitle: Text(
                                  name == house.login
                                      ? 'Chủ nhà'
                                      : 'Thành viên',
                                ),
                              ),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialog),
                            child: const Text('Đóng'),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text('An toàn', style: theme.textTheme.titleLarge),
        const SizedBox(height: 10),
        _AdaptiveGrid(
          maxColumns: 2,
          minWidth: 230,
          children: [
            for (final (entity, label, icon) in [
              ('gas', 'Khí gas', Icons.air),
              ('fire', 'Lửa', Icons.local_fire_department_outlined),
            ])
              _houseSafetyCard(context, data, nodes, entity, label, icon),
          ],
        ),
        const SizedBox(height: 16),
        if (nodes.isEmpty)
          _unassignedHouse(context, house)
        else ...[
          if (attention.isNotEmpty) ...[
            _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ESP32 cần chú ý', style: theme.textTheme.titleLarge),
                  for (final node in attention)
                    _houseBoardIssue(context, node, reference),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          _snapshot(context, data, nodes),
        ],
        const SizedBox(height: 16),
        _HouseStatistics(key: ValueKey(house.id), data: data),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Sự kiện gần đây', style: theme.textTheme.titleLarge),
                  TextButton.icon(
                    onPressed: _showEvents,
                    icon: const Icon(Icons.history),
                    label: const Text('Xem lịch sử nhà'),
                  ),
                ],
              ),
              if (recent.isEmpty)
                Text(
                  data['events'] is List
                      ? 'Chưa ghi nhận sự kiện trong nhà.'
                      : 'Mở lịch sử nhà để tra cứu sự kiện.',
                ),
              for (final event in recent) _eventRow(context, event),
            ],
          ),
        ),
      ],
    );
  }

  Widget _houseSafetyCard(
    BuildContext context,
    _Json data,
    List<_Json> nodes,
    String entity,
    String label,
    IconData icon,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final topic = entity == 'gas' ? _sensorTopics[0] : _sensorTopics[1];
    final readings = [
      for (final node in nodes)
        if (_channel(node, topic) case final channel?
            when channel['last_seen'] != null)
          (channel: channel, id: node['device_id'] as String?),
    ];
    final active = _rows(data, 'safety_signals')
        .where(
          (signal) => signal['entity'] == entity && signal['state'] == true,
        )
        .toList();
    final stale = readings
        .where(
          (reading) =>
              !_fresh(reading.channel['last_seen'], data['generated_at']),
        )
        .length;
    final expected = nodes
        .where(
          (node) =>
              (node['sensor_topics'] as List?)?.contains(topic) == true ||
              _channel(node, topic)?['last_seen'] != null,
        )
        .length;
    final signals = _rows(data, 'safety_signals');
    final normal =
        readings.isNotEmpty &&
        readings.every(
          (reading) => signals.any(
            (signal) =>
                signal['entity'] == entity &&
                signal['device_id'] == reading.id &&
                signal['state'] == false &&
                _fresh(signal['occurred_at'], data['generated_at']),
          ),
        );
    final labelText = active.isNotEmpty
        ? (active.any(
                (signal) => _fresh(signal['occurred_at'], data['generated_at']),
              )
              ? 'Đang cảnh báo'
              : 'Cảnh báo ở mẫu cũ')
        : readings.isEmpty
        ? 'Chưa có mẫu'
        : stale == readings.length
        ? 'Mẫu cũ'
        : stale > 0 || readings.length < expected
        ? 'Một số kênh thiếu mẫu mới'
        : normal
        ? 'Không báo'
        : 'Chưa xác định trạng thái';
    final color = active.isNotEmpty
        ? colors.error
        : stale > 0 || readings.length < expected || !normal
        ? adminWarningColor(colors)
        : colors.primary;
    final times =
        readings
            .map((r) => '${r.channel['last_seen'] ?? ''}')
            .where((stamp) => stamp.isNotEmpty)
            .toList()
          ..sort();
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _IconTile(icon: icon, color: color),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            labelText,
            style: theme.textTheme.titleSmall?.copyWith(color: color),
          ),
          if (times.isNotEmpty) Text('Lần cuối ${_dateTime(times.last)}'),
          TextButton.icon(
            onPressed: () => _showEvents(
              kind: 'safety',
              entity: data['entity_filters'] == true ? entity : '',
              deviceId: readings.length == 1 ? readings.single.id : null,
            ),
            icon: const Icon(Icons.history, size: 18),
            label: const Text('Xem lịch sử'),
          ),
        ],
      ),
    );
  }

  Widget _houseBoardIssue(BuildContext context, _Json node, Object? reference) {
    final colors = Theme.of(context).colorScheme;
    final health = _DeviceHealth.from(node['last_seen'], reference);
    final problems = _BoardSensors(node, reference).problems;
    final title = '${node['label'] ?? ''}'.trim();
    final lastSeen = DateTime.tryParse('${node['last_seen']}');
    final generatedAt = DateTime.tryParse('$reference');
    final elapsed = lastSeen == null || generatedAt == null
        ? null
        : generatedAt.difference(lastSeen);
    final delay = elapsed == null || elapsed.inMinutes < 2
        ? health.description
        : elapsed.inHours > 0
        ? 'Thiếu dữ liệu ${elapsed.inHours} giờ ${elapsed.inMinutes % 60} phút'
        : 'Thiếu dữ liệu ${elapsed.inMinutes} phút';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(health.icon, color: health.color(colors)),
      title: Text(title.isEmpty ? '${node['device_id']}' : title),
      subtitle: Text(
        [
          if (title.isNotEmpty) '${node['device_id']}',
          delay,
          if (node['last_seen'] != null)
            'Lần cuối ${_dateTime(node['last_seen'])}',
          if (node['servicing_since'] != null) 'Đang bảo trì',
          if (problems.isNotEmpty) '${problems.length} kênh cần kiểm tra',
        ].join(' · '),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _showDeviceDetails(
        context,
        node,
        reference,
        _climateSummary(node, reference),
      ),
    );
  }
}

class _HouseStatistics extends StatefulWidget {
  const _HouseStatistics({super.key, required this.data});
  final _Json data;

  @override
  State<_HouseStatistics> createState() => _HouseStatisticsState();
}

class _HouseStatisticsState extends State<_HouseStatistics> {
  int _days = 1;
  String _metric = 'messages';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hourly = _days == 1;
    final daily = _rows(widget.data, 'house_daily');
    final rows = hourly
        ? _rows(widget.data, 'hourly')
        : daily.skip(daily.length > _days ? daily.length - _days : 0).toList();
    final metrics = {
      'messages': 'Bản tin MQTT',
      'alerts': 'Mẫu báo nguy',
      if (widget.data['house_daily'] is List) ...{
        'gas': 'Khí gas · Mẫu phát hiện',
        'fire': 'Lửa · Mẫu phát hiện',
        'light': 'Đèn phòng · Mẫu trạng thái bật',
        'porch_light': 'Đèn sân · Mẫu trạng thái bật',
        'fan': 'Quạt · Mẫu trạng thái bật',
        'door': 'Cửa chính · Mẫu trạng thái mở',
        'access': 'Sự kiện ra vào',
        'temperature': 'Nhiệt độ TB (°C)',
        'humidity': 'Độ ẩm TB (%)',
      },
    };
    final metric = metrics.containsKey(_metric) ? _metric : 'messages';
    final label = metrics[metric]!;
    final values = rows.map((row) => row[metric]).whereType<num>().toList();
    final isAverage = metric == 'temperature' || metric == 'humidity';
    final total = values.fold<num>(0, (sum, value) => sum + value);
    final maximum = values.fold<double>(
      1,
      (max, value) => value.abs() > max ? value.abs().toDouble() : max,
    );
    String caption(_Json row) {
      final stamp = DateTime.tryParse('${row['bucket']}');
      if (stamp == null) return '—';
      if (hourly) return '${stamp.toUtc().add(const Duration(hours: 7)).hour}h';
      return '${stamp.day}/${stamp.month}';
    }

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Thống kê vận hành', style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final (days, name) in [
                (1, '24 giờ'),
                (7, '7 ngày'),
                (30, '30 ngày'),
              ])
                ChoiceChip(
                  label: Text(name),
                  selected: _days == days,
                  onSelected: (_) => setState(() => _days = days),
                ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButton<String>(
            isExpanded: true,
            value: metric,
            items: [
              for (final entry in metrics.entries)
                DropdownMenuItem(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (value) {
              if (value != null) setState(() => _metric = value);
            },
          ),
          if (values.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                !hourly && widget.data['house_daily'] == null
                    ? 'Cần cập nhật SQL quản trị để xem thống kê theo ngày.'
                    : 'Chưa có dữ liệu trong khoảng đã chọn.',
              ),
            )
          else ...[
            if (!isAverage)
              Text(
                '${total.toInt()} · $label',
                style: theme.textTheme.titleMedium,
              ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final width =
                    (constraints.maxWidth - (rows.length - 1) * 3) /
                    rows.length;
                final chartWidth = width < 4 ? 4.0 : width;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final (index, row) in rows.indexed) ...[
                        if (index > 0) const SizedBox(width: 3),
                        Tooltip(
                          message:
                              '${caption(row)} · $label · ${row[metric] is num ? (row[metric] as num).toStringAsFixed(isAverage ? 1 : 0) : 'Chưa có mẫu'}',
                          child: Container(
                            width: chartWidth,
                            height:
                                row[metric] is num && (row[metric] as num) != 0
                                ? 4 + 88 * (row[metric] as num).abs() / maximum
                                : 2,
                            decoration: BoxDecoration(
                              color:
                                  row[metric] is num &&
                                      (row[metric] as num) != 0
                                  ? (const {
                                          'alerts',
                                          'gas',
                                          'fire',
                                        }.contains(metric)
                                        ? colors.error
                                        : colors.primary)
                                  : colors.outlineVariant,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [Text(caption(rows.first)), Text(caption(rows.last))],
            ),
          ],
        ],
      ),
    );
  }
}
