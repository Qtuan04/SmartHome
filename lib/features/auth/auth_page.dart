import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, required this.auth});

  final GoTrueClient auth;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _registering = false;
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _switchMode() {
    setState(() {
      _registering = !_registering;
      _obscure = true;
      _error = null;
      _password.clear();
      _confirmation.clear();
    });
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final username = _username.text.trim().toLowerCase();
    // Supabase uses an email identifier for password authentication.
    final email = username.contains('@')
        ? username
        : '$username@iothome.invalid';
    try {
      if (_registering) {
        final response = await widget.auth.signUp(
          email: email,
          password: _password.text,
          data: {'username': username},
        );
        if (!mounted || response.session != null) return;
        setState(
          () => _error =
              'Dịch vụ chưa cấp phiên đăng nhập. Vui lòng liên hệ quản trị viên.',
        );
      } else {
        await widget.auth.signInWithPassword(
          email: email,
          password: _password.text,
        );
      }
    } on AuthException catch (error) {
      if (!mounted) return;
      setState(
        () => _error = switch (error.code) {
          'invalid_credentials' => 'Tên đăng nhập hoặc mật khẩu không đúng.',
          'email_not_confirmed' =>
            'Tài khoản chưa được kích hoạt. Vui lòng liên hệ quản trị viên.',
          'weak_password' => 'Mật khẩu chưa đáp ứng yêu cầu bảo mật.',
          'email_address_invalid' ||
          'email_address_not_authorized' ||
          'unexpected_failure' when _registering =>
            'Chưa thể tạo tài khoản. Quản trị viên cần kiểm tra chế độ xác nhận trong Supabase.',
          'over_email_send_rate_limit' =>
            'Supabase đang giới hạn gửi thư. Quản trị viên cần tắt Confirm email để đăng ký bằng tên đăng nhập.',
          'over_request_rate_limit' =>
            'Có quá nhiều yêu cầu. Vui lòng thử lại sau.',
          'user_already_exists' ||
          'email_exists' => 'Tên đăng nhập đã được sử dụng.',
          'email_provider_disabled' =>
            'Đăng ký đang bị tắt. Quản trị viên cần bật nhà cung cấp Email trong Supabase.',
          'signup_disabled' => 'Dịch vụ đang tạm đóng đăng ký.',
          _ => 'Chưa thể hoàn tất. Kiểm tra kết nối rồi thử lại.',
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa kết nối được dịch vụ tài khoản.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = _registering ? 'Tạo tài khoản' : 'Đăng nhập';
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF123333), Color(0xFF0B0F14), Color(0xFF111827)],
            stops: [0, .55, 1],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (constraints.maxHeight - 48)
                        .clamp(0, double.infinity)
                        .toDouble(),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(15),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                color: colors.primary.withValues(alpha: .16),
                                border: Border.all(
                                  color: colors.primary.withValues(alpha: .35),
                                ),
                              ),
                              child: Icon(
                                Icons.home_rounded,
                                size: 32,
                                color: colors.primary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Smart Home',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 24),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xFF131A22),
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: const Color(0xFF24303D),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Form(
                                key: _form,
                                child: AutofillGroup(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        title,
                                        style: Theme.of(
                                          context,
                                        ).textTheme.titleLarge,
                                      ),
                                      const SizedBox(height: 20),
                                      TextFormField(
                                        enabled: !_busy,
                                        controller: _username,
                                        textInputAction: TextInputAction.next,
                                        autocorrect: false,
                                        enableSuggestions: false,
                                        autofillHints: const [
                                          AutofillHints.username,
                                        ],
                                        decoration: const InputDecoration(
                                          labelText: 'Tên đăng nhập',
                                          prefixIcon: Icon(
                                            Icons.person_outline_rounded,
                                          ),
                                        ),
                                        validator: (value) {
                                          final username = value?.trim() ?? '';
                                          if (username.isEmpty) {
                                            return 'Nhập tên đăng nhập.';
                                          }
                                          if (!_registering &&
                                              RegExp(
                                                r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                              ).hasMatch(username)) {
                                            return null;
                                          }
                                          return RegExp(
                                                r'^[a-zA-Z0-9_]{3,32}$',
                                              ).hasMatch(username)
                                              ? null
                                              : 'Dùng 3–32 ký tự gồm chữ không dấu, số hoặc dấu gạch dưới.';
                                        },
                                      ),
                                      const SizedBox(height: 14),
                                      TextFormField(
                                        enabled: !_busy,
                                        controller: _password,
                                        obscureText: _obscure,
                                        textInputAction: _registering
                                            ? TextInputAction.next
                                            : TextInputAction.done,
                                        autofillHints: [
                                          _registering
                                              ? AutofillHints.newPassword
                                              : AutofillHints.password,
                                        ],
                                        onFieldSubmitted: _registering
                                            ? null
                                            : (_) => _submit(),
                                        decoration: InputDecoration(
                                          labelText: 'Mật khẩu',
                                          prefixIcon: const Icon(
                                            Icons.lock_outline_rounded,
                                          ),
                                          suffixIcon: IconButton(
                                            tooltip: _obscure
                                                ? 'Hiện mật khẩu'
                                                : 'Ẩn mật khẩu',
                                            onPressed: () => setState(
                                              () => _obscure = !_obscure,
                                            ),
                                            icon: Icon(
                                              _obscure
                                                  ? Icons.visibility_outlined
                                                  : Icons
                                                        .visibility_off_outlined,
                                            ),
                                          ),
                                        ),
                                        validator: (value) {
                                          if (value == null || value.isEmpty) {
                                            return 'Nhập mật khẩu.';
                                          }
                                          if (_registering &&
                                              value.length < 6) {
                                            return 'Dùng ít nhất 6 ký tự.';
                                          }
                                          return null;
                                        },
                                      ),
                                      if (_registering) ...[
                                        const SizedBox(height: 14),
                                        TextFormField(
                                          enabled: !_busy,
                                          controller: _confirmation,
                                          obscureText: _obscure,
                                          textInputAction: TextInputAction.done,
                                          onFieldSubmitted: (_) => _submit(),
                                          decoration: const InputDecoration(
                                            labelText: 'Nhập lại mật khẩu',
                                            prefixIcon: Icon(
                                              Icons.lock_reset_rounded,
                                            ),
                                          ),
                                          validator: (value) {
                                            if (value == null ||
                                                value.isEmpty) {
                                              return 'Nhập lại mật khẩu.';
                                            }
                                            if (value != _password.text) {
                                              return 'Mật khẩu chưa khớp.';
                                            }
                                            return null;
                                          },
                                        ),
                                      ],
                                      if (_error case final error?) ...[
                                        const SizedBox(height: 14),
                                        Semantics(
                                          liveRegion: true,
                                          child: Text(
                                            error,
                                            style: TextStyle(
                                              color: colors.error,
                                            ),
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 20),
                                      FilledButton(
                                        onPressed: _busy ? null : _submit,
                                        style: FilledButton.styleFrom(
                                          foregroundColor: const Color(
                                            0xFF04201C,
                                          ),
                                          minimumSize: const Size.fromHeight(
                                            48,
                                          ),
                                        ),
                                        child: _busy
                                            ? const SizedBox.square(
                                                dimension: 20,
                                                child:
                                                    CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                    ),
                                              )
                                            : Text(title),
                                      ),
                                      const SizedBox(height: 6),
                                      TextButton(
                                        onPressed: _busy ? null : _switchMode,
                                        child: Text(
                                          _registering
                                              ? 'Đã có tài khoản? Đăng nhập'
                                              : 'Chưa có tài khoản? Đăng ký',
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
