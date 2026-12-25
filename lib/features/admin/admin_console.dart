import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/widgets/home_palette.dart';
import 'admin_repository.dart';
import 'admin_theme.dart';

part 'admin_houses.dart';
part 'admin_widgets.dart';
part 'admin_operations.dart';
part 'admin_records.dart';
part 'admin_diagnostics.dart';
part 'admin_health.dart';
part 'admin_fleet.dart';
part 'admin_issues.dart';
part 'admin_service.dart';
part 'admin_snapshot.dart';
part 'admin_house_overview.dart';
part 'admin_picker.dart';
part 'account_editor.dart';
part 'bridge_diagnostics.dart';

enum _Tab {
  overview('Tổng quan', Icons.space_dashboard_outlined),
  houses('Nhà', Icons.home_work_outlined),
  devices('ESP32', Icons.developer_board_outlined),
  events('Sự kiện', Icons.receipt_long_outlined),
  accounts('Tài khoản', Icons.manage_accounts_outlined),
  audit('Nhật ký quản trị', Icons.history);

  const _Tab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AdminConsole extends StatefulWidget {
  const AdminConsole({
    super.key,
    required this.repository,
    this.accountName,
    this.accountPage,
    this.onSignOut,
  });

  final AdminRepository repository;
  final String? accountName;
  final WidgetBuilder? accountPage;
  final Future<void> Function()? onSignOut;

  @override
  State<AdminConsole> createState() => _AdminConsoleState();
}

class _AdminConsoleState extends State<AdminConsole> {
  static const _themeKey = 'admin_home_directory_dark';
  static const _refreshInterval = Duration(seconds: 30);
  final _scroll = ScrollController();
  final _activeMobileTab = GlobalKey();
  final _houseSearch = TextEditingController();
  final _accountSearch = TextEditingController();
  final _deviceSearch = TextEditingController();
  final _eventSearch = TextEditingController();
  late Future<_Json> _data;
  Future<_Json>? _telemetry;
  Future<_Json>? _telemetryLoading;
  DateTime? _telemetryRequestedAt;
  Timer? _refreshTimer;
  Future<_Json>? _backgroundRequest;
  _Json? _liveTelemetry;
  bool _refreshFailed = false;
  String _houseSort = 'Ưu tiên xử lý', _houseFilter = 'Tất cả';
  int _housePage = 0;
  final _auditSearch = TextEditingController();
  _Tab _tab = _Tab.overview;
  _House? _house;
  bool _readOnly = false;
  bool _dark = true;
  bool _themeChanged = false;
  bool _busy = false;
  bool _alerts = false;
  _DeviceHealth? _healthFilter;
  String _fleetSort = 'Ưu tiên xử lý', _fleetGroup = 'Tất cả';
  bool _unassignedOnly = false;
  int _devicePage = 0;
  String? _snapshotId;
  String _eventEntity = '';
  String _eventKind = '';
  final List<_Json?> _eventPages = [null];
  int _eventHours = 0;
  String _eventQuery = '';
  String? _eventDevice;
  int _offset = 0;
  String _accountQuery = '';
  String _accountFilter = 'all';
  int _auditOffset = 0;
  String _auditQuery = '';
  String _auditGroup = '';
  bool? _locked;

  AdminRepository get _repo => widget.repository;
  bool get _legacyHouse => _house != null && _readOnly;
  List<_Tab> get _tabs => _house == null
      ? const [
          _Tab.overview,
          _Tab.houses,
          _Tab.devices,
          _Tab.accounts,
          _Tab.audit,
        ]
      : const [_Tab.overview, _Tab.devices, _Tab.events];

  @override
  void initState() {
    super.initState();
    _data = _load();
    _restoreTheme();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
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
      _ when _legacyHouse => Future<_Json>.value({}),
      _Tab.houses => Future<_Json>.sync(_repo.homes),
      _Tab.accounts => Future<_Json>.sync(
        () => _repo.accounts(_accountQuery, _offset, filter: _accountFilter),
      ),
      _Tab.events => Future<_Json>.sync(
        () => _repo.events(
          homeId: _house?.id,
          kind: _eventEntity.isEmpty ? _eventKind : '$_eventKind.$_eventEntity',
          alertsOnly: _alerts,
          hours: _eventHours,
          search: _eventQuery,
          deviceId: _eventDevice,
          beforeAt: _eventPages.last?['at'] as String?,
          beforeId: _eventPages.last?['id'] as String?,
        ),
      ),
      _Tab.audit => Future<_Json>.sync(
        () => _repo.audit(_auditQuery, _auditGroup, _auditOffset),
      ),
      _ => _loadTelemetry(),
    };
    // Don't reuse a previous dashboard after a scoped request loses access.
    future.then<void>(
      (_) {},
      onError: (Object error) {
        if (identical(_data, future) &&
            error is PostgrestException &&
            (error.code == '42501' || error.code == '22023')) {
          _telemetry = null;
        }
      },
    );
    return future;
  }

