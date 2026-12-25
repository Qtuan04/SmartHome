part of 'admin_console.dart';

enum _DeviceHealth {
  fresh('Vừa gửi', 'Trong 2 phút gần đây', Icons.sensors_outlined),
  stale(
    'Mẫu đã cũ',
    'Hơn 2 phút chưa nhận mẫu mới',
    Icons.sensors_off_outlined,
  ),
  missing('Chưa có mẫu', 'Chưa ghi nhận bản tin', Icons.help_outline);

  const _DeviceHealth(this.label, this.description, this.icon);
  final String label;
  final String description;
  final IconData icon;

  static _DeviceHealth from(Object? lastSeen, Object? reference) {
    if (lastSeen == null) return missing;
    return _fresh(lastSeen, reference) ? fresh : stale;
  }

  Color color(ColorScheme colors) => switch (this) {
    fresh => adminSuccessColor(colors),
    stale => adminWarningColor(colors),
    missing => colors.onSurfaceVariant,
  };
}

extension _HealthViews on _AdminConsoleState {
  void _openDeviceFilter({_DeviceHealth? filter, bool unassigned = false}) {
    _fleetGroup = 'Tất cả';
    _healthFilter = filter;
    _deviceSearch.clear();
    _unassignedOnly = unassigned;
    _devicePage = 0;
    _select(_Tab.devices);
  }

  Widget _overviewRefresh(BuildContext context, Object? reference) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.schedule, size: 16, color: colors.onSurfaceVariant),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Dữ liệu lúc ${_dateTime(reference)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            FilterChip(
              avatar: const Icon(Icons.sync, size: 17),
              showCheckmark: false,
              label: const Text('Tự làm mới mỗi 30 giây'),
              selected: _refreshTimer != null,
              onSelected: _toggleAutoRefresh,
            ),
          ],
        ),
        if (_refreshFailed)
          Semantics(
            liveRegion: true,
            child: Text(
              'Chưa cập nhật được Supabase. Đang hiển thị dữ liệu lần tải gần nhất.',
              style: TextStyle(color: adminWarningColor(colors)),
            ),
          ),
      ],
    );
  }
}
