part of 'admin_console.dart';

class _House {
  _House(_Json data)
    : raw = data,
      id = data['id'] as String,
      revision = data['revision'] as String?,
      login = data['login'] as String,
      locked = data['locked'] == true,
      devices = (data['device_count'] as num?)?.toInt(),
      nodes = (data['nodes'] as List? ?? const []).whereType<String>().toList(),
      members = (data['members'] as List? ?? const [])
          .whereType<String>()
          .toList();

  final String id;
  final String? revision;
  final String login;
  final bool locked;
  final int? devices;
  final List<String> nodes;
  final List<String> members;

  final _Json raw;
  Map get profile => raw['profile'] as Map? ?? const {};
  String get code => 'NH-${id.split('-').first.toUpperCase()}';
  String get name => '${profile['name'] ?? ''}'.trim().isEmpty
      ? 'Nhà của $login'
      : '${profile['name']}';
  final assigned = <_Json>[];
  Object? reference;
  int recent = 0;
  int last = 0;
  final issues = <String>{};
  static const order = [
    'Cảnh báo',
    'Lỗi cảm biến',
    'Mất liên lạc',
    'Thiếu dữ liệu',
    'Chưa gán ESP32',
    'Bảo trì',
    'Bình thường',
  ];
  String get status =>
      order.firstWhere(issues.contains, orElse: () => order.last);
  bool get problem => order.indexOf(status) < 5;
  void assess(Object? now) {
    reference = now ?? DateTime.now().toUtc().toIso8601String();
    if (nodes.isEmpty) issues.add(order[4]);
    if (nodes.length != assigned.length) issues.add(order[3]);
    for (final n in assigned) {
      final stamp = DateTime.tryParse('${n['last_seen']}');
      if (stamp != null && stamp.millisecondsSinceEpoch > last) {
        last = stamp.millisecondsSinceEpoch;
      }
      if (_rows(
            n,
            'states',
          ).any((e) => e['kind'] == 'safety' && e['state'] == true) ||
          _channel(n, 'esp32/device/state')?['door_alarm'] == true) {
        issues.add(order.first);
      }
      if (n['servicing_since'] != null) issues.add(order[5]);
      if (stamp == null) {
        issues.add(order[3]);
        continue;
      }
      if (!_fresh(n['last_seen'], reference)) {
        issues.add(order[2]);
        continue;
      }
      recent++;
      if (n['channels'] == null) issues.add(order[3]);
      final expected = n['sensor_topics'] as List?;
      for (final topic in _sensorTopics) {
        if (expected != null && !expected.contains(topic)) continue;
        final ch = _channel(n, topic);
        if (ch?['last_seen'] == null) {
          if (expected != null) issues.add(order[3]);
        } else if (_sensorChannelIssue(ch!, reference) != null) {
          issues.add(order[1]);
        }
      }
    }
  }

  int get people => members.length + 1;
  bool matches(String term) => [
    login,
    name,
    code,
    id,
    "${profile['area'] ?? ''}",
    ...members,
    ...nodes,
  ].any((value) => _searchText(value).contains(term));
}

extension _HouseManagement on _AdminConsoleState {
  void _openHouseDirectory(String login) {
    _houseSearch.text = login;
    _locked = null;
    _houseFilter = 'Tất cả';
    _housePage = 0;
    _select(_Tab.houses);
  }

