part of 'admin_console.dart';

const _labels = {
  'create': 'Thêm tài khoản',
  'edit': 'Sửa tên hiển thị',
  'membership': 'Quyền vào nhà',
  'reset': 'Đặt lại mật khẩu',
  'lock': 'Khóa tài khoản',
  'unlock': 'Mở khóa tài khoản',
  'delete': 'Xóa tài khoản',
};

extension _AccountActions on _AdminConsoleState {
  Widget _accountMenu(BuildContext context, _Json user) =>
      PopupMenuButton<String>(
        tooltip: 'Quản lý ${user['login']}',
        enabled: !_busy,
        onSelected: (action) {
          if (action == 'role') {
            _changeRole(context, user);
          } else {
            _manage(context, action, user);
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'role',
            enabled:
                user['banned'] != true &&
                (user['is_admin'] == true || user['confirmed'] == true),
            child: Text(
              user['is_admin'] == true
                  ? 'Thu hồi quyền quản trị'
                  : 'Cấp quyền quản trị',
            ),
          ),
          if (user['is_admin'] != true)
            for (final (action, icon) in [
              ('edit', Icons.edit_outlined),
              if (user['login'] != user['id'])
                ('membership', Icons.home_work_outlined),
              ('reset', Icons.password),
              if (user['banned'] == true)
                ('unlock', Icons.lock_open)
              else
                ('lock', Icons.lock_outline),
              ('delete', Icons.delete_outline),
            ])
              PopupMenuItem(
                value: action,
                child: Row(
                  children: [
                    Icon(
                      icon,
                      color: action == 'delete'
                          ? Theme.of(context).colorScheme.error
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Flexible(child: Text(_labels[action]!)),
                  ],
                ),
              ),
        ],
      );

  Future<void> _membership(BuildContext context, String login) async {
    _Json? directory;
    await _run(context, () async {
      directory = await _repo.homes();
    }, refresh: false);
    if (!context.mounted || directory == null || _tab != _Tab.accounts) return;
    final houses = _rows(directory!, 'homes').map(_House.new).toList();
    final selected = await showDialog<_House>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Quyền vào nhà'),
        scrollable: true,
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Tài khoản · $login',
                style: Theme.of(dialog).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              if (directory!['read_only'] == true ||
                  houses.any((h) => h.revision == null))
                const Text(
                  'Cập nhật SUPABASE_ADMIN.sql để chỉnh sửa quyền vào nhà.',
                )
              else if (houses.isEmpty)
                const Text('Chưa có nhà. Mở mục Nhà để tạo nhà trước.')
              else
                for (final house in houses)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    enabled: !house.locked && house.login != login,
                    onTap: () => Navigator.pop(dialog, house),
                    title: Text(house.name),
                    subtitle: Text(
                      [
                        if (house.locked) 'Nhà đã khóa',
                        if (house.login == login)
                          'Chủ nhà'
                        else if (house.members.contains(login))
                          'Thành viên'
                        else
                          'Chưa tham gia',
                        '${house.nodes.length} ESP32',
                      ].join(' · '),
                    ),
                    trailing: house.locked || house.login == login
                        ? Icon(
                            house.locked
                                ? Icons.lock_outline
                                : Icons.home_outlined,
                          )
                        : Text(
                            house.members.contains(login)
                                ? 'Gỡ khỏi nhà'
                                : 'Thêm vào nhà',
                            style: Theme.of(dialog).textTheme.labelLarge,
                          ),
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
    );
    if (!context.mounted || selected == null) return;
    final remove = selected.members.contains(login);
    final verb = remove ? 'Gỡ thành viên' : 'Thêm thành viên';
    final ok = await _confirm(
      context,
      '$verb?',
      '$login sẽ ${remove ? "mất" : "có"} quyền truy cập ${selected.name}.\n\n'
          '${selected.nodes.isEmpty ? "Nhà chưa có ESP32." : selected.nodes.join("\n")}',
      verb,
    );
    if (!ok || !context.mounted) return;
    await _run(
      context,
      () => _repo.saveHome(
        id: selected.id,
        revision: selected.revision,
        login: selected.login,
        nodes: selected.nodes,
        members: remove
            ? selected.members.where((m) => m != login).toList()
            : [...selected.members, login],
      ),
      success: '$verb thành công · ${selected.name}',
    );
  }

  Future<void> _manage(BuildContext context, String action, _Json? user) async {
    final login = user?['login'];
    if (action == 'membership') {
      await _membership(context, login as String);
      return;
    }
    if (action == 'delete' &&
        _rows(user!, 'homes').any((h) => h['is_owner'] == true)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Tài khoản còn đứng tên nhà. Hãy chuyển chủ nhà trước khi xóa.',
          ),
        ),
      );
      return;
    }
    final payload = <String, dynamic>{
      'action': action,
      if (user != null) ...{'id': user['id'], 'login': login},
    };
    if (action == 'lock' || action == 'unlock') {
      final ok = await _confirm(
        context,
        '${_labels[action]}?',
        action == 'lock'
            ? '$login sẽ không thể đăng nhập. Phiên đang mở mất quyền điều khiển khi kiểm tra lại.'
            : 'Cho phép $login đăng nhập trở lại và truy cập các nhà đã gán.',
        _labels[action]!,
      );
      if (!ok) return;
    } else {
      final result = await showDialog<_Json>(
        context: context,
        barrierDismissible: false,
        builder: (_) =>
            _AccountEditor(action: action, user: user, repository: _repo),
      );
      if (result == null) return;
      payload.addAll(result);
    }
    if (!context.mounted || !mounted) return;
    await _run(context, () async {
      await _repo.manageAccount(payload);
      if (!mounted) return;
      if (action == 'create' || action == 'delete') {
        _offset = 0;
        _accountFilter = 'all';
        _accountQuery = action == 'create' ? payload['login'] as String : '';
        _accountSearch.text = _accountQuery;
      }
    }, success: '${_labels[action]} thành công · ${payload['login']}');
  }
}

