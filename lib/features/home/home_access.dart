import 'dart:async';
import 'package:flutter/material.dart';
import '../settings/account_page.dart';

typedef _Assignment = ({String name, String device, bool owner});

class HomeAccess extends StatefulWidget {
  const HomeAccess({
    super.key,
    required this.load,
    required this.builder,
    required this.accountPage,
  });
  final HomeDirectoryLoader load;
  final Widget Function(String device, VoidCallback choose) builder;
  final WidgetBuilder accountPage;

  @override
  State<HomeAccess> createState() => _HomeAccessState();
}

class _HomeAccessState extends State<HomeAccess> with WidgetsBindingObserver {
  late final Timer _timer;
  bool _loading = false, _failed = false, _locked = false, _hasHome = false;
  List<_Assignment>? _choices;
  _Assignment? _selected;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _timer.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final homes = await widget.load().timeout(const Duration(seconds: 8));
      if (!mounted) return;
      final options = <_Assignment>[];
      var unlocked = false;
      for (final home in homes.cast<Map<String, dynamic>>()) {
        if (home['locked'] != false) continue;
        unlocked = true;
        for (final device in (home['nodes'] as List).whereType<String>()) {
          if (!RegExp(r'^esp32_smarthome_[A-Za-z0-9_-]+$').hasMatch(device)) {
            continue;
          }
          options.add((
            name: home['name'] as String,
            device: device,
            owner: home['is_owner'] == true,
          ));
        }
      }
      final previous = _selected;
      final next = options.contains(previous)
          ? previous
          : options.length == 1 && previous == null
          ? options.single
          : null;
      if (previous != null && previous != next) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      setState(() {
        _hasHome = homes.isNotEmpty;
        _locked = _hasHome && !unlocked;
        _failed = false;
        _choices = options;
        _selected = next;
      });
    } catch (_) {
      if (!mounted) return;
      if (_selected != null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      setState(() {
        _failed = true;
        _selected = null;
        _choices = [];
      });
    } finally {
      _loading = false;
    }
  }

  Future<void> _choose() async {
    await _refresh();
    if (!mounted || _selected == null) return;
    final choice = await showDialog<_Assignment>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: const Text('Nhà và thiết bị'),
        children: [
          for (final item in _choices!)
            _tile(item, () => Navigator.pop(dialog, item)),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
    if (mounted && choice != null && _choices!.contains(choice)) {
      setState(() => _selected = choice);
    }
  }

  Widget _tile(_Assignment item, VoidCallback choose) => ListTile(
    leading: const Icon(Icons.home_outlined),
    title: Text(item.name),
    subtitle: Text('${item.owner ? "Chủ nhà" : "Thành viên"}\n${item.device}'),
    trailing: Icon(
      item == _selected ? Icons.check_circle : Icons.chevron_right,
    ),
    onTap: choose,
  );

  @override
  Widget build(BuildContext context) {
    if (_selected case final item?) return widget.builder(item.device, _choose);
    if (_choices == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final title = _failed
        ? 'Chưa xác minh được quyền truy cập'
        : _locked
        ? 'Nhà đã bị khóa'
        : !_hasHome
        ? 'Đang chờ cấp quyền vào nhà'
        : _choices!.isEmpty
        ? 'Nhà đang chờ gán ESP32'
        : 'Chọn nhà và thiết bị';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Smart Home'),
        actions: [
          IconButton(
            tooltip: 'Tài khoản',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: widget.accountPage),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              Icon(
                _failed ? Icons.cloud_off : Icons.home_work_outlined,
                size: 48,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              if (_choices!.isEmpty)
                Text(
                  _failed
                      ? 'Kiểm tra kết nối và thử lại.'
                      : 'Liên hệ quản trị viên với tên đăng nhập của bạn. Ứng dụng kiểm tra lại mỗi 15 giây.',
                  textAlign: TextAlign.center,
                ),
              for (final item in _choices!)
                _tile(item, () => setState(() => _selected = item)),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh),
                label: const Text('Kiểm tra lại'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
