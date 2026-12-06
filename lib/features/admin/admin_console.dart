import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_repository.dart';
import 'admin_theme.dart';

part 'admin_houses.dart';
part 'admin_widgets.dart';
part 'admin_operations.dart';

enum _Tab {
  overview('Tổng quan', Icons.space_dashboard_outlined),
  houses('Nhà', Icons.home_work_outlined),
  devices('ESP32', Icons.developer_board_outlined),
  events('Sự kiện', Icons.receipt_long_outlined),
  accounts('Tài khoản', Icons.manage_accounts_outlined),
  audit('Nhật ký quyền', Icons.history);

  const _Tab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AdminConsole extends StatefulWidget {
  const AdminConsole({
    super.key,
    required this.repository,
    this.accountName,
    this.onSignOut,
  });

  final AdminRepository repository;
  final String? accountName;
  final Future<void> Function()? onSignOut;

  @override
  State<AdminConsole> createState() => _AdminConsoleState();
}

class _AdminConsoleState extends State<AdminConsole> {
  static const _themeKey = 'admin_home_directory_dark';
  final _scroll = ScrollController();
  final _houseSearch = TextEditingController();
  final _accountSearch = TextEditingController();
  final _deviceSearch = TextEditingController();
  final _eventSearch = TextEditingController();
  late Future<_Json> _data;
  Future<_Json>? _telemetry;
  bool _sortHousesAscending = true;
  int _housePage = 0;
  final _auditSearch = TextEditingController();
  _Tab _tab = _Tab.overview;
  _House? _house;
  bool _readOnly = false;
  bool _dark = true;
  bool _themeChanged = false;
  bool _busy = false;
  bool _alerts = false;
  bool _stale = false;
  String _eventKind = '';
  int _eventLimit = 20;
  int _eventHours = 0;
  int _offset = 0;
  String _accountQuery = '';
  bool? _locked;

  AdminRepository get _repo => widget.repository;
  bool get _legacyHouse => _house != null && _readOnly;
  List<_Tab> get _tabs => _house == null
      ? _Tab.values
      : const [_Tab.overview, _Tab.devices, _Tab.events];

  @override
  void initState() {
    super.initState();
    _data = _load();
    _restoreTheme();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _houseSearch.dispose();
    _accountSearch.dispose();
    _deviceSearch.dispose();
    _eventSearch.dispose();
    _auditSearch.dispose();
    super.dispose();
  }