  void _syncSelectedDevice(_Json data) {
    final nodes = _nodes(data);
    if (!nodes.any((node) => node['device_id'] == _snapshotId)) {
      _snapshotId = nodes.firstOrNull?['device_id'] as String?;
    }
  }

  Future<_Json> _loadTelemetry() {
    final now = DateTime.now();
    final requestedAt = _telemetryRequestedAt;
    if (_telemetry == null ||
        requestedAt == null ||
        (_telemetryLoading == null &&
            now.difference(requestedAt) >= _refreshInterval)) {
      _telemetryRequestedAt = now;
      final request = _telemetry = _telemetryLoading = Future<_Json>.sync(
        () => _repo.dashboard(homeId: _house?.id),
      );
      request
          .then<void>(
            (snapshot) {
              if (mounted && identical(_telemetry, request)) {
                _syncSelectedDevice(snapshot);
              }
            },
            onError: (Object error) {
              if (identical(_telemetry, request)) _telemetry = null;
            },
          )
          .whenComplete(() {
            if (identical(_telemetryLoading, request)) _telemetryLoading = null;
          })
          .ignore();
    }
    return _telemetry!;
  }

  void _toggleAutoRefresh(bool enabled) {
    setState(() {
      _refreshTimer?.cancel();
      _refreshTimer = enabled
          ? Timer.periodic(_refreshInterval, (_) => _updateTelemetry())
          : null;
    });
  }

  bool get _usesTelemetry => _tab == _Tab.overview || _tab == _Tab.devices;

  Future<void> _updateTelemetry() async {
    final route = ModalRoute.of(context);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!_usesTelemetry ||
        _legacyHouse ||
        _busy ||
        _telemetryLoading != null ||
        _backgroundRequest != null ||
        route?.isCurrent == false ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }

