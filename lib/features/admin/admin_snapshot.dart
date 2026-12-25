part of 'admin_console.dart';

IconData _deviceIcon(Object? entity) => switch (entity) {
  'light' => Icons.lightbulb_outline,
  'fan' => Icons.air,
  'porch_light' => Icons.wb_sunny_outlined,
  'door' => Icons.lock_outline,
  _ => Icons.sensors_outlined,
};

_Json? _channel(_Json node, String topic) => _rows(
  node,
  'channels',
).where((entry) => entry['topic'] == topic).firstOrNull;

String _climateSummary(_Json node, Object? reference) {
  final dht = _channel(node, 'esp32/dht22/data');
  if (dht?['status'] == 'FAIL') return 'Lỗi đọc DHT22';
  final readings = node['climate'] as _Json?;
  if (readings == null) return '—';
  final temp = readings['temperature'];
  final humidity = readings['humidity'];
  return [
    temp == null ? '—' : '$temp °C',
    humidity == null ? '—' : '$humidity%',
    if (!_fresh(readings['recorded_at'], reference)) 'Mẫu cũ',
  ].join(' · ');
}

extension _HouseSnapshot on _AdminConsoleState {
  Widget _snapshot(BuildContext context, _Json data, List<_Json> nodes) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final node =
        nodes.where((n) => n['device_id'] == _snapshotId).firstOrNull ??
        nodes.first;
    final id = node['device_id'] as String;
    final reference = data['generated_at'];
    final current = _DeviceHealth.from(node['last_seen'], reference);
    final supportsEntity = data['entity_filters'] == true;
    void history(String kind, [String entity = '']) => _showEvents(
      deviceId: id,
      kind: kind,
      entity: supportsEntity ? entity : '',
    );

