part of 'admin_console.dart';

bool _fresh(Object? timestamp, Object? reference) {
  final date = DateTime.tryParse('$timestamp');
  final now = DateTime.tryParse('$reference');
  if (date == null || now == null) return false;
  final age = now.difference(date);
  return !age.isNegative && age <= const Duration(minutes: 2);
}

extension _Operations on _AdminConsoleState {
  void _showSafety({bool alertsOnly = true}) {
    _alerts = alertsOnly;
    _eventSearch.clear();
    _eventHours = alertsOnly ? 24 : 0;
    _eventKind = alertsOnly ? 'safety' : '';
    _eventLimit = 20;
    _select(_Tab.events);
  }

  List<_Json> _nodes(_Json data) {
    final observed = _rows(data, 'devices');
    return [
      ...observed,
      for (final id in _house?.nodes ?? const <String>[])
        if (!observed.any((node) => node['device_id'] == id)) {'device_id': id},
    ];
  }

  Widget _overview(BuildContext context, _Json data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reference = data['generated_at'];
    final nodes = _nodes(data);
    final fresh = nodes
        .where((node) => _fresh(node['last_seen'], reference))
        .length;
    final signals = _rows(data, 'safety_signals');
    final alerts = signals.where((signal) => signal['state'] == true).toList();
    final recentAlerts = alerts
        .where((signal) => _fresh(signal['occurred_at'], reference))
        .length;
    final info = colors.brightness == Brightness.dark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF0369A1);
    final violet = colors.brightness == Brightness.dark
        ? const Color(0xFFA78BFA)
        : const Color(0xFF6D28D9);
    final warning = adminWarningColor(colors);
    final metrics = [
      _Metric(
        icon: Icons.developer_board_outlined,
        color: colors.primary,
        label: 'ESP32 gửi trong 2 phút',
        value: '$fresh / ${nodes.length}',
        onTap: () {
          _deviceSearch.clear();
          _stale = false;
          _select(_Tab.devices);
        },
      ),
      _Metric(
        icon: Icons.sensors,
        color: info,
        label: 'Bản tin MQTT · 24 giờ',
        value: '${data['messages_today'] ?? '—'}',
        onTap: null,
      ),
      _Metric(
        icon: Icons.warning_amber_rounded,
        color: warning,
        label: 'Cảnh báo · 24 giờ',
        value: '${data['safety_today'] ?? '—'}',
        onTap: _showSafety,
      ),
      _Metric(
        icon: Icons.people_outline,
        color: violet,
        label: _house == null ? 'Tài khoản hệ thống' : 'Thành viên của nhà',
        value: '${data['accounts_total'] ?? '—'}',
        onTap: _house == null ? () => _select(_Tab.accounts) : null,
      ),
    ];