  Future<void> _restoreTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && !_themeChanged) {
        setState(() => _dark = prefs.getBool(_themeKey) ?? true);
      }
    } catch (_) {
      // Theme preferences are optional.
    }
  }

  Future<void> _toggleTheme() async {
    setState(() {
      _themeChanged = true;
      _dark = !_dark;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) await prefs.setBool(_themeKey, _dark);
    } catch (_) {
      // Keep the selected theme for the current session.
    }
  }

  Future<_Json> _load() {
    final future = switch (_tab) {
      _Tab.houses => Future<_Json>.sync(_repo.homes),
      _Tab.accounts => Future<_Json>.sync(
        () => _repo.accounts(_accountQuery, _offset),
      ),
      _ when _legacyHouse => Future<_Json>.value({}),
      _ => _telemetry ??= Future<_Json>.sync(
        () => _repo.dashboard(homeId: _house?.id),
      ),
    };
    // A request can fail before the next frame attaches the FutureBuilder.
    future.ignore();
    return future;
  }

  void _update(VoidCallback update) => setState(update);

  void _reload() {
    setState(() {
      _telemetry = null;
      _data = _load();
    });
  }

  void _select(_Tab tab) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _tab = tab;
      _data = _load();
    });
  }

  void _setHouse(_House? house, {bool readOnly = false}) {
    _telemetry = null;
    _house = house;
    _readOnly = readOnly;
    _deviceSearch.clear();
    _eventSearch.clear();
    _eventHours = 0;
    _stale = false;
    _alerts = false;
    _eventKind = '';
    _eventLimit = 20;
    _select(house == null ? _Tab.houses : _Tab.overview);
  }

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action, {
    String? success,
    bool refresh = true,
  }) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    String? message;
    try {
      await action();
      if (!mounted) return;
      if (refresh) _reload();
      message = success;
    } on PostgrestException catch (error) {
      if (!mounted) return;
      if (error.code == '42501') _reload();
      message = switch (error.code) {
        '42501' => 'Quyền quản trị hoặc dữ liệu truy cập đã thay đổi.',
        '23505' => 'Chủ nhà hoặc ESP32 đã được gán cho nhà khác.',
        '22023' => error.message,
        _ => 'Thao tác chưa hoàn tất. Vui lòng thử lại.',
      };
    } catch (_) {
      message = 'Thao tác chưa hoàn tất. Vui lòng thử lại.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (context.mounted && message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: adminTheme(_dark),
    child: Builder(
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return PopScope(
          canPop: _house == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _house != null) _setHouse(null);
          },
          child: LayoutBuilder(
            builder: (context, size) {
              final desktop = size.maxWidth >= 900;
              return Scaffold(
                appBar: desktop
                    ? null
                    : AppBar(
                        leading: _house == null
                            ? null
                            : BackButton(onPressed: () => _setHouse(null)),
                        title: Text(
                          _house?.name ?? 'IoTHome · Quản trị',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        actions: _toolbar(context, includeSignOut: true),
                      ),
                body: SafeArea(
                  child: Row(
                    children: [
                      if (desktop) _sidebar(context),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!desktop) _mobileNav(context),
                            if (_busy)
                              const LinearProgressIndicator(minHeight: 2),
                            Expanded(
                              child: Scrollbar(
                                controller: _scroll,
                                child: SingleChildScrollView(
                                  controller: _scroll,
                                  padding: EdgeInsets.fromLTRB(
                                    desktop ? 32 : 16,
                                    desktop ? 28 : 18,
                                    desktop ? 32 : 16,
                                    28,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1320,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          if (desktop)
                                            Row(
                                              children: [
                                                if (_house != null)
                                                  TextButton.icon(
                                                    onPressed: () =>
                                                        _setHouse(null),
                                                    icon: const Icon(
                                                      Icons.arrow_back,
                                                      size: 18,
                                                    ),
                                                    label: const Text(
                                                      'Danh sách nhà',
                                                    ),
                                                  )
                                                else ...[
                                                  Icon(
                                                    Icons
                                                        .admin_panel_settings_outlined,
                                                    size: 17,
                                                    color: colors.primary,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    'Quản trị hệ thống',
                                                    style: TextStyle(
                                                      color: colors
                                                          .onSurfaceVariant,
                                                    ),
                                                  ),
                                                ],
                                                const Spacer(),
                                                ..._toolbar(
                                                  context,
                                                  includeSignOut: false,
                                                ),
                                              ],
                                            ),
                                          _pageHeader(context, desktop),
                                          const SizedBox(height: 20),
                                          FutureBuilder<_Json>(
                                            future: _data,
                                            builder: (context, snapshot) {
                                              if (snapshot.connectionState !=
                                                  ConnectionState.done) {
                                                return const _Panel(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        'Đang tải dữ liệu quản trị…',
                                                      ),
                                                      SizedBox(height: 12),
                                                      LinearProgressIndicator(
                                                        minHeight: 3,
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              }
                                              if (snapshot.hasError ||
                                                  _legacyHouse) {
                                                return _loadError(
                                                  context,
                                                  snapshot.error,
                                                );
                                              }
                                              final data = snapshot.requireData;
                                              if (_house case final house?) {
                                                if (house.nodes.isEmpty &&
                                                    _rows(
                                                      data,
                                                      'devices',
                                                    ).isEmpty) {
                                                  return _unassignedHouse(
                                                    context,
                                                    house,
                                                  );
                                                }
                                              }
                                              return switch (_tab) {
                                                _Tab.overview => _overview(
                                                  context,
                                                  data,
                                                ),
                                                _Tab.houses => _houses(
                                                  context,
                                                  data,
                                                ),
                                                _Tab.devices => _devices(
                                                  context,
                                                  data,
                                                ),
                                                _Tab.events => _events(
                                                  context,
                                                  data,
                                                ),
                                                _Tab.accounts => _accounts(
                                                  context,
                                                  data,
                                                ),
                                                _Tab.audit => _audit(
                                                  context,
                                                  data,
                                                ),
                                              };
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    ),
  );

  Widget _loadError(BuildContext context, Object? error) {
    final code = error is PostgrestException ? error.code : null;
    final missingApi = _legacyHouse || code == 'PGRST202' || code == '42883';
    final (title, description) = switch (code) {
      '42501' => (
        'Cần quyền quản trị',
        'Tài khoản này không có quyền xem dữ liệu quản trị. Kiểm tra vai trò rồi đăng nhập lại.',
      ),
      '22023' when _house != null => (
        'Nhà không khả dụng',
        'Nhà đã khóa hoặc đã bị xóa. Kiểm tra lại từ danh sách nhà.',
      ),
      _ when missingApi => (
        _house == null
            ? 'API quản trị chưa sẵn sàng'
            : 'API xem dữ liệu theo nhà chưa sẵn sàng',
        _legacyHouse
            ? 'Cập nhật SUPABASE_ADMIN.sql để xem dữ liệu ESP32 của nhà này.'
            : 'Chạy toàn bộ SUPABASE_ADMIN.sql trong SQL Editor của dự án Supabase đang kết nối, rồi bấm Thử lại.',
      ),
      _ => (
        'Chưa tải được dữ liệu',
        'Kiểm tra kết nối tới Supabase rồi thử lại.',
      ),
    };
    final colors = Theme.of(context).colorScheme;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _IconTile(
            icon: missingApi ? Icons.dns_outlined : Icons.error_outline,
            color: adminWarningColor(colors),
          ),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 5),
          SelectableText(
            description,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
          if (code != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Mã Supabase · $code',
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!_legacyHouse)
                OutlinedButton.icon(
                  onPressed: _reload,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Thử lại'),
                ),
              if (_house != null)
                TextButton(
                  onPressed: () => _setHouse(null),
                  child: const Text('Về danh sách nhà'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

typedef _Json = Map<String, dynamic>;

List<_Json> _rows(_Json data, String key) =>
    (data[key] as List? ?? const []).whereType<_Json>().toList();

String _date(Object? value) {
  final date = DateTime.tryParse('$value')?.toLocal();
  if (date == null) return '—';
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}';
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding = const EdgeInsets.all(18)});
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(padding: padding, child: child),
  );
}
