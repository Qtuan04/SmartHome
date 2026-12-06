part of 'admin_console.dart';

extension _Navigation on _AdminConsoleState {
  List<Widget> _toolbar(
    BuildContext context, {
    required bool includeSignOut,
  }) => [
    IconButton(
      tooltip: 'Làm mới',
      onPressed: _busy || _legacyHouse ? null : _reload,
      icon: const Icon(Icons.refresh_rounded),
    ),
    IconButton(
      tooltip: 'Giao diện',
      onPressed: _toggleTheme,
      icon: Icon(_dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    ),
    if (includeSignOut)
      if (widget.onSignOut case final signOut?)
        IconButton(
          tooltip: 'Đăng xuất',
          onPressed: _busy
              ? null
              : () => _run(context, signOut, refresh: false),
          icon: const Icon(Icons.logout_rounded),
        ),
  ];

  Widget _sidebar(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final signOut = widget.onSignOut;
    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: colors.brightness == Brightness.dark
            ? const Color(0xFF10171E)
            : colors.surface,
        border: Border(right: BorderSide(color: colors.outlineVariant)),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
              children: [
                Row(
                  children: [
                    _IconTile(icon: Icons.home_rounded, color: colors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('IoTHome', style: theme.textTheme.titleMedium),
                          Text(
                            'Quản trị',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                if (_house case final house?) ...[
                  _Status(
                    label: house.name,
                    color: colors.primary,
                    icon: Icons.home_work_outlined,
                  ),
                  const SizedBox(height: 12),
                ],
                for (final tab in _tabs) ...[
                  if (tab == _Tab.accounts) ...[
                    const SizedBox(height: 10),
                    const Divider(),
                    const SizedBox(height: 10),
                  ],
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: tab == _tab
                          ? colors.primary.withValues(alpha: .13)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(13),
                      child: ListTile(
                        key: ValueKey('admin-nav-${tab.name}'),
                        selected: tab == _tab,
                        selectedColor: colors.primary,
                        iconColor: colors.onSurfaceVariant,
                        leading: Icon(tab.icon, size: 21),
                        title: Text(
                          tab.label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: tab == _tab
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                        onTap: () => _select(tab),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            child: _Panel(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Icon(
                    Icons.account_circle_outlined,
                    size: 22,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.accountName ?? 'Quản trị viên',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (signOut != null)
                    IconButton(
                      tooltip: 'Đăng xuất',
                      onPressed: _busy
                          ? null
                          : () => _run(context, signOut, refresh: false),
                      icon: const Icon(Icons.logout_rounded, size: 19),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileNav(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          for (final tab in _tabs)
            Padding(
              padding: const EdgeInsets.only(right: 7),
              child: ChoiceChip(
                key: ValueKey('admin-nav-${tab.name}'),
                label: Text(tab.label),
                selected: tab == _tab,
                onSelected: (_) => _select(tab),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _pageHeader(BuildContext context, bool desktop) {
    final theme = Theme.of(context);
    final title = switch (_tab) {
      _Tab.overview => _house?.name ?? 'Tổng quan vận hành',
      _Tab.houses => 'Quản lý nhà',
      _Tab.devices => 'Thiết bị ESP32',
      _Tab.events => 'Nhật ký sự kiện',
      _Tab.accounts => 'Tài khoản và phân quyền',
      _Tab.audit => 'Lịch sử phân quyền',
    };
    final description = switch (_tab) {
      _Tab.overview =>
        _house == null
            ? 'Kết nối ESP32, bản tin MQTT và an toàn toàn hệ thống'
            : 'Kết nối và an toàn của các ESP32 được gán cho nhà',
      _Tab.houses => 'Chủ nhà, thành viên và ESP32 được gán',
      _Tab.devices => 'Trạng thái kết nối và dữ liệu cảm biến mới nhất',
      _Tab.events =>
        'Hoạt động thiết bị, cảnh báo khí ga và lửa, ra vào qua RFID',
      _Tab.accounts => 'Tìm tài khoản và quản lý quyền quản trị hệ thống',
      _Tab.audit =>
        'Người thực hiện, tài khoản được cập nhật và thời điểm thay đổi',
    };
    return Padding(
      padding: EdgeInsets.only(top: desktop ? 8 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.headlineMedium),
          const SizedBox(height: 5),
          Text(
            description,
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .13),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(icon, size: 21, color: color),
  );
}

class _Status extends StatelessWidget {
  const _Status({
    required this.label,
    required this.color,
    this.icon = Icons.circle,
  });
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: icon == Icons.circle ? 7 : 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _IconTile(icon: icon, color: color),
                  if (onTap != null) ...[
                    const Spacer(),
                    Icon(
                      Icons.north_east,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DataTable extends StatelessWidget {
  const _DataTable({
    required this.headers,
    required this.widths,
    required this.rows,
  });
  final List<String> headers;
  final List<double> widths;
  final List<List<Widget>> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget cell(Widget child, {double vertical = 12}) => Padding(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: vertical),
      child: child,
    );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Table(
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        columnWidths: {
          for (var i = 0; i < widths.length; i++) i: FlexColumnWidth(widths[i]),
        },
        border: TableBorder(
          horizontalInside: BorderSide(color: colors.outlineVariant),
        ),
        children: [
          TableRow(
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: .06),
            ),
            children: [
              for (final label in headers)
                cell(
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  vertical: 14,
                ),
            ],
          ),
          for (final row in rows)
            TableRow(
              children: [for (final widget in row) cell(widget, vertical: 6)],
            ),
        ],
      ),
    );
  }
}
