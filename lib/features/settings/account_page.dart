import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef HomeDirectoryLoader = Future<List<dynamic>> Function();

class AccountPage extends StatefulWidget {
  const AccountPage({
    super.key,
    required this.auth,
    required this.login,
    required this.loadHomes,
    required this.onSignOut,
    this.isAdmin = false,
  });

  final GoTrueClient auth;
  final String? login;
  final HomeDirectoryLoader? loadHomes;
  final Future<void> Function() onSignOut;
  final bool isAdmin;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late User? _user = widget.auth.currentUser;
  late Future<List<dynamic>>? _homes = _loadHomes();
  bool _signingOut = false;

  Future<List<dynamic>>? _loadHomes() {
    final load = widget.loadHomes;
    return load == null ? null : Future<List<dynamic>>.sync(load);
  }

  String get _displayName {
    final name = _user?.userMetadata?['display_name'];
    return name is String ? name.trim() : '';
  }

  String _date(String? value) {
    final date = DateTime.tryParse(value ?? '')?.toLocal();
    if (date == null) return 'Chưa có thông tin';
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(date.day)}/${pad(date.month)}/${date.year} · '
        '${pad(date.hour)}:${pad(date.minute)}';
  }

  Future<void> _edit({required bool password}) async {
    final user = await showDialog<User>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AccountEditDialog(
        auth: widget.auth,
        password: password,
        displayName: _displayName,
      ),
    );
    if (!mounted || user == null) return;
    setState(() => _user = user);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(password ? 'Đã đổi mật khẩu.' : 'Đã cập nhật hồ sơ.'),
      ),
    );
  }

  Future<void> _signOut() async {
    setState(() => _signingOut = true);
    try {
      await widget.onSignOut();
    } catch (_) {
      if (!mounted) return;
      setState(() => _signingOut = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa đăng xuất được. Vui lòng thử lại.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final login = widget.login ?? 'Người dùng Smart Home';
    final email = _user?.email;
    return Scaffold(
      appBar: AppBar(title: const Text('Tài khoản')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              _AccountSection(
                title: 'Hồ sơ',
                children: [
                  ListTile(
                    leading: const Icon(Icons.account_circle_outlined),
                    title: Text(_displayName.isEmpty ? login : _displayName),
                    subtitle: Text(
                      widget.isAdmin
                          ? 'Quản trị viên Smart Home'
                          : 'Người dùng Smart Home',
                    ),
                  ),
                  _info('Tên đăng nhập', login),
                  if (email != null &&
                      email != login &&
                      !email.endsWith('@iothome.invalid'))
                    _info('Email', email),
                  _info('Ngày tạo tài khoản', _date(_user?.createdAt)),
                  TextButton.icon(
                    onPressed: _signingOut
                        ? null
                        : () => _edit(password: false),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Sửa tên hiển thị'),
                  ),
                ],
              ),
              _AccountSection(
                title: 'Bảo mật',
                children: [
                  if (email != null)
                    _info(
                      'Xác nhận tài khoản',
                      _user?.emailConfirmedAt == null
                          ? 'Chưa xác nhận'
                          : 'Đã xác nhận',
                    ),
                  _info('Đăng nhập gần nhất', _date(_user?.lastSignInAt)),
                  if (email != null)
                    ListTile(
                      leading: const Icon(Icons.lock_outline),
                      title: const Text('Đổi mật khẩu'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _signingOut ? null : () => _edit(password: true),
                    ),
                ],
              ),
              if (_homes != null)
                _AccountSection(
                  title: 'Nhà của tôi',
                  action: IconButton(
                    tooltip: 'Làm mới danh sách nhà',
                    onPressed: () => setState(() {
                      _homes = _loadHomes();
                    }),
                    icon: const Icon(Icons.refresh),
                  ),
                  children: [
                    FutureBuilder<List<dynamic>>(
                      future: _homes,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          final error = snapshot.error;
                          return ListTile(
                            title: Text(
                              error is PostgrestException &&
                                      (error.code == 'PGRST202' ||
                                          error.code == '42883')
                                  ? 'Danh sách nhà chưa được bật trên máy chủ.'
                                  : 'Chưa tải được danh sách nhà. Hãy thử làm mới.',
                            ),
                          );
                        }
                        final homes = snapshot.requireData
                            .cast<Map<String, dynamic>>();
                        if (homes.isEmpty) {
                          return const ListTile(
                            title: Text('Bạn chưa được gán vào nhà nào.'),
                          );
                        }
                        return Column(
                          children: [for (final house in homes) _house(house)],
                        );
                      },
                    ),
                  ],
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _signingOut ? null : _signOut,
                  icon: const Icon(Icons.logout),
                  label: Text(_signingOut ? 'Đang đăng xuất…' : 'Đăng xuất'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _info(String label, String value) => ListTile(
    dense: true,
    title: Text(label),
    subtitle: SelectableText(value),
  );

  Widget _house(Map<String, dynamic> house) {
    final members = (house['members'] as List).cast<Map<String, dynamic>>();
    final nodes = (house['nodes'] as List).cast<String>();
    final role = house['is_owner'] == true ? 'Chủ nhà' : 'Thành viên';
    final status = house['locked'] == true ? ' · Đã khóa trong quản trị' : '';
    return ExpansionTile(
      leading: const Icon(Icons.home_outlined),
      title: Text(house['name'] as String),
      subtitle: Text(
        '$role$status\n${members.length} người · ${nodes.length} ESP32',
      ),
      children: [
        _info(
          'ESP32 được gán',
          nodes.isEmpty ? 'Chưa gán ESP32' : nodes.join('\n'),
        ),
        _info(
          'Thành viên',
          members
              .map((member) {
                final memberRole = member['is_owner'] == true
                    ? 'Chủ nhà'
                    : 'Thành viên';
                if (member['is_self'] == true) return 'Bạn · $memberRole';
                final name = member['name'];
                return name == null ? memberRole : '$name · $memberRole';
              })
              .join('\n'),
        ),
      ],
    );
  }
}

class _AccountSection extends StatelessWidget {
  const _AccountSection({
    required this.title,
    required this.children,
    this.action,
  });

  final String title;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: Text(title, style: Theme.of(context).textTheme.titleMedium),
          trailing: action,
        ),
        const Divider(height: 1),
        ...children,
      ],
    ),
  );
}

class _AccountEditDialog extends StatefulWidget {
  const _AccountEditDialog({
    required this.auth,
    required this.password,
    required this.displayName,
  });

  final GoTrueClient auth;
  final bool password;
  final String displayName;

  @override
  State<_AccountEditDialog> createState() => _AccountEditDialogState();
}

class _AccountEditDialogState extends State<_AccountEditDialog> {
  final _form = GlobalKey<FormState>();
  late final _value = TextEditingController(
    text: widget.password ? '' : widget.displayName,
  );
  final _current = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    _current.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final response = await widget.auth.updateUser(
        widget.password
            ? UserAttributes(
                password: _value.text,
                currentPassword: _current.text,
              )
            : UserAttributes(data: {'display_name': _value.text.trim()}),
      );
      if (!mounted) return;
      Navigator.of(context).pop(response.user);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = switch (error) {
          AuthException(
            code: 'invalid_credentials' || 'invalid_current_password',
          ) =>
            'Mật khẩu hiện tại không đúng.',
          AuthException(code: 'weak_password') =>
            'Mật khẩu mới chưa đáp ứng yêu cầu bảo mật.',
          AuthException(code: 'same_password') =>
            'Hãy chọn mật khẩu khác mật khẩu hiện tại.',
          AuthException(code: 'reauthentication_needed') =>
            'Hãy đăng nhập lại rồi thực hiện đổi mật khẩu.',
          _ => 'Chưa lưu được thay đổi. Vui lòng thử lại.',
        };
      });
    }
  }

  Widget _secret(
    TextEditingController controller,
    String label,
    String? Function(String) validate, {
    required String autofill,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: controller,
      enabled: !_busy,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: [autofill],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) => validate(value ?? ''),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      scrollable: true,
      title: Text(widget.password ? 'Đổi mật khẩu' : 'Sửa tên hiển thị'),
      content: SizedBox(
        width: 420,
        child: AutofillGroup(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.password) ...[
                  _secret(
                    _current,
                    'Mật khẩu hiện tại',
                    (value) => value.isEmpty ? 'Nhập mật khẩu hiện tại.' : null,
                    autofill: AutofillHints.password,
                  ),
                  _secret(_value, 'Mật khẩu mới', (value) {
                    if (value.length < 8) return 'Nhập ít nhất 8 ký tự.';
                    if (value == _current.text) {
                      return 'Nhập mật khẩu khác mật khẩu hiện tại.';
                    }
                    return null;
                  }, autofill: AutofillHints.newPassword),
                  _secret(
                    _confirmation,
                    'Nhập lại mật khẩu mới',
                    (value) => value != _value.text
                        ? 'Mật khẩu nhập lại chưa khớp.'
                        : null,
                    autofill: AutofillHints.newPassword,
                  ),
                ] else
                  TextFormField(
                    controller: _value,
                    enabled: !_busy,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Tên hiển thị',
                      helperText: 'Để trống để dùng tên đăng nhập.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                if (_error case final error?)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Đang lưu…' : 'Lưu'),
        ),
      ],
    ),
  );
}