    Widget readings(_Json sample) => _Readings(
      node: sample,
      reference: sample['generated_at'] ?? reference,
      history: history,
    );
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Trạng thái nhà', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Dữ liệu gần nhất từ thiết bị',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (nodes.length == 1)
                _Status(
                  label: id,
                  icon: Icons.developer_board,
                  color: current.color(colors),
                )
              else
                SizedBox(
                  width: 320,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Chọn ESP32',
                      prefixIcon: Icon(
                        Icons.developer_board_outlined,
                        size: 19,
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        key: const ValueKey('admin-snapshot-device'),
                        isDense: true,
                        isExpanded: true,
                        value: id,
                        style: theme.textTheme.bodyMedium,
                        items: [
                          for (final item in nodes)
                            DropdownMenuItem(
                              value: item['device_id'] as String,
                              child: Text(
                                '${item['device_id']}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (device) =>
                            _update(() => _snapshotId = device),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (node['states'] is List)
            readings(node)
          else
            _LegacyReadings(
              key: ObjectKey(node),
              repository: _repo,
              node: node,
              homeId: _house?.id,
              builder: readings,
            ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.troubleshoot_outlined, size: 19),
                label: const Text('Chẩn đoán ESP32'),
                onPressed: () => _showDeviceDetails(
                  context,
                  node,
                  reference,
                  _climateSummary(node, reference),
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.meeting_room_outlined, size: 18),
                label: const Text('Lịch sử ra vào'),
                onPressed: () => history('access'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// Old installations expose these fields through the scoped diagnostic RPC.
// Ask for the selected node only. Never fill gaps with another home's data.
class _LegacyReadings extends StatefulWidget {
  const _LegacyReadings({
    super.key,
    required this.repository,
    required this.node,
    required this.homeId,
    required this.builder,
  });
  final AdminRepository repository;
  final _Json node;
  final String? homeId;
  final Widget Function(_Json) builder;

  @override
  State<_LegacyReadings> createState() => _LegacyReadingsState();
}

class _LegacyReadingsState extends State<_LegacyReadings> {
  late Future<_Json> _request = _load();

  Future<_Json> _load() => Future.sync(
    () => widget.repository.device(
      widget.node['device_id'] as String,
      homeId: widget.homeId,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<_Json>(
    future: _request,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      if (!snapshot.hasData) {
        return _PickerError(
          error: snapshot.error,
          retry: () => setState(() {
            _request = _load();
          }),
        );
      }
      return widget.builder({...widget.node, ...snapshot.requireData});
    },
  );
}

class _Readings extends StatelessWidget {
  const _Readings({
    required this.node,
    required this.reference,
    required this.history,
  });
  final _Json node;
  final Object? reference;
  final void Function(String kind, [String entity]) history;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final light = colors.brightness == Brightness.light;
    final states = {
      for (final item in _rows(node, 'states')) item['entity']: item,
    };
    final dht = _channel(node, 'esp32/dht22/data');
    final climate = node['climate'] as _Json?;
    final broken = dht?['status'] == 'FAIL';
    final measured = broken ? (dht?['last_seen']) : climate?['recorded_at'];
    final ambient = _channel(node, 'esp32/bh1750/data');
    final controls = _channel(node, 'esp32/device/state');
    final alarm = controls?['door_alarm'] == true;

    Widget time(Object? stamp) {
      final date = DateTime.tryParse('$stamp')?.toLocal();
      final fresh = _fresh(stamp, reference);
      return Text(
        date == null
            ? 'Chưa có mẫu'
            : fresh
            ? _dateTime(stamp).split(' ').last
            : 'Mẫu cũ · ${_date(stamp)}',
        style: theme.textTheme.bodySmall?.copyWith(
          color: date != null && !fresh
              ? adminWarningColor(colors)
              : colors.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }

    Widget sensor(
      IconData icon,
      Color color,
      String label,
      Object? value,
      String unit,
      Object? stamp,
      bool failed,
    ) => Row(
      children: [
        Icon(icon, color: failed ? colors.error : color, size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              Text(
                failed
                    ? 'Lỗi đọc'
                    : value is num
                    ? value is double && value != value.roundToDouble()
                          ? '${value.toStringAsFixed(1)}$unit'
                          : '$value$unit'
                    : '—',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: failed ? colors.error : null,
                ),
              ),
              time(stamp),
            ],
          ),
        ),
      ],
    );

    Widget device(String key) {
      final sample = states[key];
      final active = sample?['state'];
      final at = sample?['occurred_at'];
      final fresh = _fresh(at, reference);
      final color = HomePalette.device(key, light: light);
      final highlight = active == true && fresh;
      final status = switch (active) {
        true => key == 'door' ? 'Lệnh mở' : 'Bật',
        false => key == 'door' ? 'Lệnh đóng' : 'Tắt',
        _ => '—',
      };
      return Material(
        color: highlight
            ? color.withValues(alpha: .12)
            : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: highlight
                ? color.withValues(alpha: .5)
                : colors.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('admin-device-$key'),
          onTap: () => history('state', key),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(_deviceIcon(key), color: color, size: 21),
                    const Spacer(),
                    Icon(
                      Icons.history,
                      size: 17,
                      color: colors.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(_entity(key), style: theme.textTheme.labelLarge),
                Text(status, style: theme.textTheme.titleMedium),
                const SizedBox(height: 2),
                time(at),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Số đo môi trường', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        _AdaptiveGrid(
          maxColumns: 3,
          minWidth: 148,
          children: [
            sensor(
              Icons.thermostat_outlined,
              adminWarningColor(colors),
              'Nhiệt độ',
              climate?['temperature'],
              ' °C',
              measured,
              broken,
            ),
            sensor(
              Icons.water_drop_outlined,
              HomePalette.device('fan', light: light),
              'Độ ẩm',
              climate?['humidity'],
              '%',
              measured,
              broken,
            ),
            sensor(
              Icons.light_mode_outlined,
              HomePalette.device('porch_light', light: light),
              'Độ sáng',
              ambient?['lux'],
              ' lx',
              ambient?['last_seen'],
              ambient?['status'] == 'FAIL',
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Thiết bị', style: theme.textTheme.titleMedium),
        Text(
          'Chọn thiết bị để xem lịch sử.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        _AdaptiveGrid(
          maxColumns: 4,
          minWidth: 118,
          children: [
            for (final key in ['light', 'fan', 'porch_light', 'door'])
              device(key),
          ],
        ),
        const SizedBox(height: 12),
        Text('Cảm biến an toàn', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (key, label) in [('gas', 'Khí gas'), ('fire', 'Lửa')])
              _signal(context, label, states[key]),
            if (controls?['porch_auto'] case final bool auto)
              _Status(
                label:
                    'Đèn sân · ${auto ? 'Tự động' : 'Thủ công'}${_fresh(controls?['last_seen'], reference) ? '' : ' · Mẫu cũ'}',
                icon: Icons.wb_twilight_outlined,
                color: colors.onSurfaceVariant,
              ),
            if (alarm)
              _Status(
                label:
                    'Cảnh báo cửa · ${_dateTime(controls?['last_seen'])}${_fresh(controls?['last_seen'], reference) ? '' : ' · Mẫu cũ'}',
                icon: Icons.door_front_door_outlined,
                color: colors.error,
              ),
          ],
        ),
      ],
    );
  }

  Widget _signal(BuildContext context, String label, _Json? sample) {
    final colors = Theme.of(context).colorScheme;
    final fresh = _fresh(sample?['occurred_at'], reference);
    final danger = sample?['state'] == true;
    final status = switch (sample?['state']) {
      true => fresh ? 'Phát hiện' : 'Phát hiện · Mẫu cũ',
      false => fresh ? 'Không báo' : 'Mẫu cũ',
      _ => 'Chưa có mẫu',
    };
    return Tooltip(
      message: _dateTime(sample?['occurred_at']),
      child: _Status(
        label: '$label · $status',
        icon: danger
            ? Icons.warning_amber_rounded
            : fresh
            ? Icons.check_circle_outline
            : Icons.schedule,
        color: danger
            ? colors.error
            : fresh
            ? adminSuccessColor(colors)
            : colors.onSurfaceVariant,
      ),
    );
  }
}
