import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('Signed-out users can switch to registration on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = GoTrueClient(
      url: 'https://example.invalid/auth/v1',
      autoRefreshToken: false,
    );
    addTearDown(auth.dispose);
    await tester.pumpWidget(MyApp(auth: auth));

    expect(find.text('Đăng nhập'), findsWidgets);
    expect(find.text('Smart Home'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.tap(find.text('Chưa có tài khoản? Đăng ký'));
    await tester.pumpAndSettle();
    expect(find.text('Tên đăng nhập'), findsOneWidget);
    expect(find.text('Nhập lại mật khẩu'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(3));

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Test_User');
    await tester.enterText(fields.at(1), 'password-example');
    await tester.enterText(fields.at(2), 'different-password');
    final submit = find.widgetWithText(FilledButton, 'Tạo tài khoản');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Mật khẩu chưa khớp.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
