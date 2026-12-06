part of 'admin_console.dart';

class _House {
  _House(_Json data)
    : id = data['id'] as String,
      login = data['login'] as String,
      locked = data['locked'] == true,
      devices = (data['device_count'] as num?)?.toInt() ?? 0,
      nodes = (data['nodes'] as List? ?? const []).whereType<String>().toList(),
      members = (data['members'] as List? ?? const [])
          .whereType<String>()
          .toList();

  final String id;
  final String login;
  final bool locked;
  final int devices;
  final List<String> nodes;
  final List<String> members;

  String get name => 'Nhà của $login';
}

extension _HouseManagement on _AdminConsoleState {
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

  Widget _houses(BuildContext context, _Json data) {
    const pageSize = 10;
    final inventory = _rows(data, 'nodes');
    final readOnly = data['read_only'] == true;
    final houses = _rows(data, 'homes').map(_House.new).toList();
    final search = _houseSearch.text.trim().toLowerCase();
    final visible =
        houses
            .where(
              (house) =>
                  (house.login.toLowerCase().contains(search) ||
                      house.nodes.any(
                        (id) => id.toLowerCase().contains(search),
                      ) ||
                      house.members.any(
                        (login) => login.toLowerCase().contains(search),
                      )) &&
                  (_locked == null || house.locked == _locked),
            )
            .toList()
          ..sort(
            (a, b) => _sortHousesAscending
                ? a.login.toLowerCase().compareTo(b.login.toLowerCase())
                : b.login.toLowerCase().compareTo(a.login.toLowerCase()),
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
      label: house.locked ? 'Đã khóa' : 'Chưa khóa',
      color: house.locked ? adminWarningColor(colors) : colors.primary,
      icon: house.locked ? Icons.lock_outline : Icons.circle,
    );

    Widget actions(_House house) => Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          onPressed: house.locked || _busy
              ? null
              : () => _setHouse(house, readOnly: readOnly),
          child: const Text('Xem vận hành'),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => _editHouse(
                  context,
                  inventory,
                  house: house,
                  readOnly: readOnly,
                ),
          child: Text(readOnly ? 'Chi tiết nhà' : 'Cấu hình'),
        ),
        if (!readOnly)
          PopupMenuButton<String>(
            enabled: !_busy,
            tooltip: 'Thao tác nhà',
            onSelected: (action) => _changeHouse(context, house, action),
            itemBuilder: (_) => [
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
        Wrap(
          spacing: 10,
          runSpacing: 6,
          children: [
            Text('${houses.length} nhà'),
            Text(
              '· $lockedCount đã khóa',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            Text(
              '· ${inventory.length} ESP32',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            if (!readOnly)
              Text(
                '· $unassigned ESP32 chưa gán',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
          ],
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
              width: 280,
              child: TextField(
                controller: _houseSearch,
                decoration: const InputDecoration(
                  labelText: 'Tìm trong danh sách nhà',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => _update(() => _housePage = 0),
              ),
            ),
            DropdownButton<String>(
              value: switch (_locked) {
                true => 'locked',
                false => 'open',
                null => 'all',
              },
              items: const [
                DropdownMenuItem(value: 'all', child: Text('Mọi trạng thái')),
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
            IconButton(
              tooltip: _sortHousesAscending ? 'Sắp xếp Z–A' : 'Sắp xếp A–Z',
              icon: const Icon(Icons.sort_by_alpha),
              onPressed: () => _update(() {
                _housePage = 0;
                _sortHousesAscending = !_sortHousesAscending;
              }),
            ),
            FilledButton.icon(
              onPressed: _busy || readOnly
                  ? null
                  : () => _editHouse(context, inventory),
              icon: const Icon(Icons.add),
              label: const Text('Thêm nhà'),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (results.isEmpty)
          _Panel(
            child: Text(
              houses.isEmpty
                  ? 'Chưa có nhà nào.'
                  : 'Không tìm thấy nhà phù hợp.',
            ),
          )
        else
          LayoutBuilder(
            builder: (context, size) {
              if (size.maxWidth >= 760) {
                return _DataTable(
                  headers: const [
                    'Nhà',
                    'Trạng thái',
                    'Thiết bị',
                    'ESP32',
                    'Thành viên',
                    'Thao tác',
                  ],
                  widths: const [2.5, 1.35, .8, .65, 1.0, 3.2],
                  rows: [
                    for (final house in results)
                      [
                        Text(
                          house.name,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        status(house),
                        Text('${house.devices}'),
                        Text('${house.nodes.length}'),
                        Text('${house.members.length + 1}'),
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
                                  child: Text(
                                    house.name,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleMedium,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            status(house),
                            const SizedBox(height: 8),
                            Text(
                              '${house.devices} thiết bị · ${house.nodes.length} ESP32 · ${house.members.length + 1} thành viên',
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
        if (lastPage > 0)
          OverflowBar(
            alignment: MainAxisAlignment.end,
            children: [
              Text(
                '${page * pageSize + 1}–${page * pageSize + results.length} / ${visible.length} nhà',
              ),
              IconButton(
                tooltip: 'Trang nhà trước',
                onPressed: page == 0
                    ? null
                    : () => _update(() => _housePage = page - 1),
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Trang nhà sau',
                onPressed: page == lastPage
                    ? null
                    : () => _update(() => _housePage = page + 1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
      ],
    );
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
    final confirmed = await _confirm(
      context,
      '$label · ${house.name}',
      switch (action) {
        'lock' => 'Nhà sẽ bị khóa cho đến khi quản trị viên mở khóa.',
        'unlock' => 'Quản trị viên có thể xem lại dữ liệu vận hành của nhà.',
        _ => 'Nhà sẽ bị xóa và các ESP32 được bỏ gán.',
      },
      label,
    );
    if (confirmed && context.mounted) {
      await _run(
        context,
        () => _repo.changeHome(house.id, action),
        success: 'Đã cập nhật nhà.',
      );
    }
  }

  Future<bool> _editHouse(
    BuildContext context,
    List<_Json> inventory, {
    _House? house,
    bool readOnly = false,
    bool assignOnly = false,
  }) async {
    var owner = house?.login ?? '';
    var members = house?.members.join(', ') ?? '';
    final nodes = {...?house?.nodes};
    final available = {
      ...nodes,
      if (!readOnly)
        for (final node in inventory)
          if (node['home_id'] == null && node['device_id'] is String)
            node['device_id'] as String,
    }.toList()..sort();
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
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (!assignOnly) ...[
                    TextFormField(
                      enabled: !saving && !readOnly,
                      initialValue: owner,
                      decoration: const InputDecoration(
                        labelText: 'Tên đăng nhập chủ nhà',
                      ),
                      onChanged: (value) => owner = value.trim(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      enabled: !saving && !readOnly,
                      initialValue: members,
                      decoration: const InputDecoration(
                        labelText: 'Tên đăng nhập thành viên',
                        helperText: 'Phân cách bằng dấu phẩy',
                      ),
                      onChanged: (value) => members = value,
                    ),
                    const SizedBox(height: 16),
                  ],
                  const Text('ESP32 được gán'),
                  if (available.isEmpty) const Text('Chưa có ESP32 khả dụng.'),
                  for (final id in available)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(id),
                      value: nodes.contains(id),
                      onChanged: saving || readOnly
                          ? null
                          : (selected) => update(() {
                              if (selected == true) {
                                nodes.add(id);
                              } else {
                                nodes.remove(id);
                              }
                            }),
                    ),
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
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialog),
                child: Text(readOnly ? 'Đóng' : 'Hủy'),
              ),
              if (!readOnly)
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
                          update(() {
                            saving = true;
                            error = null;
                          });
                          try {
                            await _repo.saveHome(
                              id: house?.id,
                              login: owner,
                              members: members
                                  .split(',')
                                  .map((name) => name.trim())
                                  .where((name) => name.isNotEmpty)
                                  .toSet()
                                  .toList(),
                              nodes: nodes.toList(),
                            );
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
                                PostgrestException(code: '42501') =>
                                  'Tài khoản không còn quyền cập nhật nhà.',
                                _ =>
                                  'Chưa lưu được cấu hình. Vui lòng thử lại.',
                              };
                            });
                          }
                        },
                  child: Text(saving ? 'Đang lưu…' : 'Lưu'),
                ),
            ],
          ),
        ),
      ),
    );
    if (saved == true && mounted && !assignOnly) _reload();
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