    final safety = _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Giám sát an toàn', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Trạng thái khí ga và lửa gần nhất trong 7 ngày',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          _Status(
            label: recentAlerts > 0
                ? '$recentAlerts tín hiệu nguy hiểm vừa ghi nhận'
                : alerts.isNotEmpty
                ? '${alerts.length} tín hiệu cũ cần kiểm tra'
                : signals.isEmpty
                ? 'Chưa có trạng thái cảm biến'
                : 'Chưa ghi nhận tín hiệu nguy hiểm mới',
            color: recentAlerts > 0
                ? colors.error
                : (alerts.isNotEmpty || signals.isEmpty)
                ? warning
                : colors.primary,
            icon: recentAlerts > 0
                ? Icons.warning_amber_rounded
                : Icons.shield_outlined,
          ),
          const SizedBox(height: 6),
          for (final signal in alerts.take(3))
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(Icons.warning_amber_rounded, color: warning),
              title: Text(_entity(signal['entity'])),
              subtitle: Text(
                '${signal['device_id']}\n${_date(signal['occurred_at'])}',
              ),
            ),
          if (alerts.length > 3)
            Text('Còn ${alerts.length - 3} tín hiệu trong dữ liệu trạng thái.'),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _showSafety,
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: const Text('Xem nhật ký cảnh báo'),
          ),
        ],
      ),
    );

    final events = _rows(data, 'events');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Dữ liệu lúc ${_date(reference)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (nodes.length > fresh)
              TextButton.icon(
                onPressed: () {
                  _deviceSearch.clear();
                  _stale = true;
                  _select(_Tab.devices);
                },
                icon: Icon(
                  Icons.sensors_off_outlined,
                  size: 18,
                  color: warning,
                ),
                label: Text('${nodes.length - fresh} ESP32 cần kiểm tra'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, size) {
            final columns = size.maxWidth >= 760
                ? 4
                : size.maxWidth >= 280
                ? 2
                : 1;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final metric in metrics)
                  SizedBox(
                    width: (size.maxWidth - (columns - 1) * 12) / columns,
                    child: metric,
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, size) {
            final chart = _Traffic(buckets: _rows(data, 'hourly'));
            if (size.maxWidth < 780) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [safety, const SizedBox(height: 12), chart],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: chart),
                const SizedBox(width: 14),
                Expanded(flex: 3, child: safety),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text('Hoạt động gần đây', style: theme.textTheme.titleLarge),
                  TextButton(
                    onPressed: () => _showSafety(alertsOnly: false),
                    child: const Text('Xem tất cả sự kiện'),
                  ),
                ],
              ),
              if (events.isEmpty) const Text('Chưa có sự kiện để hiển thị.'),
              for (final event in events.take(4)) _eventRow(context, event),
            ],
          ),
        ),
      ],
    );
  }

  Widget _devices(BuildContext context, _Json data) {
    final reference = data['generated_at'];
    final query = _deviceSearch.text.trim().toLowerCase();
    final all = _nodes(data);
    final nodes = all
        .where(
          (node) =>
              '${node['device_id']}'.toLowerCase().contains(query) &&
              (!_stale || !_fresh(node['last_seen'], reference)),
        )
        .toList();
    final colors = Theme.of(context).colorScheme;
    Widget status(_Json node) {
      final seen = node['last_seen'];
      if (seen == null) {
        return _Status(
          label: 'Chưa có dữ liệu',
          color: colors.onSurfaceVariant,
        );
      }
      return _fresh(seen, reference)
          ? _Status(label: 'Vừa gửi dữ liệu', color: colors.primary)
          : _Status(
              label: 'Chưa gửi trong 2 phút',
              color: adminWarningColor(colors),
            );
    }

    String climate(_Json node) {
      final readings = node['climate'] as _Json?;
      if (readings == null) return '—';
      final temperature = readings['temperature'];
      final humidity = readings['humidity'];
      return '${temperature == null ? '—' : '$temperature °C'} · ${humidity == null ? '—' : '$humidity%'}';
    }

    void details(_Json node) {
      final readings = node['climate'] as _Json?;
      _details(context, '${node['device_id']}', [
        (
          'Trạng thái',
          node['last_seen'] == null
              ? 'Chưa có dữ liệu gần đây'
              : _fresh(node['last_seen'], reference)
              ? 'Vừa gửi dữ liệu'
              : 'Chưa gửi trong 2 phút',
        ),
        ('Nhận dữ liệu lần cuối', _date(node['last_seen'])),
        ('Bản tin MQTT trong 24 giờ', '${node['messages_today'] ?? 0}'),
        if (readings != null) ...[
          ('Nhiệt độ và độ ẩm', climate(node)),
          ('Thời điểm đo', _date(readings['recorded_at'])),
        ],
      ]);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 270,
              child: TextField(
                controller: _deviceSearch,
                decoration: const InputDecoration(
                  labelText: 'Tìm mã ESP32',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => _update(() {}),
              ),
            ),
            FilterChip(
              label: const Text('Cần kiểm tra kết nối'),
              selected: _stale,
              onSelected: (value) => _update(() => _stale = value),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${nodes.length} / ${all.length} ESP32 · ${_house == null ? 'Đã gửi dữ liệu trong 7 ngày qua' : 'Theo phạm vi nhà đang xem'} · Dữ liệu lúc ${_date(reference)}',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        if (nodes.isEmpty)
          const _Panel(child: Text('Không có ESP32 phù hợp.'))
        else
          LayoutBuilder(
            builder: (context, size) {
              if (size.maxWidth >= 740) {
                return _DataTable(
                  headers: const [
                    'Mã ESP32',
                    'Kết nối',
                    'Lần nhận cuối',
                    'MQTT / 24h',
                    'Nhiệt độ · Độ ẩm',
                    '',
                  ],
                  widths: const [2.4, 1.8, 1.6, .9, 1.4, .5],
                  rows: [
                    for (final node in nodes)
                      [
                        Text('${node['device_id']}'),
                        status(node),
                        Text(_date(node['last_seen'])),
                        Text('${node['messages_today'] ?? 0}'),
                        Text(climate(node)),
                        IconButton(
                          tooltip: 'Chi tiết ${node['device_id']}',
                          onPressed: () => details(node),
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                  ],
                );
              }
              return _Panel(
                child: Column(
                  children: [
                    for (final node in nodes)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.developer_board_outlined,
                          color: colors.primary,
                        ),
                        title: Text('${node['device_id']}'),
                        subtitle: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              status(node),
                              const SizedBox(height: 4),
                              Text(
                                '${_date(node['last_seen'])} · ${climate(node)}',
                              ),
                            ],
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => details(node),
                      ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _events(BuildContext context, _Json data) {
    final reference = DateTime.tryParse('${data['generated_at']}');
    final cutoff = _eventHours == 0
        ? null
        : reference?.subtract(Duration(hours: _eventHours));
    final query = _eventSearch.text.trim().toLowerCase();
    final events = _rows(data, 'events').where((event) {
      if (_eventKind.isNotEmpty && event['kind'] != _eventKind) return false;
      if (_alerts && (event['kind'] != 'safety' || event['state'] != true)) {
        return false;
      }
      final date = DateTime.tryParse('${event['occurred_at']}');
      if (cutoff != null && (date == null || date.isBefore(cutoff))) {
        return false;
      }
      return _eventTitle(event).toLowerCase().contains(query) ||
          '${event['device_id']}'.toLowerCase().contains(query);
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Hiển thị tối đa 100 sự kiện gần nhất từ Supabase.'),
        const SizedBox(height: 10),
        TextField(
          controller: _eventSearch,
          decoration: const InputDecoration(
            labelText: 'Tìm sự kiện hoặc mã ESP32',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (_) => _update(() => _eventLimit = 20),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: DropdownButton<int>(
            value: _eventHours,
            items: const [
              DropdownMenuItem(value: 0, child: Text('Mọi thời điểm')),
              DropdownMenuItem(value: 1, child: Text('1 giờ gần nhất')),
              DropdownMenuItem(value: 24, child: Text('24 giờ gần nhất')),
              DropdownMenuItem(value: 168, child: Text('7 ngày gần nhất')),
            ],
            onChanged: (value) => _update(() {
              _eventHours = value ?? 0;
              _eventLimit = 20;
            }),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (kind, label) in [
              ('', 'Tất cả'),
              ('safety', 'An toàn'),
              ('access', 'Ra vào'),
              ('state', 'Thiết bị'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: !_alerts && _eventKind == kind,
                onSelected: (_) => _update(() {
                  _eventKind = kind;
                  _alerts = false;
                  _eventLimit = 20;
                }),
              ),
            FilterChip(
              label: const Text('Chỉ cảnh báo'),
              selected: _alerts,
              onSelected: (value) => _update(() {
                _alerts = value;
                _eventKind = value ? 'safety' : '';
                _eventLimit = 20;
              }),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Panel(
          child: events.isEmpty
              ? const Text('Không có sự kiện phù hợp.')
              : Column(
                  children: [
                    for (final event in events.take(_eventLimit))
                      _eventRow(context, event),
                    if (events.length > _eventLimit)
                      TextButton(
                        onPressed: () => _update(() => _eventLimit += 20),
                        child: const Text('Xem thêm'),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _accounts(BuildContext context, _Json data) {
    final rows = _rows(data, 'rows');
    final total = (data['total'] as num?)?.toInt() ?? 0;
    final colors = Theme.of(context).colorScheme;
    void search(String value) {
      _accountQuery = value.trim();
      _offset = 0;
      _reload();
    }

    Widget role(_Json account) => _Status(
      label: account['is_admin'] == true ? 'Quản trị viên' : 'Thành viên',
      color: account['is_admin'] == true
          ? colors.primary
          : colors.onSurfaceVariant,
      icon: account['is_admin'] == true
          ? Icons.admin_panel_settings_outlined
          : Icons.person_outline,
    );

    Widget? action(_Json account) {
      if (account['is_self'] == true) return null;
      return OutlinedButton(
        onPressed:
            _busy ||
                (account['is_admin'] != true && account['confirmed'] != true)
            ? null
            : () => _changeRole(context, account),
        child: Text(account['is_admin'] == true ? 'Thu hồi' : 'Cấp quyền'),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 360,
            child: TextField(
              controller: _accountSearch,
              maxLength: 100,
              decoration: InputDecoration(
                labelText: 'Tên đăng nhập',
                counterText: '',
                suffixIcon: IconButton(
                  tooltip: 'Tìm tài khoản',
                  onPressed: () => search(_accountSearch.text),
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: search,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '$total tài khoản${_accountQuery.isEmpty ? '' : ' · Kết quả cho “$_accountQuery”'}',
        ),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          const _Panel(child: Text('Không tìm thấy tài khoản phù hợp.'))
        else
          LayoutBuilder(
            builder: (context, size) {
              if (size.maxWidth >= 740) {
                return _DataTable(
                  headers: const [
                    'Tên đăng nhập',
                    'Vai trò',
                    'Kích hoạt',
                    'Đăng nhập gần nhất',
                    'Thao tác',
                  ],
                  widths: const [2, 1.6, 1.15, 1.6, 1.25],
                  rows: [
                    for (final account in rows)
                      [
                        Text(
                          '${account['login']}${account['is_self'] == true ? ' · Bạn' : ''}',
                        ),
                        role(account),
                        Text(
                          account['confirmed'] == true
                              ? 'Đã kích hoạt'
                              : 'Chưa kích hoạt',
                        ),
                        Text(_date(account['last_sign_in_at'])),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: action(account) ?? const Text('—'),
                        ),
                      ],
                  ],
                );
              }
              return _Panel(
                child: Column(
                  children: [
                    for (final account in rows)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${account['login']}${account['is_self'] == true ? ' · Bạn' : ''}',
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            role(account),
                            if (account['confirmed'] != true)
                              const Text('Chưa kích hoạt'),
                            Text(
                              'Đăng nhập ${_date(account['last_sign_in_at'])}',
                            ),
                          ],
                        ),
                        trailing: action(account),
                      ),
                  ],
                ),
              );
            },
          ),
        if (_offset > 0 || total > 20)
          OverflowBar(
            alignment: MainAxisAlignment.end,
            children: [
              Text(
                rows.isEmpty
                    ? '0 / $total'
                    : '${_offset + 1}–${_offset + rows.length} / $total',
              ),
              IconButton(
                tooltip: 'Trang trước',
                onPressed: _offset == 0
                    ? null
                    : () {
                        _offset -= 20;
                        _reload();
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Trang sau',
                onPressed: _offset + 20 >= total
                    ? null
                    : () {
                        _offset += 20;
                        _reload();
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _changeRole(BuildContext context, _Json account) async {
    final admin = account['is_admin'] != true;
    final label = admin ? 'Cấp quyền' : 'Thu hồi';
    final confirmed = await _confirm(
      context,
      '$label quản trị?',
      admin
          ? '${account['login']} sẽ có thể truy cập trang quản trị và phân quyền.'
          : '${account['login']} sẽ mất quyền truy cập trang quản trị.',
      label,
    );
    if (confirmed && context.mounted) {
      await _run(
        context,
        () => _repo.setRole(account['id'] as String, admin),
        success: 'Đã cập nhật quyền quản trị.',
      );
    }
  }

  Widget _eventRow(BuildContext context, _Json event) {
    final colors = Theme.of(context).colorScheme;
    final alert = event['kind'] == 'safety' && event['state'] == true;
    final icon = switch (event['kind']) {
      'safety' => Icons.shield_outlined,
      'access' => Icons.door_front_door_outlined,
      _ => Icons.toggle_on_outlined,
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: alert ? colors.error : colors.primary),
      title: Text(_eventTitle(event)),
      subtitle: Text('${event['device_id']} · ${_date(event['occurred_at'])}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _details(context, _eventTitle(event), [
        ('ESP32', '${event['device_id']}'),
        ('Ghi nhận lúc', _date(event['occurred_at'])),
        if (event['value'] != null) ('Giá trị', '${event['value']}'),
      ]),
    );
  }

  Widget _audit(BuildContext context, _Json data) {
    final changes = _rows(data, 'audit');
    final query = _auditSearch.text.trim().toLowerCase();
    final matching = changes
        .where(
          (row) =>
              '${row['actor']} ${row['target']}'.toLowerCase().contains(query),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _auditSearch,
          decoration: const InputDecoration(
            labelText: 'Tìm người thực hiện hoặc tài khoản',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (_) => _update(() {}),
        ),
        const SizedBox(height: 10),
        Text(
          '${matching.length} / ${changes.length} mục · Tối đa 50 thay đổi mới nhất',
        ),
        const SizedBox(height: 10),
        _Panel(
          child: matching.isEmpty
              ? Text(
                  changes.isEmpty
                      ? 'Chưa có thay đổi quyền được ghi nhận.'
                      : 'Không có thay đổi phù hợp.',
                )
              : Column(
                  children: [
                    for (final change in matching)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          change['is_admin'] == true
                              ? Icons.person_add_alt
                              : Icons.person_remove_outlined,
                        ),
                        title: Text(
                          '${change['is_admin'] == true ? 'Cấp quyền' : 'Thu hồi'} · ${change['target']}',
                        ),
                        subtitle: Text(
                          '${change['actor']} · ${_date(change['changed_at'])}',
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}

String _entity(Object? value) => switch (value) {
  'light' => 'Đèn phòng',
  'porch_light' => 'Đèn sân',
  'fan' => 'Quạt',
  'door' => 'Cửa chính',
  'fire' => 'Cảm biến lửa',
  'gas' => 'Cảm biến khí ga',
  _ => 'Thiết bị',
};

String _eventTitle(_Json event) {
  final action = switch (event['kind']) {
    'safety' => event['state'] == true ? 'Phát hiện nguy hiểm' : 'Bình thường',
    'access' => switch (event['action']) {
      'opened' => 'Đã mở',
      'closed' => 'Đã đóng',
      'denied' => 'Từ chối truy cập',
      'registered' => 'Đã thêm thẻ RFID',
      'deleted' => 'Đã xóa thẻ RFID',
      'renamed' => 'Đã đổi tên thẻ RFID',
      'enroll_expired' => 'Hết thời gian thêm thẻ',
      'security_alarm' => 'Cảnh báo an ninh',
      'security_cleared' => 'Đã xóa cảnh báo',
      _ => 'Sự kiện ra vào',
    },
    _ when event['state'] == null => 'Chưa rõ trạng thái',
    _ when event['entity'] == 'door' => event['state'] == true ? 'Mở' : 'Đóng',
    _ => event['state'] == true ? 'Bật' : 'Tắt',
  };
  return '${_entity(event['entity'])} · $action';
}

void _details(
  BuildContext context,
  String title,
  List<(String, String)> fields,
) {
  showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (label, value) in fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SelectableText('$label\n$value'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Đóng'),
        ),
      ],
    ),
  );
}

class _Traffic extends StatefulWidget {
  const _Traffic({required this.buckets});
  final List<_Json> buckets;

  @override
  State<_Traffic> createState() => _TrafficState();
}

class _TrafficState extends State<_Traffic> {
  bool _alerts = false;
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = _alerts
        ? adminWarningColor(theme.colorScheme)
        : theme.colorScheme.primary;
    final unit = _alerts ? 'cảnh báo' : 'bản tin';
    final values = [
      for (final bucket in widget.buckets)
        (bucket[_alerts ? 'alerts' : 'messages'] as num?)?.toInt() ?? 0,
    ];
    final max = values.fold(0, (max, value) => value > max ? value : max);
    final ceiling = max == 0 ? 2 : ((max + 1) ~/ 2) * 2;
    final axisColor = theme.colorScheme.outlineVariant;
    final axisStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final selected = _selected;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Lưu lượng và cảnh báo', style: theme.textTheme.titleLarge),
          Text(
            'Giờ hiện tại và 23 khung giờ trước',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final (alerts, label) in [
                (false, 'MQTT'),
                (true, 'Cảnh báo'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _alerts == alerts,
                  onSelected: (_) => setState(() {
                    _alerts = alerts;
                    _selected = null;
                  }),
                ),
            ],
          ),
          if (values.isEmpty)
            const Text('Chưa có dữ liệu theo giờ.')
          else ...[
            Text(
              selected == null || selected >= values.length
                  ? 'Tổng ${values.fold(0, (sum, value) => sum + value)} $unit'
                  : '${_date(widget.buckets[selected]['bucket'])} · ${values[selected]} $unit',
              style: TextStyle(color: accent, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 138,
              child: Row(
                children: [
                  SizedBox(
                    width: 42,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final tick in [ceiling, ceiling ~/ 2, 0])
                          Text(
                            '$tick',
                            style: axisStyle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (var i = 0; i < 3; i++)
                              Divider(height: 1, color: axisColor),
                          ],
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < values.length; i++)
                              Expanded(
                                child: Tooltip(
                                  message:
                                      '${_date(widget.buckets[i]['bucket'])} · ${values[i]} $unit',
                                  child: InkWell(
                                    onTap: () => setState(
                                      () =>
                                          _selected = selected == i ? null : i,
                                    ),
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: FractionallySizedBox(
                                        widthFactor: .68,
                                        heightFactor: values[i] == 0
                                            ? .01
                                            : values[i] / ceiling,
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: accent.withValues(
                                              alpha:
                                                  selected == null ||
                                                      selected == i
                                                  ? 1
                                                  : .4,
                                            ),
                                            borderRadius:
                                                const BorderRadius.vertical(
                                                  top: Radius.circular(3),
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 42, top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final index in {
                    0,
                    widget.buckets.length ~/ 2,
                    widget.buckets.length - 1,
                  })
                    Text(
                      _hourLabel(widget.buckets[index]['bucket']),
                      style: axisStyle,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _hourLabel(Object? timestamp) {
    final date = DateTime.tryParse('$timestamp')?.toLocal();
    if (date == null) return '—';
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }
}
