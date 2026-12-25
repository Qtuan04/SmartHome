part of 'admin_console.dart';

extension _Records on _AdminConsoleState {
  void _showEvents({
    bool alertsOnly = false,
    String? deviceId,
    int? hours,
    String kind = '',
    String entity = '',
  }) {
    _resetEventFilters();
    _alerts = alertsOnly;
    _eventHours = hours ?? (alertsOnly ? 24 : 0);
    _eventKind = alertsOnly ? 'safety' : kind;
    _eventEntity = entity;
    _eventDevice = deviceId;
    _select(_Tab.events);
  }

  void _filterEvents(VoidCallback change) {
    change();
    _eventPages
      ..clear()
      ..add(null);
    _select(_Tab.events);
  }

  Widget _events(BuildContext context, _Json data) {
    final rows = _rows(data, 'rows');
    final next = data['next'] as _Json?;
    final isFiltered =
        _eventQuery.isNotEmpty ||
        _eventDevice != null ||
        _eventHours != 0 ||
        _eventKind.isNotEmpty;
    void search(String value) =>
        _filterEvents(() => _eventQuery = value.trim());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (_eventDevice case final device?)
                    InputChip(
                      label: Text(device),
                      deleteButtonTooltipMessage: 'Bỏ phạm vi ESP32',
                      onDeleted: () => _filterEvents(() => _eventDevice = null),
                    )
                  else
                    SizedBox(
                      width: 295,
                      child: _AdminSearch(
                        controller: _eventSearch,
                        label: 'Tìm theo mã ESP32',
                        searchTooltip: 'Tìm sự kiện',
                        onSearch: search,
                      ),
                    ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 230),
                    child: DropdownButton<int>(
                      isExpanded: true,
                      value: _eventHours,
                      items: const [
                        DropdownMenuItem(
                          value: 0,
                          child: Text('Mọi thời điểm'),
                        ),
                        DropdownMenuItem(
                          value: 1,
                          child: Text('1 giờ gần nhất'),
                        ),
                        DropdownMenuItem(
                          value: 24,
                          child: Text('24 giờ gần nhất'),
                        ),
                        DropdownMenuItem(
                          value: 168,
                          child: Text('7 ngày gần nhất'),
                        ),
                        DropdownMenuItem(
                          value: 720,
                          child: Text('30 ngày gần nhất'),
                        ),
                      ],
                      onChanged: (value) =>
                          _filterEvents(() => _eventHours = value ?? 0),
                    ),
                  ),
                  if (isFiltered)
                    TextButton.icon(
                      onPressed: _showEvents,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                      label: const Text('Xóa bộ lọc sự kiện'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (kind, label, alertsOnly) in const [
                    ('', 'Tất cả', false),
                    ('state', 'Thiết bị', false),
                    ('access', 'Ra vào', false),
                    ('safety', 'Tín hiệu an toàn', false),
                    ('safety', 'Chỉ cảnh báo', true),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _alerts == alertsOnly && _eventKind == kind,
                      onSelected: (_) => _filterEvents(() {
                        if (_eventKind != kind) _eventEntity = '';
                        _eventKind = kind;
                        _alerts = alertsOnly;
                      }),
                    ),
                ],
              ),
              if (data['entity_filters'] == true &&
                  (_eventKind == 'state' || _eventKind == 'safety')) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final entity
                        in _eventKind == 'state'
                            ? const ['light', 'fan', 'porch_light', 'door']
                            : const ['gas', 'fire'])
                      FilterChip(
                        label: Text(_entity(entity)),
                        selected: _eventEntity == entity,
                        onSelected: (value) => _filterEvents(
                          () => _eventEntity = value ? entity : '',
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          _EmptyState(
            icon: Icons.receipt_long_outlined,
            message: isFiltered
                ? 'Không có sự kiện phù hợp với bộ lọc.'
                : 'Chưa ghi nhận sự kiện trong phạm vi này.',
          )
        else
          _Panel(
            child: Column(
              children: [
                for (final (index, event) in rows.indexed) ...[
                  if (index > 0) const Divider(height: 1),
                  _eventRow(context, event),
                ],
              ],
            ),
          ),
        if (_eventPages.length > 1 || next != null)
          _pageControls(
            'Trang ${_eventPages.length} · ${rows.length} bản ghi',
            previous: _eventPages.length == 1
                ? null
                : () {
                    _eventPages.removeLast();
                    _select(_Tab.events);
                  },
            next: next == null
                ? null
                : () {
                    _eventPages.add(next);
                    _select(_Tab.events);
                  },
          ),
      ],
    );
  }

  void _openAudit({String group = '', String search = ''}) {
    _auditSearch.text = search;
    _auditQuery = search;
    _auditGroup = group;
    _auditOffset = 0;
    _select(_Tab.audit);
  }

  bool _visibleAuditEntry(_Json row) =>
      !const {'maintenance', 'safety'}.contains(row['category']) &&
      !const {
        'plan',
        'start',
        'finish',
        'cancel',
        'acknowledge',
        'resolve',
      }.contains(row['action']);

  Widget _audit(BuildContext context, _Json data) {
    const pageSize = 20;
    final rows = _rows(data, 'rows').where(_visibleAuditEntry).toList();
    final total = (data['total'] as num?)?.toInt() ?? 0;
    final colors = Theme.of(context).colorScheme;
    final filtered = _auditQuery.isNotEmpty || _auditGroup.isNotEmpty;
    String actionTitle(_Json row) =>
        '${_auditAction(row['action'])} · ${row['target']}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 360,
                    child: _AdminSearch(
                      controller: _auditSearch,
                      label: 'Tài khoản, nhà, ESP32',
                      searchTooltip: 'Tìm trong nhật ký',
                      onSearch: (value) =>
                          _openAudit(group: _auditGroup, search: value.trim()),
                    ),
                  ),
                  if (filtered)
                    TextButton.icon(
                      onPressed: _openAudit,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                      label: const Text('Xóa bộ lọc nhật ký'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _AdminFilter<String>(
                label: 'Loại thao tác',
                value: _auditGroup,
                options: const {
                  '': 'Tất cả',
                  'role': 'Phân quyền',
                  'account': 'Quản lý tài khoản',
                  'home': 'Quản lý nhà',
                },
                onChanged: (group) =>
                    _openAudit(group: group, search: _auditQuery),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (rows.isEmpty)
          _EmptyState(
            icon: Icons.history,
            message: filtered
                ? 'Không có thao tác phù hợp với bộ lọc.'
                : 'Chưa ghi nhận thao tác quản trị.',
          )
        else
          LayoutBuilder(
            builder: (context, size) {
              if (size.maxWidth >= 720) {
                return _DataTable(
                  headers: const [
                    'Thao tác và đối tượng',
                    'Người thực hiện',
                    'Thời điểm',
                  ],
                  widths: const [2.3, 1.2, 1.3],
                  rows: [
                    for (final row in rows)
                      [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => _showAuditEntry(context, row),
                            child: Text(
                              actionTitle(row),
                              textAlign: TextAlign.start,
                            ),
                          ),
                        ),
                        Text('${row['actor']}'),
                        Text(_date(row['changed_at'])),
                      ],
                  ],
                );
              }
              return _Panel(
                child: Column(
                  children: [
                    for (final row in rows)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: _IconTile(
                          icon: switch (row['category']) {
                            'home' => Icons.home_work_outlined,
                            _ => Icons.manage_accounts_outlined,
                          },
                          color: colors.primary,
                        ),
                        title: Text(actionTitle(row)),
                        subtitle: Text(
                          '${row['actor']} · ${_date(row['changed_at'])}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _showAuditEntry(context, row),
                      ),
                  ],
                ),
              );
            },
          ),
        if (_auditOffset > 0 || total > rows.length)
          _pageControls(
            rows.isEmpty
                ? '0 / $total thao tác'
                : '${_auditOffset + 1}–${_auditOffset + rows.length} / $total thao tác',
            previous: _auditOffset == 0
                ? null
                : () {
                    _auditOffset -= pageSize;
                    _select(_Tab.audit);
                  },
            next: _auditOffset + pageSize >= total
                ? null
                : () {
                    _auditOffset += pageSize;
                    _select(_Tab.audit);
                  },
          ),
      ],
    );
  }

  void _showAuditEntry(BuildContext context, _Json row) {
    final details = row['details'] as _Json? ?? {};
    _details(context, _auditAction(row['action']), [
      ('Đối tượng', '${row['target']}'),
      ('Người thực hiện', '${row['actor']}'),
      ('Thời điểm', _date(row['changed_at'])),
      if (row['category'] == 'account') ...[
        (
          'Kết quả',
          switch (details['status']) {
            'done' => 'Thành công',
            'failed' => 'Thất bại',
            'partial' => 'Đã tạo, cần kiểm tra quyền và nhà',
            _ => 'Chưa xác nhận kết quả',
          },
        ),
        if (details['target_id'] != null)
          ('Mã tài khoản', '${details['target_id']}'),
        if (details['home_id'] != null) ('Mã nhà', '${details['home_id']}'),
      ],
      if (row['category'] == 'role')
        (
          'Quyền hệ thống sau thao tác',
          row['action'] == 'grant' ? 'Quản trị viên' : 'Người dùng',
        ),
      if (row['action'] == 'device_profile') ...[
        for (final (k, l) in [
          ('before', 'Trước thay đổi'),
          ('after', 'Sau thay đổi'),
        ])
          (
            l,
            'Tên thiết bị · ${details[k]?['label'] ?? ''}\nVị trí · ${details[k]?['location'] ?? ''}',
          ),
      ] else if (row['category'] == 'home') ...[
        ('Trước thay đổi', _homeAuditSnapshot(details['before'] as _Json?)),
        ('Sau thay đổi', _homeAuditSnapshot(details['after'] as _Json?)),
      ],
    ]);
  }
}

