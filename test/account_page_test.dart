import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/features/settings/account_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Auth extends GoTrueClient {
  _Auth()
    : super(url: 'https://example.invalid/auth/v1', autoRefreshToken: false);

  UserAttributes? saved;

  @override
  Future<UserResponse> updateUser(
    UserAttributes attributes, {
    String? emailRedirectTo,
  }) async {
    saved = attributes;
    return UserResponse.fromJson(currentUser.toJson());
  }

  @override
  User get currentUser => const User(
    id: 'owner',
    appMetadata: {},
    userMetadata: {'display_name': 'Minh'},
    aud: 'authenticated',
    email: 'minh@iothome.invalid',
    emailConfirmedAt: '2026-12-01T09:00:00Z',
    createdAt: '2026-12-01T09:00:00Z',
  );
}

void main() {
  testWidgets('Refreshing the directory reflects admin membership changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1050);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _Auth();
    addTearDown(auth.dispose);
    var assigned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AccountPage(
          auth: auth,
          login: 'minh',
          onSignOut: () async {},
          loadHomes: () async => [
            if (assigned)
              {
                'name': 'Nhà của lan',
                'is_owner': false,
                'locked': false,
                'members': [
                  {'name': 'lan', 'is_owner': true, 'is_self': false},
                  {'name': 'minh', 'is_owner': false, 'is_self': true},
                ],
                'nodes': ['esp32_smarthome_demo'],
              },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bạn chưa được gán vào nhà nào.'), findsOneWidget);
    assigned = true;
    await tester.tap(find.byTooltip('Làm mới danh sách nhà'));
    await tester.pumpAndSettle();
    expect(find.text('Nhà của lan'), findsOneWidget);
    expect(
      find.textContaining('Thành viên\n2 người · 1 ESP32'),
      findsOneWidget,
    );
    assigned = false;
    await tester.tap(find.byTooltip('Làm mới danh sách nhà'));
    await tester.pumpAndSettle();
    expect(find.text('Nhà của lan'), findsNothing);
    expect(find.text('Bạn chưa được gán vào nhà nào.'), findsOneWidget);
  });

  testWidgets('Account shows assigned home and validates a password change', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _Auth();
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: AccountPage(
          auth: auth,
          login: 'minh',
          onSignOut: () async {},
          loadHomes: () async => [
            {
              'name': 'Nhà của minh',
              'is_owner': true,
              'locked': false,
              'nodes': ['esp32_smarthome_demo'],
              'members': [
                {'name': 'minh', 'is_self': true, 'is_owner': true},
                {'name': 'lan', 'is_self': false, 'is_owner': false},
              ],
            },
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Minh'), findsOneWidget);
    expect(find.text('minh@iothome.invalid'), findsNothing);

    final house = find.text('Nhà của minh');
    final pageScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(house, 200, scrollable: pageScroll);
    await tester.tap(house);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('lan · Thành viên'),
      120,
      scrollable: pageScroll,
    );
    expect(find.text('esp32_smarthome_demo'), findsOneWidget);
    expect(find.textContaining('Bạn · Chủ nhà'), findsOneWidget);

    final password = find.text('Đổi mật khẩu');
    await tester.scrollUntilVisible(password, -150, scrollable: pageScroll);
    await tester.tap(password);
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'old-password');
    await tester.enterText(fields.at(1), 'new-password');
    await tester.enterText(fields.at(2), 'different-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Mật khẩu nhập lại chưa khớp.'), findsOneWidget);
    expect(auth.saved, isNull);

    await tester.enterText(fields.at(2), 'new-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Lưu'));
    await tester.pumpAndSettle();
    expect(auth.saved?.currentPassword, 'old-password');
    expect(auth.saved?.password, 'new-password');
    expect(find.text('Đã đổi mật khẩu.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