    final page = _data;
    final timer = _refreshTimer;
    final request = _backgroundRequest = Future<_Json>.sync(
      () => _repo.dashboard(homeId: _house?.id),
    );
    final tab = _tab;
    bool samePage() =>
        mounted &&
        identical(_refreshTimer, timer) &&
        _tab == tab &&
        identical(page, _data);
    try {
      final snapshot = await request;
      if (!samePage()) return;
      setState(() {
        _syncSelectedDevice(snapshot);
        _liveTelemetry = snapshot;
        _telemetry = Future<_Json>.value(snapshot);
        _telemetryRequestedAt = DateTime.now();
        _refreshFailed = false;
      });
    } catch (error) {
      if (!samePage()) return;
      setState(() {
        if (error case PostgrestException(code: '42501' || '22023')) {
          _liveTelemetry = null;
          _telemetry = null;
          _data = request;
        } else {
          _refreshFailed = true;
        }
      });
    } finally {
      _backgroundRequest = null;
    }
  }

  void _update(VoidCallback update) => setState(update);

  void _reload() {
    setState(() {
      _telemetry = null;
      _liveTelemetry = null;
      _refreshFailed = false;
      _data = _load();
    });
  }

  void _select(_Tab tab) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _tab = tab;
      _liveTelemetry = null;
      _refreshFailed = false;
      _data = _load();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_activeMobileTab.currentContext case final item? when mounted) {
        Scrollable.ensureVisible(item, alignment: .5);
      }
    });
  }

  void _setHouse(
    _House? house, {
    bool readOnly = false,
    _Tab tab = _Tab.overview,
    String deviceQuery = '',
    bool fromPicker = false,
  }) {
    _telemetry = null;
    _house = house;
    _readOnly = readOnly;
    _deviceSearch.text = deviceQuery;
    _snapshotId = null;
    _resetEventFilters();
    _fleetGroup = 'Tất cả';
    _healthFilter = null;
    _unassignedOnly = false;
    _devicePage = 0;
    _select(house == null && !fromPicker ? _Tab.houses : tab);
  }

  void _resetEventFilters() {
    _eventSearch.clear();
    _eventQuery = '';
    _eventDevice = null;
    _eventHours = 0;
    _alerts = false;
    _eventKind = '';
    _eventEntity = '';
    _eventPages
      ..clear()
      ..add(null);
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
    } on AccountFailure catch (error) {
      if (!mounted) return;
      _reload();
      message = error.message;
    } on PostgrestException catch (error) {
      if (!mounted) return;
      if (error.code == '42501' || error.code == '40001') _reload();
      message = switch (error.code) {
        '42501' => 'Quyền quản trị hoặc dữ liệu truy cập đã thay đổi.',
        '40001' =>
          'Nhà đã thay đổi ở phiên khác. Đã yêu cầu tải lại danh sách.',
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
        return PopScope(
          canPop: _house == null && _tab == _Tab.overview,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_house != null) {
              _setHouse(null);
            } else if (_tab != _Tab.overview) {
              _select(_Tab.overview);
            }
          },
          child: LayoutBuilder(
            builder: (context, size) {
              final desktop = size.maxWidth >= 900;
              final compact = size.maxWidth < 1050;
              return Scaffold(
                appBar: desktop
                    ? null
                    : AppBar(
                        leading: _house == null
                            ? null
                            : BackButton(onPressed: () => _setHouse(null)),
                        titleSpacing: _house == null ? 16 : 0,
                        title: _scopeButton(context, mobile: true),
                        actions: _toolbar(context, includeSignOut: true),
                      ),
                body: SafeArea(
                  top: desktop,
                  child: Row(
                    children: [
                      if (desktop)
                        if (compact)
                          _compactSidebar(context)
                        else
                          _sidebar(context),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (desktop)
                              _desktopToolbar(context)
                            else
                              _mobileNav(context),
                            if (_busy)
                              const LinearProgressIndicator(minHeight: 2),
                            Expanded(
                              child: Scrollbar(
                                controller: _scroll,
                                child: SingleChildScrollView(
                                  controller: _scroll,
                                  padding: EdgeInsets.fromLTRB(
                                    desktop ? 32 : 16,
                                    desktop ? 28 : 20,
                                    desktop ? 32 : 16,
                                    28,
                                  ),
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 1280,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _pageHeader(context, desktop),
                                          SizedBox(
                                            height: _usesTelemetry ? 4 : 18,
                                          ),
                                          _pageContent(),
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

  Widget _pageContent() => FutureBuilder<_Json>(
    future: _data,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Đang tải dữ liệu quản trị…'),
              SizedBox(height: 12),
              LinearProgressIndicator(minHeight: 3),
            ],
          ),
        );
      }
      if ((snapshot.hasError && _liveTelemetry == null) || _legacyHouse) {
        return _loadError(context, snapshot.error);
      }
      final data = _liveTelemetry ?? snapshot.requireData;
      if (_house case final house?
          when _tab == _Tab.devices && _nodes(data).isEmpty) {
        return _unassignedHouse(context, house);
      }
      final content = switch (_tab) {
        _Tab.overview => _overview(context, data),
        _Tab.houses => _houses(context, data),
        _Tab.devices => _devices(context, data),
        _Tab.events => _events(context, data),
        _Tab.accounts => _accounts(context, data),
        _Tab.audit => _audit(context, data),
      };
      if (!_usesTelemetry) return content;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _overviewRefresh(context, data['generated_at']),
          const SizedBox(height: 12),
          content,
        ],
      );
    },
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

final _accentGroups = <String, String>{
  'àáảãạăằắẳẵặâầấẩẫậ': 'a',
  'èéẻẽẹêềếểễệ': 'e',
  'ìíỉĩị': 'i',
  'òóỏõọôồốổỗộơờớởỡợ': 'o',
  'ùúủũụưừứửữự': 'u',
  'ỳýỷỹỵ': 'y',
  'đ': 'd',
};
final _searchLetters = {
  for (final group in _accentGroups.entries)
    for (final letter in group.key.split('')) letter: group.value,
};
final _accents = RegExp(r'[\u0300-\u036f]');

String _searchText(String value) => value
    .trim()
    .toLowerCase()
    .replaceAll(_accents, '')
    .split('')
    .map((letter) => _searchLetters[letter] ?? letter)
    .join();

String _dateTime(Object? value) => _date(value, seconds: true);

String _date(Object? value, {bool seconds = false}) {
  final date = DateTime.tryParse('$value')?.toLocal();
  if (date == null) return '—';
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} ${two(date.hour)}:${two(date.minute)}${seconds ? ':${two(date.second)}' : ''}';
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