String _homeAuditSnapshot(_Json? snapshot) {
  if (snapshot == null) return '—';
  String names(String key) {
    final values = snapshot[key] as List? ?? const [];
    return values.isEmpty ? '—' : values.join(', ');
  }

  return [
    'Mã nhà · ${snapshot['id']}',
    'Chủ nhà · ${snapshot['owner'] ?? '—'}',
    'Thành viên · ${names('members')}',
    'ESP32 · ${names('nodes')}',
    if (snapshot.containsKey('locked'))
      snapshot['locked'] == true ? 'Đã khóa' : 'Chưa khóa',
  ].join('\n');
}

String _auditAction(Object? value) => switch (value) {
  'device_profile' => 'Cập nhật ESP32',
  String key when key.startsWith('account_') =>
    _labels[key.substring(8)] ?? 'Quản lý tài khoản',
  'grant' => 'Cấp quyền',
  'revoke' => 'Thu hồi quyền',
  'create' => 'Thêm nhà',
  'update' => 'Cập nhật nhà',
  'lock' => 'Khóa nhà',
  'unlock' => 'Mở khóa nhà',
  'delete' => 'Xóa nhà',
  _ => 'Thao tác quản trị',
};

Widget _pageControls(
  String label, {
  required VoidCallback? previous,
  required VoidCallback? next,
}) => OverflowBar(
  alignment: MainAxisAlignment.end,
  children: [
    Text(label),
    IconButton(
      tooltip: 'Trang trước',
      onPressed: previous,
      icon: const Icon(Icons.chevron_left),
    ),
    IconButton(
      tooltip: 'Trang sau',
      onPressed: next,
      icon: const Icon(Icons.chevron_right),
    ),
  ],
);
