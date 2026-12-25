import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'features/admin/admin_console.dart';
import 'features/admin/admin_repository.dart';
import 'features/auth/auth_page.dart';
import 'features/settings/account_page.dart';
import 'features/home/smart_home_screen.dart';
import 'features/home/home_access.dart';
import 'core/services/supabase_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SupabaseService.initialize();
  final supabase = await Supabase.initialize(
    url: SupabaseService.supabaseUrl,
    publishableKey: SupabaseService.supabaseAnonKey,
  );
  runApp(
    MyApp(
      auth: supabase.client.auth,
      adminRepository: SupabaseAdminRepository(supabase.client),
      loadHomes: () => supabase.client.rpc<List<dynamic>>('iothome_my_homes'),
    ),
  );
}

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    required this.auth,
    this.adminRepository,
    this.loadHomes,
  });

  final GoTrueClient auth;
  final AdminRepository? adminRepository;
  final HomeDirectoryLoader? loadHomes;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final _sessions = widget.auth.onAuthStateChange
      .map((event) => event.session)
      .handleError((Object error, StackTrace stackTrace) {});

  @override
  Widget build(BuildContext context) => StreamBuilder<Session?>(
    stream: _sessions,
    initialData: widget.auth.currentSession,
    builder: (context, snapshot) {
      final user = snapshot.data?.user;
      return MaterialApp(
        key: ValueKey(user?.id),
        title: 'Smart Home',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          fontFamily: 'Inter',
          colorScheme: const ColorScheme.dark(
            surface: Color(0xFF111827),
            primary: Color(0xFF2DD4BF),
          ),
          scaffoldBackgroundColor: const Color(0xFF0B0F14),
          inputDecorationTheme: const InputDecorationTheme(
            filled: true,
            fillColor: Color(0xFF0E151D),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
        ),
        home: user == null
            ? AuthPage(auth: widget.auth)
            : _SignedInHome(
                repository: widget.adminRepository,
                accountName: _accountLogin(user),
                auth: widget.auth,
                loadHomes: widget.loadHomes,
                onSignOut: () => widget.auth.signOut(scope: SignOutScope.local),
              ),
      );
    },
  );

  String? _accountLogin(User user) {
    final email = user.email?.trim().toLowerCase();
    if (email != null && email.isNotEmpty) {
      return RegExp(r'^[a-z0-9_]{3,32}@iothome\.invalid$').hasMatch(email)
          ? email.split('@').first
          : email;
    }
    final username = user.userMetadata?['username'];
    return username is String ? username.trim() : null;
  }
}

class _SignedInHome extends StatefulWidget {
  const _SignedInHome({
    required this.repository,
    required this.accountName,
    required this.onSignOut,
    required this.auth,
    required this.loadHomes,
  });

  final AdminRepository? repository;
  final String? accountName;
  final Future<void> Function() onSignOut;
  final GoTrueClient auth;
  final HomeDirectoryLoader? loadHomes;

  @override
  State<_SignedInHome> createState() => _SignedInHomeState();
}

class _SignedInHomeState extends State<_SignedInHome> {
  late Future<bool>? _admin = _checkAdmin();

  Future<bool>? _checkAdmin() {
    final repository = widget.repository;
    if (repository == null) return null;
    final request = Future<bool>.sync(repository.canManage);
    request.ignore();
    return request;
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _admin,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }

      if (snapshot.hasError) {
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Chưa kiểm tra được quyền tài khoản.'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        final request = _checkAdmin();
                        setState(() {
                          _admin = request;
                        });
                      },
                      child: const Text('Thử lại'),
                    ),
                    TextButton(
                      onPressed: () async {
                        try {
                          await widget.onSignOut();
                        } catch (_) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Chưa đăng xuất được.'),
                            ),
                          );
                        }
                      },
                      child: const Text('Đăng xuất'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      final repository = widget.repository;
      Widget accountPage(BuildContext context) => AccountPage(
        auth: widget.auth,
        login: widget.accountName,
        loadHomes: widget.loadHomes,
        onSignOut: widget.onSignOut,
        isAdmin: snapshot.data == true,
      );
      if (snapshot.data == true && repository != null) {
        return AdminConsole(
          repository: repository,
          accountPage: accountPage,
          accountName: widget.accountName,
          onSignOut: widget.onSignOut,
        );
      }

      if (widget.loadHomes case final loader?) {
        return HomeAccess(
          load: loader,
          accountPage: accountPage,
          builder: (device, choose) => SmartHomeScreen(
            key: ValueKey(device),
            assignedDevice: device,
            storageOwner:
                widget.auth.currentUser?.id ??
                widget.auth.currentSession!.user.id,
            chooseHome: choose,
            accountName: widget.accountName,
            onSignOut: widget.onSignOut,
            accountPage: accountPage,
          ),
        );
      }
      return SmartHomeScreen(
        accountName: widget.accountName,
        onSignOut: widget.onSignOut,
        accountPage: accountPage,
      );
    },
  );
}