  Future<void> _assignFromDevice(BuildContext context, String deviceId) async {
    _Json? result;
    await _run(context, () async {
      result = await _repo.homes();
    }, refresh: false);
    if (!context.mounted || _tab != _Tab.devices || result == null) return;
    final directory = result!;
    final inventory = _rows(directory, 'nodes');
    final canAssign =
        directory['read_only'] != true &&
        inventory.any(
          (node) => node['device_id'] == deviceId && node['home_id'] == null,
        );
    final houses = _rows(
      directory,
      'homes',
    ).map(_House.new).where((house) => !house.locked).toList();
    var query = '';
    final selected = await showDialog<_House>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) {
          final matches = houses.where((house) => house.matches(query));
          return AlertDialog(
            title: const Text('Chọn nhà để gán ESP32'),
            scrollable: true,
            content: SizedBox(
              width: 440,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(deviceId),
                  const SizedBox(height: 12),
                  if (!canAssign)
                    const Text(
                      'ESP32 không còn khả dụng để gán. Kiểm tra cấu hình hiện tại trong danh sách nhà.',
                    )
                  else if (houses.isEmpty)
                    const Text('Cần một nhà đã tạo và chưa khóa để gán ESP32.')
                  else ...[
                    TextField(
                      decoration: const InputDecoration(
                        labelText: 'Tên chủ nhà',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) =>
                          update(() => query = _searchText(value)),
                    ),
                    if (matches.isEmpty)
                      const ListTile(
                        title: Text('Không tìm thấy nhà phù hợp.'),
                      ),
                    for (final house in matches)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(house.name),
                        subtitle: Text('${house.nodes.length} ESP32 đang gán'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.pop(dialog, house),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Đóng'),
              ),
            ],
          );
        },
      ),
    );
    if (selected != null && context.mounted) {
      await _editHouse(
        context,
        inventory,
        house: selected,
        selectedDevice: deviceId,
      );
    }
  }

  Widget _unassignedHouse(BuildContext context, _House house) {
    final theme = Theme.of(context);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _IconTile(
            icon: Icons.developer_board_outlined,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text('Nhà chưa được gán ESP32', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(
            'Gán ESP32 đang gửi dữ liệu để xem MQTT, cảm biến và sự kiện của ${house.name}.',
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : () => _assignHouseDevice(context, house),
            icon: const Icon(Icons.add_link),
            label: const Text('Gán ESP32'),
          ),
        ],
      ),
    );
  }

  Future<void> _assignHouseDevice(BuildContext context, _House selected) async {
    _Json? result;
    await _run(context, () async {
      result = await _repo.homes();
    }, refresh: false);
    final directory = result;
    if (directory == null || !context.mounted || _house?.id != selected.id) {
      return;
    }
    final matches = _rows(
      directory,
      'homes',
    ).where((row) => row['id'] == selected.id);
    if (matches.isEmpty || matches.first['locked'] == true) {
      _setHouse(null);
      return;
    }
    final house = _House(matches.first);
    if (house.nodes.isNotEmpty) {
      _setHouse(house);
      return;
    }
    final inventory = _rows(directory, 'nodes');
    if (!inventory.any(
      (node) => node['home_id'] == null && node['device_id'] is String,
    )) {
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Chưa có ESP32 để gán'),
          content: Text(
            inventory.isEmpty
                ? 'Supabase chưa có bản tin từ ESP32. Kiểm tra ESP32 và bộ thu MQTT.'
                : 'Các ESP32 đã được gán cho nhà khác. Kiểm tra danh sách nhà trước khi chuyển thiết bị.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Đóng'),
            ),
          ],
        ),
      );
      return;
    }
    final saved = await _editHouse(
      context,
      inventory,
      house: house,
      assignOnly: true,
    );
    if (!saved || !context.mounted || _house?.id != selected.id) return;
    await _run(context, () async {
      final updated = await _repo.homes();
      if (!mounted || _house?.id != selected.id) return;
      final refreshed = _rows(
        updated,
        'homes',
      ).where((row) => row['id'] == selected.id);
      _setHouse(refreshed.isEmpty ? null : _House(refreshed.first));
    }, refresh: false);
  }

  Future<void> _showInventory(
    BuildContext context,
    _House house,
    List<_Json>? nodes,
  ) {
    const devices = {
      'light': 'Đèn phòng',
      'fan': 'Quạt',
      'porch_light': 'Đèn sân',
      'door': 'Cửa chính',
    };
    const sensors = {
      'gas': 'Cảm biến ga',
      'fire': 'Cảm biến lửa',
      'dht22': 'DHT22 · nhiệt độ và độ ẩm',
      'bh1750': 'BH1750 · ánh sáng',
    };
    return showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: const Text('Thiết bị và cảm biến'),
        content: SizedBox(
          width: 440,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${house.name} · ${house.devices} mục'),
              if (nodes == null)
                const Text(
                  'Máy chủ chưa cung cấp đủ danh sách. Cập nhật '
                  'SUPABASE_ADMIN.sql trên Supabase rồi tải lại tab Nhà.',
                )
              else if (nodes.isEmpty)
                const Text('Nhà chưa được gán ESP32.'),
              for (final node in nodes ?? const <_Json>[]) ...[
                const Divider(height: 24),
                SelectableText(
                  '${node['device_id']}',
                  style: Theme.of(dialog).textTheme.titleSmall,
                ),
                if (node['servicing_since'] != null)
                  Text(
                    "Bảo trì · ${node['technician'] ?? 'Chưa phân công'} · Hạn ${_dateTime(node['due_at'])}",
                  ),
                if (!house.locked &&
                    _channel(node, 'esp32/device/state')?['door_alarm'] == true)
                  const Text('Mẫu gần nhất báo động cửa'),
                if (!house.locked && node['channels'] != null)
                  TextButton(
                    onPressed: () => _showDeviceDetails(
                      dialog,
                      {...node, 'home_login': house.login},
                      house.reference,
                      _climateSummary(node, house.reference),
                    ),
                    child: const Text('Chẩn đoán ESP32'),
                  ),
                if ((node['entities'] as List).isEmpty)
                  const Text('Chưa ghi nhận thiết bị hoặc cảm biến.'),
                for (final (title, labels) in [
                  ('Thiết bị', devices),
                  ('Cảm biến', sensors),
                ])
                  if (labels.keys.any((node['entities'] as List).contains)) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 4),
                      child: Text(
                        title,
                        style: Theme.of(dialog).textTheme.labelLarge,
                      ),
                    ),
                    for (final entry in labels.entries)
                      if ((node['entities'] as List).contains(entry.key))
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(entry.value),
                            if (!house.locked) ...[
                              for (final e in _rows(
                                node,
                                'states',
                              ).where((e) => e['entity'] == entry.key))
                                Text(
                                  '${_eventTitle(e)} · ${_dateTime(e['occurred_at'])}${_fresh(e['occurred_at'], house.reference) ? '' : ' · Mẫu cũ'}',
                                  style: Theme.of(dialog).textTheme.bodySmall,
                                ),
                              if (entry.key == 'dht22')
                                Text(_climateSummary(node, house.reference)),
                              if (entry.key == 'bh1750')
                                if (_channel(node, 'esp32/bh1750/data')
                                    case final _Json ch)
                                  Text(
                                    "${ch['lux'] ?? '—'} lx · ${_dateTime(ch['last_seen'])}",
                                  ),
                            ],
                          ],
                        ),
                  ],
              ],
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

  Widget _houses(BuildContext context, _Json data) {
    const pageSize = 10;
    final inventory = _rows(data, 'nodes');
    final readOnly = data['read_only'] == true;
    final houses = _rows(data, 'homes').map(_House.new).toList();
    final search = _searchText(_houseSearch.text);
    final byId = {for (final h in houses) h.id: h};
    for (final n in inventory) {
      byId[n['home_id']]?.assigned.add(n);
    }
    for (final h in houses) {
      h.assess(data['generated_at']);
    }
    final visible =
        houses
            .where(
              (h) =>
                  h.matches(search) &&
                  (_locked == null || h.locked == _locked) &&
                  (_houseFilter == 'Tất cả' ||
                      (_houseFilter == 'Cần kiểm tra'
                          ? h.problem
                          : h.issues.contains(_houseFilter) ||
                                h.status == _houseFilter)),
            )
            .toList()
          ..sort((a, b) {
            final name = _searchText(a.name).compareTo(_searchText(b.name));
            final result = switch (_houseSort) {
              'Tên A–Z' => name,
              'Tên Z–A' => -name,
              'Mới tạo' => '${b.raw['created_at'] ?? ''}'.compareTo(
                '${a.raw['created_at'] ?? ''}',
              ),
              'Nhiều ESP32' => b.nodes.length.compareTo(a.nodes.length),
              'Liên lạc gần nhất' => b.last.compareTo(a.last),
              _ =>
                _House.order
                    .indexOf(a.status)
                    .compareTo(_House.order.indexOf(b.status)),
            };
            return result == 0 ? name : result;
          });
    Widget select(
      String value,
      List<String> choices,
      ValueChanged<String> change,
    ) => DropdownButton<String>(
      isExpanded: MediaQuery.sizeOf(context).width < 600,
      value: value,
      items: [
        for (final v in choices) DropdownMenuItem(value: v, child: Text(v)),
      ],
      onChanged: (v) => _update(() {
        _housePage = 0;
        change(v!);
      }),
    );
    final lastPage = visible.isEmpty ? 0 : (visible.length - 1) ~/ pageSize;
    final page = _housePage.clamp(0, lastPage);
    final results = visible.skip(page * pageSize).take(pageSize).toList();
    final colors = Theme.of(context).colorScheme;
    final lockedCount = houses.where((house) => house.locked).length;
    final unassigned = inventory
        .where((node) => node['home_id'] == null)
        .length;

    Widget status(_House house) => _Status(
      label: house.status,
      icon: house.problem
          ? Icons.warning_amber
          : house.issues.isEmpty
          ? Icons.check_circle_outline
          : Icons.build_outlined,
      color: house.status == 'Cảnh báo'
          ? colors.error
          : house.problem
          ? adminWarningColor(colors)
          : house.issues.isEmpty
          ? adminSuccessColor(colors)
          : colors.primary,
    );

    Widget houseLink(_House house) => TextButton(
      onPressed: () =>
          _showHouseDetails(context, house, inventory, readOnly: readOnly),
      style: TextButton.styleFrom(alignment: Alignment.centerLeft),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (house.locked) _houseStatus(house, colors),
          Text(house.name, textAlign: TextAlign.start),
          Text(
            [
              house.code,
              if (house.profile['name']?.toString().trim().isNotEmpty == true)
                house.login,
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );

    Widget deviceLink(_House house, String label) => TextButton(
      onPressed: house.locked || _busy || readOnly || house.nodes.isEmpty
          ? null
          : () => _setHouse(house, tab: _Tab.devices),
      child: Text(label),
    );

    Widget inventoryLink(_House house, String label) {
      if (house.devices == null) return Text(label);
      final nodes = house.assigned;
      final hasDetails =
          nodes.length == house.nodes.length &&
          nodes.every((node) => node['entities'] is List);
      return TextButton(
        key: ValueKey('inventory-${house.id}'),
        onPressed: () =>
            _showInventory(context, house, hasDetails ? nodes : null),
        child: Text(label),
      );
    }

    Widget peopleLink(_House house, String label) => TextButton(
      onPressed: () =>
          _showHouseDetails(context, house, inventory, readOnly: readOnly),
      child: Text(label),
    );

    Widget actions(_House house) => Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (house.locked)
          TextButton(
            onPressed: () => _showHouseDetails(
              context,
              house,
              inventory,
              readOnly: readOnly,
            ),
            child: const Text('Chi tiết'),
          )
        else if (data['profiles_ready'] == true &&
            house.nodes.isEmpty &&
            !readOnly)
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    final saved = await _editHouse(
                      context,
                      inventory,
                      house: house,
                      assignOnly: true,
                    );
                    if (saved && mounted) _reload();
                  },
            child: const Text('Gán ESP32'),
          )
        else
          TextButton(
            onPressed: _busy
                ? null
                : () => _setHouse(house, readOnly: readOnly),
            child: const Text('Xem vận hành'),
          ),
        if (!readOnly)
          PopupMenuButton<String>(
            enabled: !_busy,
            tooltip: 'Thao tác nhà',
            onSelected: (action) async {
              if (action == 'edit') {
                await _editHouse(context, inventory, house: house);
              } else if (action == 'operations') {
                _setHouse(house);
              } else {
                await _changeHouse(context, house, action);
              }
            },
            itemBuilder: (_) => [
              if (!house.locked)
                const PopupMenuItem(value: 'edit', child: Text('Cấu hình')),
              if (!house.locked && house.status == 'Cảnh báo')
                const PopupMenuItem(
                  value: 'operations',
                  child: Text('Xem vận hành'),
                ),
              PopupMenuItem(
                value: house.locked ? 'unlock' : 'lock',
                child: Text(house.locked ? 'Mở khóa' : 'Khóa nhà'),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Text('Xóa nhà', style: TextStyle(color: colors.error)),
              ),
            ],
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AdaptiveGrid(
          maxColumns: MediaQuery.sizeOf(context).width < 600 ? 2 : 4,
          minWidth: 115,
          children: [
            for (final (label, count, icon, color) in [
              (
                'Tổng số nhà',
                houses.length,
                Icons.home_work_outlined,
                colors.primary,
              ),
              (
                'Bình thường',
                houses.where((h) => h.issues.isEmpty).length,
                Icons.check_circle_outline,
                adminSuccessColor(colors),
              ),
              (
                'Cần kiểm tra',
                houses.where((h) => h.problem).length,
                Icons.warning_amber,
                adminWarningColor(colors),
              ),
              (
                'Đã khóa',
                lockedCount,
                Icons.lock_outline,
                colors.onSurfaceVariant,
              ),
            ])
              _Metric(
                label: label,
                value: '$count',
                icon: icon,
                color: color,
                onTap: () => _update(() {
                  _houseSearch.clear();
                  _housePage = 0;
                  _locked = label == 'Đã khóa' ? true : null;
                  _houseFilter = ['Bình thường', 'Cần kiểm tra'].contains(label)
                      ? label
                      : 'Tất cả';
                }),
              ),
          ],
        ),
        if (!readOnly && unassigned > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _openDeviceFilter(unassigned: true),
              icon: const Icon(Icons.link_off),
              label: Text('$unassigned ESP32 chưa gán'),
            ),
          ),
        const SizedBox(height: 14),
        if (readOnly)
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: _Panel(
              child: Text(
                'Chế độ chỉ xem. Cập nhật SUPABASE_ADMIN.sql để quản lý nhà.',
              ),
            ),
          ),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 340,
              child: _AdminSearch(
                controller: _houseSearch,
                label: 'Nhà, tài khoản, ESP32',
                onChanged: (_) => _update(() => _housePage = 0),
              ),
            ),
            DropdownButton<String>(
              isExpanded: MediaQuery.sizeOf(context).width < 600,
              value: switch (_locked) {
                true => 'locked',
                false => 'open',
                null => 'all',
              },
              items: const [
                DropdownMenuItem(value: 'all', child: Text('Mọi chế độ khóa')),
                DropdownMenuItem(value: 'open', child: Text('Chưa khóa')),
                DropdownMenuItem(value: 'locked', child: Text('Đã khóa')),
              ],
              onChanged: (value) => _update(() {
                _housePage = 0;
                _locked = switch (value) {
                  'locked' => true,
                  'open' => false,
                  _ => null,
                };
              }),
            ),
            select(_houseFilter, [
              'Tất cả',
              'Cần kiểm tra',
              ..._House.order,
            ], (v) => _houseFilter = v),
            select(_houseSort, [
              'Ưu tiên xử lý',
              'Tên A–Z',
              'Tên Z–A',
              'Mới tạo',
              'Nhiều ESP32',
              'Liên lạc gần nhất',
            ], (v) => _houseSort = v),
            FilledButton.icon(
              onPressed: _busy || readOnly
                  ? null
                  : () => _editHouse(
                      context,
                      inventory,
                      guided: data['profiles_ready'] == true,
                    ),
              icon: const Icon(Icons.add),
              label: const Text('Thêm nhà'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (results.isEmpty)
          _EmptyState(
            icon: Icons.home_work_outlined,
            message: houses.isEmpty
                ? 'Chưa có nhà nào.'
                : 'Không tìm thấy nhà phù hợp.',
            action: houses.isEmpty
                ? null
                : TextButton(
                    onPressed: () => _update(() {
                      _houseSearch.clear();
                      _locked = null;
                      _houseFilter = 'Tất cả';
                      _housePage = 0;
                    }),
                    child: const Text('Xóa bộ lọc nhà'),
                  ),
          )
        else
          LayoutBuilder(
            builder: (context, size) {
              if (size.maxWidth >= 760) {
                return _DataTable(
                  headers: const [
                    'Nhà',
                    'Vận hành',
                    'Thiết bị / cảm biến',
                    'ESP32 ≤ 2 phút / tổng',
                    'Tài khoản trong nhà',
                    'Thao tác',
                  ],
                  widths: const [2.2, 1.9, 1.1, 1, 1, 2.2],
                  rows: [
                    for (final house in results)
                      [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: houseLink(house),
                        ),
                        status(house),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: inventoryLink(
                            house,
                            '${house.devices ?? '—'}',
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: deviceLink(
                            house,
                            '${house.recent}/${house.nodes.length}',
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: peopleLink(house, '${house.people}'),
                        ),
                        actions(house),
                      ],
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final house in results)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _IconTile(
                                  icon: Icons.home_work_outlined,
                                  color: colors.primary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: houseLink(house),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            status(house),
                            const SizedBox(height: 8),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                inventoryLink(
                                  house,
                                  house.devices == null
                                      ? 'Chưa có số liệu thiết bị/cảm biến'
                                      : '${house.devices} thiết bị/cảm biến',
                                ),
                                deviceLink(
                                  house,
                                  '${house.recent}/${house.nodes.length} ESP32 gửi trong 2 phút',
                                ),
                                peopleLink(house, '${house.people} tài khoản'),
                              ],
                            ),
                            const Divider(),
                            actions(house),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        if (results.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              data['includes_environment_sensors'] == true
                  ? 'ESP32 hiển thị số bộ gửi tin trong 2 phút qua trên tổng số đã gán. Nhấn số thiết bị để xem chi tiết. Số tài khoản gồm cả chủ nhà.'
                  : 'Máy chủ chưa cung cấp số đếm có DHT22 và BH1750. Số tài khoản gồm cả chủ nhà.',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
        if (lastPage > 0)
          _pageControls(
            '${page * pageSize + 1}–${page * pageSize + results.length} / ${visible.length} nhà',
            previous: page == 0
                ? null
                : () => _update(() => _housePage = page - 1),
            next: page == lastPage
                ? null
                : () => _update(() => _housePage = page + 1),
          ),
      ],
    );
  }

  Widget _houseStatus(_House house, ColorScheme colors) => _Status(
    label: house.locked ? 'Đã khóa' : 'Chưa khóa',
    color: house.locked ? adminWarningColor(colors) : colors.primary,
    icon: house.locked ? Icons.lock_outline : Icons.lock_open_outlined,
  );

  Future<void> _showHouseDetails(
    BuildContext context,
    _House house,
    List<_Json> inventory, {
    required bool readOnly,
  }) async {
    final nodeById = {for (final node in inventory) node['device_id']: node};
    final (login, device) =
        await showDialog<(String?, String?)>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(house.name),
            scrollable: true,
            content: SizedBox(
              width: 520,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _houseStatus(house, Theme.of(dialog).colorScheme),
                  SelectableText(house.code),
                  if (house.raw['created_at'] != null)
                    Text('Ngày tạo · ${_date(house.raw['created_at'])}'),
                  for (final (k, l) in [
                    ('area', 'Khu vực'),
                    ('phone', 'Liên hệ'),
                    ('notes', 'Ghi chú'),
                  ])
                    if ('${house.profile[k] ?? ''}'.isNotEmpty)
                      Text('$l · ${house.profile[k]}'),
                  if (house.locked && house.raw['lock_reason'] != null)
                    Text('Lý do khóa · ${house.raw['lock_reason']}'),
                  if (house.locked && house.raw['lock_until'] != null)
                    Text('Mở khóa lúc ${_dateTime(house.raw['lock_until'])}'),
                  Text(
                    'Vận hành · ${house.issues.isEmpty ? house.status : house.issues.join(' · ')}',
                  ),
                  if (house.devices != null)
                    TextButton.icon(
                      icon: const Icon(Icons.sensors),
                      onPressed: () => _showInventory(
                        dialog,
                        house,
                        house.assigned.every((n) => n['entities'] is List) &&
                                house.assigned.length == house.nodes.length
                            ? house.assigned
                            : null,
                      ),
                      label: Text('${house.devices} thiết bị và cảm biến'),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    'Tài khoản trong nhà (${house.people})',
                    style: Theme.of(dialog).textTheme.titleMedium,
                  ),
                  for (final (login, isOwner) in [
                    (house.login, true),
                    for (final member in house.members) (member, false),
                  ])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        isOwner ? Icons.key_outlined : Icons.person_outline,
                      ),
                      title: Text(login),
                      subtitle: Text(isOwner ? 'Chủ nhà' : 'Thành viên'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(dialog, (login, null)),
                    ),
                  const Divider(),
                  Text(
                    'ESP32 được gán (${house.nodes.length})',
                    style: Theme.of(dialog).textTheme.titleMedium,
                  ),
                  if (house.nodes.isEmpty)
                    const ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Chưa gán ESP32'),
                    ),
                  for (final id in house.nodes)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.developer_board_outlined),
                      title: Text(id),
                      subtitle: Text(
                        nodeById[id]?['last_seen'] == null
                            ? 'Chưa có bản tin'
                            : 'Bản tin gần nhất ${_date(nodeById[id]?['last_seen'])}',
                      ),
                      trailing: readOnly || house.locked
                          ? null
                          : const Icon(Icons.chevron_right),
                      onTap: readOnly || house.locked
                          ? null
                          : () => Navigator.pop(dialog, (null, id)),
                    ),
                  if (_rows(house.raw, 'history').isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Thay đổi gần đây'),
                      children: [
                        for (final e in _rows(house.raw, 'history'))
                          ListTile(
                            title: Text(
                              '${_auditAction(e['action'])} · ${e['actor'] ?? '—'}',
                            ),
                            subtitle: Text(
                              [
                                _dateTime(e['occurred_at']),
                                if (e['reason'] != null) e['reason'],
                              ].join(' · '),
                            ),
                          ),
                      ],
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
        ) ??
        (null, null);
    if (!context.mounted) return;
    if (login != null) {
      _openAccounts(search: login);
    } else if (device != null) {
      _setHouse(house, tab: _Tab.devices, deviceQuery: device);
    }
  }

  Future<void> _changeHouse(
    BuildContext context,
    _House house,
    String action,
  ) async {
    final label = switch (action) {
      'lock' => 'Khóa nhà',
      'unlock' => 'Mở khóa',
      _ => 'Xóa nhà',
    };
    if (action == 'lock' && house.raw['profile'] != null) {
      var reason = '';
      var hours = 0;
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            scrollable: true,
            title: Text('Khóa nhà · ${house.name}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Tạm dừng xem vận hành và sửa cấu hình nhà trong trang quản trị. Cảnh báo an toàn vẫn được ghi nhận.',
                ),
                TextField(
                  maxLength: 240,
                  decoration: const InputDecoration(labelText: 'Lý do khóa'),
                  onChanged: (v) => update(() => reason = v.trim()),
                ),
                DropdownButton<int>(
                  isExpanded: true,
                  value: hours,
                  items: [
                    for (final h in [0, 1, 24, 168])
                      DropdownMenuItem(
                        value: h,
                        child: Text(h == 0 ? 'Đến khi mở khóa' : '$h giờ'),
                      ),
                  ],
                  onChanged: (h) => update(() => hours = h!),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Hủy'),
              ),
              FilledButton(
                onPressed: reason.isEmpty
                    ? null
                    : () => Navigator.pop(dialog, true),
                child: const Text('Khóa nhà'),
              ),
            ],
          ),
        ),
      );
      if (ok == true && context.mounted) {
        await _run(context, () async {
          await _serviceRequest({
            'action': 'house',
            'operation': 'lock',
            'house': house.id,
            'revision': house.revision,
            'reason': reason,
            'until': hours == 0
                ? null
                : DateTime.now()
                      .toUtc()
                      .add(Duration(hours: hours))
                      .toIso8601String(),
          });
        }, success: 'Đã khóa nhà.');
      }
      return;
    }
    final confirmed = await _confirm(
      context,
      '$label · ${house.name}',
      switch (action) {
        'lock' =>
          'Tạm dừng xem vận hành và cập nhật cấu hình của nhà trong trang quản trị.',
        'unlock' => 'Quản trị viên có thể xem lại dữ liệu vận hành của nhà.',
        _ =>
          'Xóa liên kết của ${house.people} tài khoản và bỏ gán ${house.nodes.length} ESP32. Tài khoản vẫn còn. Lịch sử thiết bị vẫn được lưu.',
      },
      label,
    );
    if (confirmed && context.mounted) {
      await _run(
        context,
        () => _repo.changeHome(house.id, action, revision: house.revision),
        success: 'Đã cập nhật nhà.',
      );
    }
  }

  Future<bool> _editHouse(
    BuildContext context,
    List<_Json> inventory, {
    _House? house,
    bool assignOnly = false,
    bool guided = false,
    String? selectedDevice,
    String? initialOwner,
  }) async {
    final wizard = guided && house == null;
    final enhanced = !assignOnly && (guided || house?.raw['profile'] != null);
    var step = 0;
    final profile = <String, String>{
      for (final key in ['name', 'area', 'phone', 'notes'])
        key: '${house?.profile[key] ?? ''}',
    };
    var owner = house?.login ?? initialOwner ?? '';
    final ownerField = GlobalKey<FormFieldState<String>>();
    final members = {...?house?.members};
    final memberField = GlobalKey<FormFieldState<String>>();
    var memberInput = '';
    Set<String> enteredMembers() => memberInput
        .split(',')
        .map((name) => name.trim().toLowerCase())
        .where((name) => name.isNotEmpty)
        .toSet();
    final nodes = {...?house?.nodes};
    final nodeById = {for (final node in inventory) node['device_id']: node};
    final available = {
      ...nodes,
      for (final node in inventory)
        if (node['home_id'] == null && node['device_id'] is String)
          node['device_id'] as String,
    }.toList()..sort();
    if (selectedDevice != null) nodes.add(selectedDevice);
    if (assignOnly && available.length == 1) nodes.add(available.single);
    bool saving = false;
    String? error;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !saving,
          child: AlertDialog(
            title: Text(
              assignOnly
                  ? 'Gán ESP32 cho ${house!.login}'
                  : house == null
                  ? 'Thêm nhà'
                  : 'Cấu hình ${house.name}',
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (wizard)
                      Text(
                        'Bước ${step + 1}/3 · ${['Thông tin nhà', 'Gán ESP32 (tùy chọn)', 'Kiểm tra trước khi tạo'][step]}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    if (!assignOnly && step == 0) ...[
                      if (enhanced)
                        for (final (key, label, limit) in [
                          ('name', 'Tên nhà', 80),
                          ('area', 'Khu vực', 120),
                          ('phone', 'Điện thoại liên hệ', 30),
                          ('notes', 'Ghi chú quản trị', 500),
                        ])
                          TextFormField(
                            key: ValueKey(key),
                            initialValue: profile[key],
                            enabled: !saving,
                            maxLength: limit,
                            decoration: InputDecoration(
                              labelText: '$label (tùy chọn)',
                              counterText: '',
                            ),
                            onChanged: (v) => profile[key] = v.trim(),
                          ),
                      const SizedBox(height: 6),
                      TextFormField(
                        key: ownerField,
                        enabled: !saving,
                        initialValue: owner,
                        decoration: InputDecoration(
                          labelText: 'Tên đăng nhập chủ nhà',
                          suffixIcon: IconButton(
                            tooltip: 'Chọn chủ nhà',
                            icon: const Icon(Icons.person_search_outlined),
                            onPressed: saving
                                ? null
                                : () async {
                                    final login = await _pickLogin(
                                      context,
                                      owner: true,
                                      excluded: {owner.toLowerCase()},
                                    );
                                    if (login == null || !context.mounted) {
                                      return;
                                    }
                                    update(() {
                                      owner = login;
                                      ownerField.currentState?.didChange(login);
                                      members.remove(login);
                                      error = null;
                                    });
                                  },
                          ),
                        ),
                        onChanged: (value) =>
                            owner = value.trim().toLowerCase(),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Thành viên',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          TextButton.icon(
                            label: const Text('Chọn thành viên'),
                            icon: const Icon(
                              Icons.group_add_outlined,
                              size: 18,
                            ),
                            onPressed: saving
                                ? null
                                : () async {
                                    final login = await _pickLogin(
                                      context,
                                      owner: false,
                                      excluded: {
                                        owner.toLowerCase(),
                                        ...members,
                                        ...enteredMembers(),
                                      },
                                    );
                                    if (login == null || !context.mounted) {
                                      return;
                                    }
                                    update(() {
                                      members.add(login);
                                      error = null;
                                    });
                                  },
                          ),
                        ],
                      ),
                      if (members.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final login in members)
                                InputChip(
                                  label: Text(login),
                                  deleteButtonTooltipMessage:
                                      'Bỏ $login khỏi nhà',
                                  onDeleted: saving
                                      ? null
                                      : () =>
                                            update(() => members.remove(login)),
                                ),
                            ],
                          ),
                        ),
                      Builder(
                        builder: (context) {
                          void add() {
                            final names = enteredMembers()
                              ..remove(owner.toLowerCase());
                            if (names.isEmpty || saving) return;
                            update(() {
                              error = null;
                              members.addAll(names);
                              memberField.currentState?.reset();
                              memberInput = '';
                            });
                          }

                          return TextFormField(
                            key: memberField,
                            initialValue: memberInput,
                            enabled: !saving,
                            decoration: InputDecoration(
                              labelText: 'Tên đăng nhập thành viên',
                              helperText:
                                  'Dùng dấu phẩy để nhập nhiều tài khoản.',
                              suffixIcon: IconButton(
                                tooltip: 'Thêm thành viên',
                                onPressed: saving ? null : add,
                                icon: const Icon(Icons.person_add_alt_outlined),
                              ),
                            ),
                            onChanged: (value) => memberInput = value,
                            onFieldSubmitted: (_) => add(),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (!wizard || step == 1) ...[
                      const Text('ESP32 được gán'),
                      if (available.isEmpty)
                        const Text('Chưa có ESP32 khả dụng.'),
                      for (final id in available)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(id),
                          subtitle: Text(
                            nodeById[id]?['last_seen'] == null
                                ? 'Chưa có bản tin'
                                : 'Nhận lần cuối ${_date(nodeById[id]?['last_seen'])}',
                          ),
                          value: nodes.contains(id),
                          onChanged: saving
                              ? null
                              : (selected) => update(() {
                                  if (selected == true) {
                                    nodes.add(id);
                                  } else {
                                    nodes.remove(id);
                                  }
                                }),
                        ),
                    ],
                    if (step == 2) ...[
                      Text(
                        profile['name']!.isEmpty
                            ? 'Nhà của $owner'
                            : profile['name']!,
                      ),
                      Text('Chủ nhà · $owner'),
                      for (final k in ['area', 'phone', 'notes'])
                        if (profile[k]!.isNotEmpty) Text(profile[k]!),
                      Text(
                        'Thành viên · ${({...members, ...enteredMembers()}..remove(owner.toLowerCase())).join(', ')}',
                      ),
                      Text(
                        nodes.isEmpty
                            ? 'Chưa gán ESP32'
                            : 'ESP32 · ${nodes.join(', ')}',
                      ),
                    ],
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialog),
                child: const Text('Hủy'),
              ),
              if (step > 0)
                TextButton(
                  onPressed: saving
                      ? null
                      : () => update(() {
                          step--;
                          error = null;
                        }),
                  child: const Text('Quay lại'),
                ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (assignOnly && nodes.isEmpty) {
                          update(
                            () => error = 'Chọn ít nhất một ESP32 để gán.',
                          );
                          return;
                        }
                        if (owner.isEmpty) {
                          update(() => error = 'Nhập tên đăng nhập chủ nhà.');
                          return;
                        }
                        if (wizard && step < 2) {
                          update(() {
                            step++;
                            error = null;
                          });
                          return;
                        }
                        final nextMembers = {...members, ...enteredMembers()}
                          ..remove(owner.toLowerCase());
                        if (house != null) {
                          final removed = house.members.where(
                            (login) =>
                                !nextMembers.contains(login) && login != owner,
                          );
                          final detached = house.nodes.where(
                            (id) => !nodes.contains(id),
                          );
                          final changes = [
                            if (house.login != owner)
                              'Đổi chủ nhà từ ${house.login} sang $owner.',
                            if (removed.isNotEmpty)
                              'Bỏ thành viên · ${removed.join(', ')}',
                            if (detached.isNotEmpty)
                              'Bỏ gán ESP32 · ${detached.join(', ')}',
                          ];
                          if (changes.isNotEmpty) {
                            final confirmed = await _confirm(
                              context,
                              'Xác nhận thay đổi nhà',
                              changes.join('\n'),
                              'Lưu thay đổi',
                            );
                            if (!confirmed || !context.mounted) return;
                          }
                        }
                        update(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          if (enhanced) {
                            await _serviceRequest({
                              'action': 'house',
                              'operation': 'save',
                              'house': house?.id,
                              'revision': house?.revision,
                              'login': owner,
                              'members': nextMembers.toList(),
                              'nodes': nodes.toList(),
                              'profile': profile,
                            });
                          } else {
                            await _repo.saveHome(
                              id: house?.id,
                              revision: house?.revision,
                              login: owner,
                              members: nextMembers.toList(),
                              nodes: nodes.toList(),
                            );
                          }
                          if (dialog.mounted) Navigator.pop(dialog, true);
                        } catch (failure) {
                          if (!dialog.mounted) return;
                          update(() {
                            saving = false;
                            error = switch (failure) {
                              PostgrestException(
                                code: '22023',
                                :final message,
                              ) =>
                                message,
                              PostgrestException(code: '23505') =>
                                'Chủ nhà hoặc ESP32 đã được gán.',
                              PostgrestException(code: '40001') =>
                                'Nhà đã thay đổi ở phiên khác. Hãy đóng cửa sổ và tải lại danh sách.',
                              PostgrestException(code: '42501') =>
                                'Tài khoản không còn quyền cập nhật nhà.',
                              _ => 'Chưa lưu được cấu hình. Vui lòng thử lại.',
                            };
                          });
                        }
                      },
                child: Text(
                  saving
                      ? 'Đang lưu…'
                      : wizard && step < 2
                      ? 'Tiếp tục'
                      : 'Lưu',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved == true && mounted && !assignOnly) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(
          content: Text(
            house == null ? 'Đã thêm nhà.' : 'Đã lưu cấu hình nhà.',
          ),
        ),
      );
      _reload();
    }
    return saved == true;
  }
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
