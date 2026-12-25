part of 'admin_console.dart';

bool _fresh(Object? timestamp, Object? reference) {
  final date = DateTime.tryParse('$timestamp');
  final now = DateTime.tryParse('$reference');
  if (date == null || now == null) return false;
  final age = now.difference(date);
  return !age.isNegative && age <= const Duration(minutes: 2);
}

extension _Operations on _AdminConsoleState {
  List<_Json> _nodes(_Json data) {
    final observed = _rows(data, 'devices');
    if (data['inventory_complete'] == true) return observed;
    final observedIds = {for (final node in observed) node['device_id']};
    return [
      ...observed,
      for (final id in _house?.nodes ?? const <String>[])
        if (!observedIds.contains(id)) {'device_id': id},
    ];
  }

  Widget _overview(BuildContext context, _Json data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final house = _house;
    if (house != null) return _houseOverview(context, data, house);
    final reference = data['generated_at'];
    final nodes = _nodes(data);
    final health = <_DeviceHealth, int>{};
    for (final node in nodes) {
      final status = _DeviceHealth.from(node['last_seen'], reference);
      health.update(status, (count) => count + 1, ifAbsent: () => 1);
    }
    final fresh = health[_DeviceHealth.fresh] ?? 0;
    final info = colors.brightness == Brightness.dark
        ? const Color(0xFF38BDF8)
        : const Color(0xFF0369A1);
    final violet = colors.brightness == Brightness.dark
        ? const Color(0xFFA78BFA)
        : const Color(0xFF6D28D9);
    final warning = adminWarningColor(colors);
    final summary = data['operations'] as _Json? ?? {};
    final metrics = [
      _Metric(
        icon: Icons.home_work_outlined,
        color: info,
        label: 'Tổng số nhà',
        value: '${summary['houses'] ?? '—'}',
        actionLabel: '${summary['locked'] ?? '—'} đã khóa · Xem nhà',
        onTap: () => _openHouseDirectory(''),
      ),
      _Metric(
        icon: Icons.people_outline,
        color: violet,
        label: 'Tổng tài khoản',
        value: '${data['accounts_total'] ?? '—'}',
        actionLabel:
            data['accounts_total'] is num && data['admins_total'] is num
            ? '${data['accounts_total'] - data['admins_total']} người dùng · ${data['admins_total']} admin'
            : 'Xem tài khoản',
        onTap: _openAccounts,
      ),
      _Metric(
        icon: Icons.sensors,
        color: info,
        label: 'Thiết bị và cảm biến',
        value: summary.isEmpty
            ? '—'
            : '${summary['devices'] + summary['sensors']}',
        actionLabel: summary.isEmpty
            ? 'Xem theo nhà'
            : '${summary['devices']} thiết bị · ${summary['sensors']} cảm biến',
        onTap: () => _openHouseDirectory(''),
      ),
      _Metric(
        icon: Icons.developer_board_outlined,
        color: nodes.isEmpty
            ? colors.outline
            : fresh == nodes.length
            ? adminSuccessColor(colors)
            : warning,
        label: 'ESP32 gửi trong 2 phút',
        value: '$fresh / ${nodes.length}',
        actionLabel: fresh == nodes.length
            ? 'Xem danh sách ESP32'
            : '${nodes.length - fresh} chưa có mẫu mới',
        onTap: _openDeviceFilter,
      ),
    ];

    final recentActivity =
        (data['recent_admin'] is List
                ? _rows(data, 'recent_admin')
                : _rows(summary, 'activity'))
            .where(_visibleAuditEntry)
            .take(5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AdaptiveGrid(
          maxColumns: metrics.length,
          minWidth: 176,
          children: metrics,
        ),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Hoạt động gần đây', style: theme.textTheme.titleLarge),
                  TextButton(
                    onPressed: _openAudit,
                    child: const Text('Xem nhật ký quản trị'),
                  ),
                ],
              ),
              if (recentActivity.isEmpty)
                const Text('Chưa có hoạt động quản trị.')
              else
                for (final activity in recentActivity)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.history),
                    title: Text(
                      [
                        _auditAction(activity['action']),
                        if (activity['target'] case final String target
                            when target.isNotEmpty)
                          target,
                      ].join(' · '),
                    ),
                    subtitle: Text(
                      [
                        if (activity['actor'] case final String actor
                            when actor.isNotEmpty)
                          actor,
                        _dateTime(activity['occurred_at']),
                        if (activity['status'] == 'failed') 'Thất bại',
                      ].join(' · '),
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _devices(BuildContext context, _Json data) {
    const pageSize = 10;
    final reference = data['generated_at'];
    final query = _searchText(_deviceSearch.text);
    final all = _nodes(data);
    final sensors = {for (final n in all) n: _BoardSensors(n, reference)};
    bool faulty(_Json n) => sensors[n]!.problems.isNotEmpty;
    bool servicing(_Json n) => n['servicing_since'] != null;
    _DeviceHealth health(_Json n) =>
        _DeviceHealth.from(n['last_seen'], reference);
    int priority(_Json n) => health(n) == _DeviceHealth.stale
        ? 0
        : health(n) == _DeviceHealth.missing
        ? 1
        : faulty(n)
        ? 2
        : servicing(n)
        ? 3
        : n['home_id'] == null
        ? 4
        : 5;
    String name(_Json n) =>
        _searchText('${n['label'] ?? ''} ${n['device_id']}');
    final nodes =
        all
            .where(
              (n) =>
                  [
                    name(n),
                    _boardHome(n),
                    '${n['home_login'] ?? ''}',
                    '${n['location'] ?? ''}',
                  ].any((v) => _searchText(v).contains(query)) &&
                  (!_unassignedOnly || n['home_id'] == null) &&
                  (_healthFilter == null || health(n) == _healthFilter) &&
                  switch (_fleetGroup) {
                    'Cần kiểm tra' => faulty(n),
                    'Đang bảo trì' => servicing(n),
                    'Đã lên lịch' =>
                      !servicing(n) && n['maintenance_due'] != null,
                    _ => true,
                  },
            )
            .toList()
          ..sort((a, b) {
            final order = switch (_fleetSort) {
              'Tên thiết bị' => name(a).compareTo(name(b)),
              'Tên nhà' => _boardHome(a).compareTo(_boardHome(b)),
              'Gần nhất' => '${b['last_seen'] ?? ''}'.compareTo(
                '${a['last_seen'] ?? ''}',
              ),
              'Lâu nhất' => '${a['last_seen'] ?? ''}'.compareTo(
                '${b['last_seen'] ?? ''}',
              ),
              _ => priority(a).compareTo(priority(b)),
            };
            return order == 0 ? name(a).compareTo(name(b)) : order;
          });
    void reset() {
      _deviceSearch.clear();
      _healthFilter = null;
      _unassignedOnly = false;
      _fleetGroup = 'Tất cả';
      _devicePage = 0;
    }

    final lastPage = nodes.isEmpty ? 0 : (nodes.length - 1) ~/ pageSize;
    final page = _devicePage.clamp(0, lastPage);
    final visible = nodes.skip(page * pageSize).take(pageSize);
    final colors = Theme.of(context).colorScheme;
    Widget status(_Json node) {
      final seen = node['last_seen'];
      final health = _DeviceHealth.from(seen, reference);
      return _Status(
        label: switch (health) {
          _DeviceHealth.fresh => 'Trực tuyến',
          _DeviceHealth.stale => 'Mất liên lạc',
          _DeviceHealth.missing => 'Chưa có dữ liệu',
        },
        color: health.color(colors),
        icon: health.icon,
      );
    }

    String climate(_Json node) => _climateSummary(node, reference);

    void details(_Json node) =>
        _showDeviceDetails(context, node, reference, climate(node));

    Widget identity(_Json node) {
      final label = '${node['label'] ?? ''}';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (label.isNotEmpty) Text(label),
          Text(
            '${node['device_id']}',
            style: label.isEmpty ? null : Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            [
              if (_house == null) _boardHome(node),
              if ('${node['location'] ?? ''}'.isNotEmpty) node['location'],
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (servicing(node) || node['maintenance_due'] != null)
            Text(
              servicing(node) ? 'Đang bảo trì' : 'Đã lên lịch bảo trì',
              style: TextStyle(color: colors.primary),
            ),
        ],
      );
    }

    Widget channels(_Json n) {
      final info = sensors[n]!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            info.summary,
            style: TextStyle(
              color: faulty(n) ? adminWarningColor(colors) : null,
            ),
          ),
          if (faulty(n))
            Text(
              [
                info.problems.first,
                if (info.problems.length > 1)
                  '+${info.problems.length - 1} kênh',
              ].join(' · '),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      );
    }

    Widget actions(_Json n) => Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          onPressed: () => details(n),
          child: Text(priority(n) < 3 ? 'Kiểm tra' : 'Chi tiết'),
        ),
        _boardMenu(context, n),
      ],
    );
    final unassigned = all.where((n) => n['home_id'] == null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FleetMetrics(
          children: [
            for (final (label, count, icon, color, filter) in [
              (
                'Tổng ESP32',
                all.length,
                Icons.developer_board,
                colors.primary,
                null,
              ),
              (
                'Trực tuyến',
                all.where((n) => health(n) == _DeviceHealth.fresh).length,
                Icons.sensors,
                adminSuccessColor(colors),
                _DeviceHealth.fresh,
              ),
              (
                'Mất liên lạc',
                all.where((n) => health(n) == _DeviceHealth.stale).length,
                Icons.sensors_off,
                colors.error,
                _DeviceHealth.stale,
              ),
              (
                'Cần kiểm tra',
                all.where(faulty).length,
                Icons.warning_amber,
                adminWarningColor(colors),
                null,
              ),
              (
                'Đang bảo trì',
                all.where(servicing).length,
                Icons.build_outlined,
                colors.primary,
                null,
              ),
            ])
              _Metric(
                label: label,
                value: '$count',
                color: color,
                icon: icon,
                onTap: () => _update(() {
                  reset();
                  _healthFilter = filter;
                  if (label == 'Cần kiểm tra' || label == 'Đang bảo trì') {
                    _fleetGroup = label;
                  }
                }),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 270,
              child: _AdminSearch(
                controller: _deviceSearch,
                label: _house == null
                    ? 'Thiết bị, vị trí, nhà, chủ nhà'
                    : 'Tên, mã hoặc vị trí ESP32',
                onChanged: (_) => _update(() => _devicePage = 0),
              ),
            ),
            DropdownButton<String>(
              value: _fleetGroup,
              items: [
                for (final g in [
                  'Tất cả',
                  'Cần kiểm tra',
                  'Đang bảo trì',
                  'Đã lên lịch',
                ])
                  DropdownMenuItem(value: g, child: Text(g)),
              ],
              onChanged: (g) => _update(() {
                _fleetGroup = g!;
                _devicePage = 0;
              }),
            ),
            DropdownButton<String>(
              value: _fleetSort,
              items: [
                for (final g in [
                  'Ưu tiên xử lý',
                  'Tên thiết bị',
                  'Tên nhà',
                  'Gần nhất',
                  'Lâu nhất',
                ])
                  DropdownMenuItem(value: g, child: Text(g)),
              ],
              onChanged: (g) => _update(() {
                _fleetSort = g!;
                _devicePage = 0;
              }),
            ),
            if (_house == null)
              FilterChip(
                label: const Text('Chưa gán nhà'),
                avatar: Text('$unassigned'),
                selected: _unassignedOnly,
                onSelected: (value) => _update(() {
                  _unassignedOnly = value;
                  _devicePage = 0;
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final group in [null, ..._DeviceHealth.values])
              ChoiceChip(
                label: Text(switch (group) {
                  _DeviceHealth.fresh => 'Trực tuyến',
                  _DeviceHealth.stale => 'Mất liên lạc',
                  _DeviceHealth.missing => 'Chưa có mẫu',
                  null => 'Tất cả trạng thái',
                }),
                selected: _healthFilter == group,
                onSelected: (_) => _update(() {
                  _healthFilter = group;
                  _devicePage = 0;
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          '${nodes.length} / ${all.length} ESP32 · Trực tuyến khi nhận bản tin trong 2 phút qua.',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 10),
        if (nodes.isEmpty)
          _EmptyState(
            icon: Icons.developer_board_outlined,
            message: all.isEmpty
                ? 'Chưa ghi nhận ESP32 nào trong hệ thống.'
                : 'Không có ESP32 phù hợp với bộ lọc.',
            action: all.isEmpty
                ? null
                : TextButton.icon(
                    onPressed: () => _update(() {
                      reset();
                    }),
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                    label: const Text('Xóa bộ lọc ESP32'),
                  ),
          )
        else
          LayoutBuilder(
            builder: (context, size) {
              if (size.maxWidth >= 740) {
                return _DataTable(
                  headers: const [
                    'Thiết bị / Nhà',
                    'Kết nối',
                    'Cảm biến',
                    'Lần nhận cuối',
                    'Thao tác',
                  ],
                  widths: const [2.6, 1.55, 1.8, 1.45, 1.5],
                  rows: [
                    for (final node in visible)
                      [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Tooltip(
                            message: 'Chi tiết ${node['device_id']}',
                            child: TextButton(
                              onPressed: () => details(node),
                              child: identity(node),
                            ),
                          ),
                        ),
                        status(node),
                        channels(node),
                        Text(_date(node['last_seen'])),
                        actions(node),
                      ],
                  ],
                );
              }
              return _Panel(
                child: Column(
                  children: [
                    for (final node in visible)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: size.maxWidth < 480
                            ? null
                            : Icon(
                                Icons.developer_board_outlined,
                                color: colors.primary,
                              ),
                        title: identity(node),
                        subtitle: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              status(node),
                              const SizedBox(height: 4),
                              channels(node),
                              Text(
                                'Lần cuối · ${_dateTime(node['last_seen'])}',
                              ),
                              actions(node),
                            ],
                          ),
                        ),
                        onTap: () => details(node),
                      ),
                  ],
                ),
              );
            },
          ),
        if (lastPage > 0)
          _pageControls(
            '${page * pageSize + 1}–${page * pageSize + visible.length} / ${nodes.length} ESP32',
            previous: page == 0
                ? null
                : () => _update(() => _devicePage = page - 1),
            next: page == lastPage
                ? null
                : () => _update(() => _devicePage = page + 1),
          ),
      ],
    );
  }

  void _openAccounts({String search = '', String filter = 'all'}) {
    _accountSearch.text = search;
    _accountQuery = search;
    _accountFilter = filter;
    _offset = 0;
    _select(_Tab.accounts);
  }

  Future<void> _createForAccount(BuildContext context, String login) async {
    _Json? result;
    await _run(context, () async {
      result = await _repo.homes();
    }, refresh: false);
    final directory = result;
    if (!context.mounted || _tab != _Tab.accounts || directory == null) return;
    if (directory['read_only'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cập nhật SUPABASE_ADMIN.sql để quản lý nhà.'),
        ),
      );
      return;
    }
    await _editHouse(
      context,
      _rows(directory, 'nodes'),
      initialOwner: login,
      guided: directory['profiles_ready'] == true,
    );
  }

  Widget _accounts(BuildContext context, _Json data) {
    const pageSize = 20;
    final rows = _rows(data, 'rows');
    final total = (data['total'] as num?)?.toInt() ?? 0;
    final colors = Theme.of(context).colorScheme;
    final counts = data['counts'] as _Json?;
    final compact = MediaQuery.sizeOf(context).width < 520;
    final filters = [
      ('all', 'Tất cả'),
      ('admin', 'Quản trị viên'),
      ('user', 'Người dùng'),
      ('unassigned', 'Chưa gán nhà'),
      ('pending', 'Chưa xác nhận'),
      if (counts?['banned'] != null) ('banned', 'Đã khóa'),
    ];
    void applyFilter(String filter) =>
        _openAccounts(search: _accountSearch.text.trim(), filter: filter);

    Widget role(_Json account) => _Status(
      label: account['is_admin'] == true ? 'Quản trị viên' : 'Người dùng',
      color: account['is_admin'] == true
          ? colors.primary
          : colors.onSurfaceVariant,
      icon: account['is_admin'] == true
          ? Icons.admin_panel_settings_outlined
          : Icons.person_outline,
    );

    Widget? action(_Json account) {
      if (account['is_self'] == true) return null;
      return _accountMenu(context, account);
    }

    String accountName(_Json account) =>
        '${account['login']}${account['is_self'] == true ? ' · Bạn' : ''}';

    Widget identity(_Json account) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(accountName(account), textAlign: TextAlign.start),
        if (account['display_name'] case final String name when name.isNotEmpty)
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
      ],
    );

    void details(_Json account) {
      final homes = _rows(account, 'homes');
      final login = account['login'] as String;
      _details(
        context,
        accountName(account),
        [
          ('Mã tài khoản', '${account['id']}'),
          if (account['banned'] is bool)
            (
              'Đăng nhập',
              account['banned'] == true ? 'Đã khóa' : 'Không bị khóa',
            ),
          if (account['display_name'] case final String name)
            ('Tên hiển thị', name),
          (
            'Quyền hệ thống',
            account['is_admin'] == true ? 'Quản trị viên' : 'Người dùng',
          ),
          (
            'Xác nhận tài khoản',
            account['confirmed'] == true ? 'Đã xác nhận' : 'Chưa xác nhận',
          ),
          ('Ngày tạo tài khoản', _date(account['created_at'])),
          ('Đăng nhập gần nhất', _date(account['last_sign_in_at'])),
          (
            'Nhà trong danh mục',
            homes.isEmpty
                ? 'Chưa được gán nhà'
                : homes
                      .map((home) {
                        final role = home['is_owner'] == true
                            ? 'Chủ nhà'
                            : 'Thành viên';
                        return 'Nhà của ${home['login']} · $role${home['locked'] == true ? ' · Đã khóa' : ''}';
                      })
                      .join('\n'),
          ),
        ],
        links: [
          if (account['banned'] is bool)
            (
              'Nhật ký tài khoản',
              () => _openAudit(group: 'account', search: login),
            ),
          if (homes.isNotEmpty)
            ('Tìm trong danh sách nhà', () => _openHouseDirectory(login)),
          if (account['homes'] is List &&
              login != account['id'] &&
              !homes.any((home) => home['is_owner'] == true))
            ('Tạo nhà cho tài khoản', () => _createForAccount(context, login)),
          (
            'Lịch sử phân quyền',
            () => _openAudit(group: 'role', search: login),
          ),
        ],
      );
    }

    String membership(_Json account) {
      if (account['homes'] is! List) return '—';
      final homes = _rows(account, 'homes');
      if (homes.isEmpty) return 'Chưa tham gia nhà';
      if (homes.length > 1) return '${homes.length} nhà';
      final home = homes.single;
      final house = home['name'] ?? 'Nhà của ${home['login']}';
      final role = home['is_owner'] == true ? 'Chủ nhà' : 'Thành viên';
      return '$house · $role';
    }

    Widget activation(_Json account) {
      final locked = account['banned'] == true;
      final confirmed = account['confirmed'] == true;
      return _Status(
        label: locked
            ? 'Đã khóa'
            : confirmed
            ? 'Có thể đăng nhập'
            : 'Chưa xác nhận',
        color: locked
            ? colors.error
            : confirmed
            ? adminSuccessColor(colors)
            : adminWarningColor(colors),
        icon: locked
            ? Icons.lock_outline
            : confirmed
            ? Icons.check_circle_outline
            : Icons.schedule,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _busy ? null : () => _manage(context, 'create', null),
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Thêm tài khoản'),
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          child: Wrap(
            spacing: 14,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 360,
                child: _AdminSearch(
                  controller: _accountSearch,
                  label: compact
                      ? 'Tên hoặc mã tài khoản'
                      : counts == null
                      ? 'Tên đăng nhập hoặc mã'
                      : 'Tên hiển thị, đăng nhập hoặc mã',
                  searchTooltip: 'Tìm tài khoản',
                  onSearch: (value) => _openAccounts(
                    search: value.trim(),
                    filter: _accountFilter,
                  ),
                ),
              ),
              Text(
                '$total tài khoản${_accountQuery.isEmpty ? '' : ' · “$_accountQuery”'}',
              ),
              if (_accountQuery.isNotEmpty || _accountFilter != 'all')
                TextButton.icon(
                  onPressed: _openAccounts,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('Xóa bộ lọc tài khoản'),
                ),
              if (counts != null)
                if (compact)
                  DropdownButtonFormField<String>(
                    key: ValueKey(_accountFilter),
                    initialValue: _accountFilter,
                    decoration: const InputDecoration(
                      labelText: 'Nhóm tài khoản',
                    ),
                    isExpanded: true,
                    items: [
                      for (final (key, title) in filters)
                        DropdownMenuItem(
                          value: key,
                          child: Text(
                            '$title · ${counts[key] ?? 0}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => applyFilter(value ?? 'all'),
                  )
                else
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final (key, title) in filters)
                          ChoiceChip(
                            label: Text('$title · ${counts[key] ?? 0}'),
                            selected: _accountFilter == key,
                            onSelected: (_) => applyFilter(key),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          _EmptyState(
            icon: Icons.person_search_outlined,
            message: _accountFilter == 'all' && _accountQuery.isEmpty
                ? 'Chưa có tài khoản.'
                : 'Không tìm thấy tài khoản phù hợp.',
          )
        else
          LayoutBuilder(
            builder: (context, size) {
              if (size.maxWidth >= 760) {
                return _DataTable(
                  headers: const [
                    'Tài khoản',
                    'Quyền hệ thống',
                    'Trạng thái',
                    'Nhà tham gia',
                    'Thao tác',
                  ],
                  widths: const [2, 1.6, 1.35, 2.2, .8],
                  rows: [
                    for (final account in rows)
                      [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => details(account),
                            child: identity(account),
                          ),
                        ),
                        role(account),
                        activation(account),
                        Text(membership(account)),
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
                    for (final (index, account) in rows.indexed) ...[
                      if (index > 0) const Divider(height: 12),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: identity(account),
                        onTap: () => details(account),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            role(account),
                            activation(account),
                            Text(membership(account)),
                          ],
                        ),
                        trailing: action(account),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        if (_offset > 0 || total > pageSize)
          _pageControls(
            rows.isEmpty
                ? '0 / $total'
                : '${_offset + 1}–${_offset + rows.length} / $total',
            previous: _offset == 0
                ? null
                : () {
                    _offset -= pageSize;
                    _select(_Tab.accounts);
                  },
            next: _offset + pageSize >= total
                ? null
                : () {
                    _offset += pageSize;
                    _select(_Tab.accounts);
                  },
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
    final compact = MediaQuery.sizeOf(context).width < 480;
    final alert =
        (event['kind'] == 'safety' && event['state'] == true) ||
        event['action'] == 'security_alarm';
    final icon = switch (event['kind']) {
      'safety' =>
        event['entity'] == 'fire'
            ? Icons.local_fire_department_outlined
            : Icons.gas_meter_outlined,
      'access' => Icons.door_front_door_outlined,
      _ => _deviceIcon(event['entity']),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _IconTile(
        icon: icon,
        color: alert
            ? colors.error
            : event['kind'] == 'state'
            ? HomePalette.device('${event['entity']}', light: !_dark)
            : colors.primary,
      ),
      title: Text(
        _eventTitle(event),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      subtitle: Text(
        '${event['device_id']}${compact ? '\n' : ' · '}${_dateTime(event['occurred_at'])}',
        style: Theme.of(
          context,
        ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      ),
      trailing: compact ? null : const Icon(Icons.chevron_right),
      onTap: () => _details(
        context,
        _eventTitle(event),
        [
          ('ESP32', '${event['device_id']}'),
          ('Ghi nhận lúc', _dateTime(event['occurred_at'])),
          if (event['id'] != null) ('Mã bản ghi', '${event['id']}'),
          if (event['value'] != null) ('Giá trị ADC', '${event['value']}'),
          if (event['threshold'] != null)
            ('Ngưỡng ADC', '${event['threshold']}'),
          if (event['source'] case 'app' || 'rfid' || 'auto')
            (
              'Nguồn',
              switch (event['source']) {
                'app' => 'Ứng dụng',
                'rfid' => 'Thẻ RFID',
                _ => 'Tự động',
              },
            ),
        ],
        links: [
          if (event['device_id'] case final String id)
            ('Lịch sử ESP32', () => _showEvents(deviceId: id)),
        ],
      ),
    );
  }
}

String _entity(Object? value) => switch (value) {
  'light' => 'Đèn phòng',
  'porch_light' => 'Đèn sân',
  'fan' => 'Quạt',
  'door' => 'Cửa chính',
  'fire' => 'Cảm biến lửa',
  'gas' => 'Cảm biến khí gas',
  _ => 'Thiết bị',
};

String _eventTitle(_Json event) {
  final action = switch (event['kind']) {
    'safety' => event['state'] == true ? 'Có cảnh báo' : 'Không báo',
    'access' => switch (event['action']) {
      'opened' => 'Lệnh mở cửa',
      'closed' => 'Lệnh đóng cửa',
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
    _ when event['entity'] == 'door' => event['state'] == true ? 'Lệnh mở' : 'Lệnh đóng',
    _ => event['state'] == true ? 'Bật' : 'Tắt',
  };
  return '${_entity(event['entity'])} · $action';
}

void _details(
  BuildContext context,
  String title,
  List<(String, String)> fields, {
  List<(String, VoidCallback)> links = const [],
}) {
  showDialog<void>(
    context: context,
    builder: (dialog) {
      final theme = Theme.of(dialog);
      return AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, (label, value)) in fields.indexed) ...[
                  if (index > 0) const Divider(height: 19),
                  SelectableText.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '$label\n',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        TextSpan(
                          text: value,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          for (final (label, open) in links)
            TextButton(
              onPressed: () {
                Navigator.pop(dialog);
                open();
              },
              child: Text(label),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Đóng'),
          ),
        ],
      );
    },
  );
}