class _AccountEditor extends StatefulWidget {
  const _AccountEditor({
    required this.action,
    required this.user,
    required this.repository,
  });
  final String action;
  final _Json? user;
  final AdminRepository repository;
  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  final form = GlobalKey<FormState>();
  final password = TextEditingController();
  late final homes = widget.repository.homes();
  bool admin = false, hidden = true;
  String login = '', name = '';
  String? home;
  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = widget.action;
    final creating = action == 'create';
    final deleting = action == 'delete';
    final resetting = action == 'reset';
    final needsPassword = creating || resetting;
    final hasName = creating || action == 'edit';
    final target = widget.user?['login'];

    void submit() {
      if (!form.currentState!.validate()) return;
      form.currentState!.save();
      Navigator.pop(context, <String, dynamic>{
        if (creating) ...{'login': login, 'admin': admin, 'home': home},
        if (hasName) 'name': name,
        if (needsPassword) 'password': password.text,
      });
    }

    return AlertDialog(
      scrollable: true,
      title: Text(_labels[action]!),
      content: SizedBox(
        width: 410,
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (resetting) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text('$target'),
                  subtitle: const Text('Tài khoản cần đặt lại mật khẩu'),
                ),
                const SizedBox(height: 12),
              ] else if (!creating)
                Text(
                  'Tên đăng nhập · $target',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (deleting) ...[
                const SizedBox(height: 12),
                const Text(
                  'Tài khoản và tư cách thành viên sẽ bị xóa vĩnh viễn. Nhập đúng tên đăng nhập để xác nhận.',
                ),
                TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Xác nhận tên đăng nhập',
                  ),
                  validator: (v) =>
                      v == target ? null : 'Tên đăng nhập chưa khớp.',
                ),
              ],
              if (creating)
                TextFormField(
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'Tên đăng nhập',
                    helperText: '3–32 chữ không dấu, số hoặc dấu gạch dưới',
                  ),
                  validator: (v) =>
                      RegExp(r'^[a-zA-Z0-9_]{3,32}$').hasMatch(v!.trim())
                      ? null
                      : 'Tên đăng nhập không hợp lệ.',
                  onSaved: (v) => login = v!.trim().toLowerCase(),
                ),
              if (hasName)
                TextFormField(
                  initialValue: widget.user?['display_name'] as String?,
                  decoration: const InputDecoration(labelText: 'Tên hiển thị'),
                  validator: (v) => v!.trim().isEmpty || v.trim().length > 80
                      ? 'Nhập từ 1 đến 80 ký tự.'
                      : null,
                  onSaved: (v) => name = v!.trim(),
                ),
              if (needsPassword) ...[
                TextFormField(
                  controller: password,
                  autofocus: resetting,
                  textInputAction: TextInputAction.next,
                  obscureText: hidden,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu mới',
                    helperText: 'Từ 8 đến 72 ký tự',
                    prefixIcon: resetting
                        ? const Icon(Icons.lock_outline)
                        : null,
                    suffixIcon: IconButton(
                      tooltip: hidden ? 'Hiện mật khẩu' : 'Ẩn mật khẩu',
                      onPressed: () => setState(() => hidden = !hidden),
                      icon: Icon(
                        hidden
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (v) => v!.trim().length < 8 || v.length > 72
                      ? 'Nhập từ 8 đến 72 ký tự.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  obscureText: hidden,
                  textInputAction: resetting
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onFieldSubmitted: resetting ? (_) => submit() : null,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Nhập lại mật khẩu',
                    prefixIcon: resetting
                        ? const Icon(Icons.lock_outline)
                        : null,
                  ),
                  validator: (v) =>
                      v == password.text ? null : 'Mật khẩu chưa khớp.',
                ),
              ],
              if (creating) ...[
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Cấp quyền quản trị'),
                  subtitle: Text(
                    admin
                        ? 'Có quyền quản lý toàn hệ thống.'
                        : 'Người dùng Smart Home',
                  ),
                  value: admin,
                  onChanged: (v) => setState(() {
                    admin = v;
                    home = null;
                  }),
                ),
                if (!admin)
                  FutureBuilder<_Json>(
                    future: homes,
                    builder: (context, snapshot) {
                      if (snapshot.hasError ||
                          snapshot.data?['read_only'] == true) {
                        return const Text(
                          'Không tải được danh mục. Bạn có thể gán nhà sau.',
                        );
                      }
                      if (!snapshot.hasData) {
                        return const LinearProgressIndicator();
                      }
                      final options = _rows(
                        snapshot.data!,
                        'homes',
                      ).where((h) => h['locked'] == false);
                      return DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: home ?? '',
                        decoration: const InputDecoration(
                          labelText: 'Thành viên của nhà',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Gán sau'),
                          ),
                          for (final item in options)
                            DropdownMenuItem(
                              value: item['id'] as String,
                              child: Text(
                                'Nhà của ${item['login']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => home = v == '' ? null : v,
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          style: deleting
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                )
              : null,
          onPressed: submit,
          child: Text(
            deleting
                ? 'Xóa vĩnh viễn'
                : creating
                ? 'Tạo tài khoản'
                : resetting
                ? 'Đặt mật khẩu mới'
                : 'Lưu thay đổi',
          ),
        ),
      ],
    );
  }
}
