part of 'admin_console.dart';

extension _Navigation on _AdminConsoleState {
  Future<void> _profile(BuildContext context) async {
    final page = widget.accountPage;
    if (page == null) return;
    final theme = Theme.of(context);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => Theme(
          data: theme,
          child: Builder(builder: page),
        ),
      ),
    );
    if (mounted && _tab == _Tab.accounts) _reload();
  }

  Widget _scopeButton(BuildContext context, {bool mobile = false}) {
    final colors = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Chọn phạm vi giám sát',
      child: TextButton(
        onPressed: _busy ? null : () => _chooseScope(context),
        style: TextButton.styleFrom(
          padding: EdgeInsets.symmetric(horizontal: mobile ? 2 : 10),
          foregroundColor: colors.onSurface,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!mobile) ...[
              Icon(
                _house == null ? Icons.domain_outlined : Icons.home_outlined,
                color: colors.primary,
                size: 20,
              ),
              const SizedBox(width: 10),
            ],
            Flexible(
              child: Text(
                _house?.name ?? 'Toàn hệ thống',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: mobile ? 16 : 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.expand_more_rounded,
              color: colors.onSurfaceVariant,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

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
    if (includeSignOut && widget.accountPage != null)
      IconButton(
        tooltip: 'Hồ sơ của tôi',
        onPressed: _busy ? null : () => _profile(context),
        icon: const Icon(Icons.account_circle_outlined),
      ),
    if (includeSignOut &&
        (widget.accountPage == null || MediaQuery.sizeOf(context).width >= 500))
      if (widget.onSignOut case final signOut?)
        IconButton(
          tooltip: 'Đăng xuất',
          onPressed: _busy
              ? null
              : () => _run(context, signOut, refresh: false),
          icon: const Icon(Icons.logout_rounded),
        ),
  ];

  Widget _compactSidebar(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: 76,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(right: BorderSide(color: colors.outlineVariant)),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
        children: [
          for (final tab in _tabs)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: IconButton.filledTonal(
                key: ValueKey('admin-nav-${tab.name}'),
                tooltip: tab.label,
                isSelected: tab == _tab,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(48),
                  backgroundColor: tab == _tab
                      ? colors.primaryContainer
                      : Colors.transparent,
                  foregroundColor: tab == _tab
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
                onPressed: () {
                  if (tab != _tab) _select(tab);
                },
                icon: Icon(tab.icon),
              ),
            ),
          const Divider(),
          if (widget.accountPage != null)
            IconButton(
              tooltip: 'Hồ sơ của tôi',
              onPressed: _busy ? null : () => _profile(context),
              icon: const Icon(Icons.account_circle_outlined),
            ),
          if (widget.onSignOut case final signOut?)
            IconButton(
              tooltip: 'Đăng xuất',
              onPressed: _busy
                  ? null
                  : () => _run(context, signOut, refresh: false),
              icon: const Icon(Icons.logout_rounded),
            ),
        ],
      ),
    );
  }

  Widget _sidebar(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final signOut = widget.onSignOut;
    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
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
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Smart Home',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                            ),
                          ),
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
                const SizedBox(height: 32),
                for (final tab in _tabs) ...[
                  if (tab == _Tab.overview) _navSection(context, 'Vận hành'),
                  if (tab == _Tab.accounts)
                    _navSection(context, 'Quản trị hệ thống', top: 18),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Material(
                      color: tab == _tab
                          ? colors.primaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(13),
                      child: ListTile(
                        key: ValueKey('admin-nav-${tab.name}'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                        ),
                        horizontalTitleGap: 10,
                        minLeadingWidth: 24,
                        selected: tab == _tab,
                        selectedColor: colors.onPrimaryContainer,
                        iconColor: colors.onSurfaceVariant,
                        leading: Icon(tab.icon, size: 21),
                        minTileHeight: 50,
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
                        onTap: () {
                          if (tab != _tab) _select(tab);
                        },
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
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: widget.accountPage == null || _busy
                          ? null
                          : () => _profile(context),
                      child: Tooltip(
                        message: widget.accountPage == null
                            ? 'Quản trị viên'
                            : 'Hồ sơ của tôi',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Icon(
                                Icons.account_circle_outlined,
                                size: 26,
                                color: colors.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.accountName ?? 'Quản trị viên',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall,
                                    ),
                                    if (widget.accountName != null)
                                      Text(
                                        'Quản trị viên',
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: colors.onSurfaceVariant,
                                            ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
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

  Widget _navSection(BuildContext context, String label, {double top = 0}) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, top, 0, 8),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w700,
          letterSpacing: .7,
        ),
      ),
    );
  }

  Widget _mobileNav(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surface,
    child: Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: PopupMenuButton<_Tab>(
            tooltip: 'Mở danh mục quản trị',
            icon: const Icon(Icons.menu),
            initialValue: _tab,
            onSelected: (tab) {
              if (tab != _tab) _select(tab);
            },
            itemBuilder: (context) => [
              for (final tab in _tabs)
                PopupMenuItem(
                  key: ValueKey('admin-menu-${tab.name}'),
                  value: tab,
                  child: Row(
                    children: [
                      Icon(tab.icon, size: 19),
                      const SizedBox(width: 10),
                      Flexible(child: Text(tab.label)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            child: Row(
              children: [
                for (final tab in _tabs)
                  Padding(
                    key: tab == _tab ? _activeMobileTab : null,
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: ValueKey('admin-nav-${tab.name}'),
                      showCheckmark: false,
                      label: Text(tab.label),
                      selected: tab == _tab,
                      onSelected: (selected) {
                        if (selected) _select(tab);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _desktopToolbar(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
        child: Row(
          children: [
            if (_house != null) ...[
              IconButton(
                tooltip: 'Danh sách nhà',
                onPressed: () => _setHouse(null),
                icon: const Icon(Icons.arrow_back, size: 20),
              ),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _scopeButton(context),
              ),
            ),
            ..._toolbar(context, includeSignOut: false),
          ],
        ),
      ),
    );
  }

  Widget _pageHeader(BuildContext context, bool desktop) {
    final theme = Theme.of(context);
    final title = switch (_tab) {
      _Tab.overview => _house == null ? 'Tổng quan vận hành' : 'Vận hành nhà',
      _Tab.houses => 'Quản lý nhà',
      _Tab.devices => 'Thiết bị ESP32',
      _Tab.events => 'Nhật ký sự kiện',
      _Tab.accounts => 'Tài khoản và phân quyền',
      _Tab.audit => 'Nhật ký thao tác',
    };
    return Semantics(
      header: true,
      child: Text(
        title,
        style: theme.textTheme.headlineMedium?.copyWith(
          fontSize: desktop ? 30 : 24,
          height: 1.2,
        ),
      ),
    );
  }
}

class _AdminSearch extends StatelessWidget {
  const _AdminSearch({
    required this.controller,
    required this.label,
    this.searchTooltip,
    this.onSearch,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final String? searchTooltip;
  final ValueChanged<String>? onSearch;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) => TextField(
      controller: controller,
      style: Theme.of(context).textTheme.bodyMedium,
      maxLength: 100,
      textInputAction: onSearch == null ? null : TextInputAction.search,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        counterText: '',
        prefixIcon: onSearch == null ? const Icon(Icons.search) : null,
        suffixIcon: value.text.isEmpty && onSearch == null
            ? null
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (value.text.isNotEmpty)
                    IconButton(
                      tooltip: 'Xóa từ khóa',
                      onPressed: () {
                        controller.clear();
                        (onChanged ?? onSearch)?.call('');
                      },
                      icon: const Icon(Icons.clear, size: 19),
                    ),
                  if (onSearch != null)
                    IconButton(
                      tooltip: searchTooltip,
                      onPressed: () => onSearch!(controller.text),
                      icon: const Icon(Icons.search, size: 20),
                    ),
                ],
              ),
      ),
      onChanged: onChanged,
      onSubmitted: onSearch,
    ),
  );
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

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _Panel(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            _IconTile(icon: icon, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
            if (action != null) ...[const SizedBox(height: 8), action!],
          ],
        ),
      ),
    );
  }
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
    widthFactor: 1,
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

class _AdaptiveGrid extends StatelessWidget {
  const _AdaptiveGrid({
    required this.maxColumns,
    required this.minWidth,
    required this.children,
  });
  final int maxColumns;
  final double minWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      const gap = 12.0;
      final scaled = MediaQuery.textScalerOf(context).scale(minWidth);
      final capacity = ((size.maxWidth + gap) / (scaled + gap)).floor();
      final columns = capacity >= maxColumns
          ? maxColumns
          : size.maxWidth >=
                2 * MediaQuery.textScalerOf(context).scale(120) + gap
          ? 2
          : 1;
      return Column(
        children: [
          for (var start = 0; start < children.length; start += columns) ...[
            if (start > 0) const SizedBox(height: gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (
                    var i = start;
                    i < math.min(start + columns, children.length);
                    i++
                  ) ...[
                    if (i > start) const SizedBox(width: gap),
                    Expanded(child: children[i]),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.onTap,
    this.actionLabel,
  });
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final VoidCallback? onTap;
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
                  const SizedBox(width: 10),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontSize: 26,
                            color: colors.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (actionLabel case final action?) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        action,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right, size: 16, color: colors.primary),
                  ],
                ),
              ],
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
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: vertical),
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
            decoration: BoxDecoration(color: colors.surfaceContainerHighest),
            children: [
              for (final label in headers)
                cell(
                  Semantics(
                    header: true,
                    child: Text(
                      label,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  vertical: 14,
                ),
            ],
          ),
          for (final (index, row) in rows.indexed)
            TableRow(
              decoration: BoxDecoration(
                color: index.isOdd
                    ? colors.surfaceContainerLow
                    : colors.surface,
              ),
              children: [for (final widget in row) cell(widget, vertical: 9)],
            ),
        ],
      ),
    );
  }
}

class _AdminFilter<T extends Object> extends StatelessWidget {
  const _AdminFilter({
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < 600) {
      return InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            isExpanded: true,
            isDense: true,
            items: [
              for (final entry in options.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: Text(entry.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (item) {
              if (item != null) onChanged(item);
            },
          ),
        ),
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final entry in options.entries)
          ChoiceChip(
            label: Text(entry.value),
            selected: value == entry.key,
            onSelected: (_) => onChanged(entry.key),
          ),
      ],
    );
  }
}
