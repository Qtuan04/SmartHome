import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/features/admin/admin_console.dart';

import 'package:iot_controller/features/admin/admin_repository.dart';
import 'package:iot_controller/features/home/smart_home_screen.dart';
import 'package:iot_controller/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedInAuth extends GoTrueClient {
  _SignedInAuth()
    : super(url: 'https://example.invalid/auth/v1', autoRefreshToken: false);

  @override
  Session get currentSession => Session(
    accessToken: 'test-token',
    tokenType: 'bearer',
    user: const User(
      id: 'admin-user',
      appMetadata: {},
      userMetadata: {'username': 'tuannee2'},
      aud: 'authenticated',
      createdAt: '2026-12-04T09:00:00Z',
    ),
  );
}

class _Repository implements AdminRepository {
  _Repository({this.readOnly = false});

  final bool readOnly;
  bool locked = false;
  bool deleted = false;
  String? savedLogin;
  String? openedHomeId;
  int dashboardCalls = 0;
  bool scopedApiMissing = false;
  bool includeSilentNode = false;
  bool nodeAssigned = true;
  bool checkAssignment = false;

  @override
  Future<Map<String, dynamic>> homes() async => {
    'read_only': readOnly,
    'device_count': 6,
    'nodes': [
      {
        'device_id': 'esp32_smarthome_setup',
        'home_id': nodeAssigned ? 'home-id' : null,
      },
    ],
    'homes': [
      if (!deleted)
        {
          'id': 'home-id',
          'login': 'tuannee',
          'locked': locked,
          'device_count': 6,
          'members': [],
          'nodes': [
            if (nodeAssigned) 'esp32_smarthome_setup',
            if (includeSilentNode) 'esp32_no_data',
          ],
        },
    ],
  };

  @override
  Future<void> saveHome({
    String? id,
    required String login,
    required List<String> members,
    required List<String> nodes,
  }) async {
    savedLogin = login;
    if (checkAssignment) nodeAssigned = nodes.contains('esp32_smarthome_setup');
  }

  @override
  Future<void> changeHome(String id, String action) async {
    expect(id, 'home-id');
    deleted = action == 'delete';
    locked = action == 'lock';
  }

  @override
  Future<bool> canManage() async => true;

  bool admin = false;

  @override
  Future<Map<String, dynamic>> dashboard({String? homeId}) async {
    openedHomeId = homeId;
    dashboardCalls++;
    if (homeId != null && scopedApiMissing) {
      throw const PostgrestException(
        code: 'PGRST202',
        message: 'Missing scoped RPC',
      );
    }
    return {
      'generated_at': '2026-12-04T09:00:00Z',
      'messages_today': 46,
      'safety_today': 1,
      'accounts_total': 2,
      'admins_total': 1,
      'hourly': [
        for (var i = 0; i <= 23; i++)
          {
            'bucket': DateTime.utc(2026, 12, 3, 10 + i).toIso8601String(),
            'messages': i % 5,
            'alerts': i == 23 ? 1 : 0,
          },
      ],
      'safety_signals': [
        {
          'device_id': 'esp32_smarthome_setup',
          'entity': 'fire',
          'state': true,
          'occurred_at': '2026-12-04T08:59:00Z',
        },
      ],
      'audit': [
        {
          'actor': 'admin_test',
          'target': 'test_user',
          'is_admin': true,
          'changed_at': '2026-12-04T08:00:00Z',
        },
      ],
      'devices': [
        if (!checkAssignment || homeId == null || nodeAssigned)
          {
            'device_id': 'esp32_smarthome_setup',
            'last_seen': '2026-12-04T08:59:30Z',
            'messages_today': 46,
            'climate': {
              'temperature': 29,
              'humidity': 72,
              'recorded_at': '2026-12-04T08:59:20Z',
            },
          },
      ],
      'events': [
        {
          'device_id': 'esp32_smarthome_setup',
          'kind': 'safety',
          'entity': 'fire',
          'state': true,
          'occurred_at': '2026-12-04T08:59:00Z',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> accounts(String search, int offset) async => {
    'total': 1,
    'rows': [
      {
        'id': 'test-id',
        'login': 'test_user',
        'is_admin': admin,
        'is_self': false,
        'confirmed': true,
      },
    ],
  };

  @override
  Future<void> setRole(String id, bool value) async {
    expect(id, 'test-id');
    admin = value;
  }
}

void main() {
  Future<void> tap(WidgetTester tester, String label) async {
    final item = find.text(label).first;
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  testWidgets('Admin signs in to the console and manages a house', (
    tester,
  ) async {
    final auth = _SignedInAuth();
    final repository = _Repository();
    addTearDown(auth.dispose);
    await tester.pumpWidget(MyApp(auth: auth, adminRepository: repository));
    await tester.pumpAndSettle();

    expect(find.byType(AdminConsole), findsOneWidget);
    expect(find.byType(SmartHomeScreen), findsNothing);
    expect(find.byTooltip('Đăng xuất'), findsOneWidget);
    await tap(tester, 'Nhà');
    expect(find.text('Nhà của tuannee'), findsOneWidget);
    expect(find.text('Nhà của tuannee2'), findsNothing);
    await tap(tester, 'Thêm nhà');
    await tester.enterText(find.byType(TextFormField).first, 'chu_nha');
    await tap(tester, 'Lưu');
    expect(repository.savedLogin, 'chu_nha');

    await tap(tester, 'Xem vận hành');
    expect(repository.openedHomeId, 'home-id');
    expect(find.text('Lưu lượng và cảnh báo'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    Future<void> change(String label) async {
      await tester.tap(find.byTooltip('Thao tác nhà'));
      await tester.pumpAndSettle();
      await tap(tester, label);
      await tap(tester, label);
    }

    await change('Khóa nhà');
    expect(repository.locked, true);
    await change('Mở khóa');
    expect(repository.locked, false);
    await change('Xóa nhà');
    expect(find.text('Chưa có nhà nào.'), findsOneWidget);
  });

  testWidgets('Legacy houses remain available read-only', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: _Repository(readOnly: true))),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    expect(find.textContaining('Chế độ chỉ xem'), findsOneWidget);
    expect(find.byTooltip('Thao tác nhà'), findsNothing);
    final create = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Thêm nhà'),
    );
    expect(create.onPressed, isNull);
    await tap(tester, 'Chi tiết nhà');
    expect(find.text('Cấu hình Nhà của tuannee'), findsOneWidget);
    expect(find.text('Lưu'), findsNothing);
    await tap(tester, 'Đóng');
    await tap(tester, 'Xem vận hành');
    expect(
      find.textContaining('để xem dữ liệu ESP32 của nhà này'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Assigns the available ESP32 from an empty house and reloads scoped data',
    (tester) async {
      final repository = _Repository()
        ..checkAssignment = true
        ..nodeAssigned = false;
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Nhà');
      await tap(tester, 'Xem vận hành');
      expect(find.text('Nhà chưa được gán ESP32'), findsOneWidget);
      expect(find.text('0 / 0'), findsNothing);

      await tap(tester, 'Gán ESP32');
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        true,
      );
      await tap(tester, 'Lưu');
      expect(repository.nodeAssigned, true);
      expect(repository.savedLogin, 'tuannee');
      expect(repository.openedHomeId, 'home-id');
      expect(find.text('1 / 1'), findsOneWidget);
      expect(find.text('Lưu lượng và cảnh báo'), findsOneWidget);
    },
  );

  testWidgets('Missing house RPC can be retried without showing system data', (
    tester,
  ) async {
    final repository = _Repository()
      ..includeSilentNode = true
      ..scopedApiMissing = true;
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: repository)),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    await tap(tester, 'Xem vận hành');
    expect(find.text('API xem dữ liệu theo nhà chưa sẵn sàng'), findsOneWidget);
    expect(find.text('Lưu lượng và cảnh báo'), findsNothing);
    expect(repository.openedHomeId, 'home-id');

    repository.scopedApiMissing = false;
    await tap(tester, 'Thử lại');
    expect(find.text('1 / 2'), findsOneWidget);
    final calls = repository.dashboardCalls;
    await tap(tester, 'ESP32');
    expect(find.text('esp32_no_data'), findsOneWidget);
    expect(find.text('Chưa có dữ liệu'), findsOneWidget);
    expect(repository.dashboardCalls, calls);
    await tester.tap(find.byTooltip('Làm mới'));
    await tester.pumpAndSettle();
    expect(repository.dashboardCalls, calls + 1);
    expect(repository.openedHomeId, 'home-id');
  });

  testWidgets('Operations links to safety events and ESP32 details', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: _Repository())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cảm biến lửa'), findsOneWidget);
    await tap(tester, 'Cảnh báo');
    expect(find.text('Tổng 1 cảnh báo'), findsOneWidget);
    await tap(tester, 'Xem nhật ký cảnh báo');
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Chỉ cảnh báo'))
          .selected,
      true,
    );
    await tap(tester, 'Cảm biến lửa · Phát hiện nguy hiểm');
    expect(find.textContaining('Ghi nhận lúc'), findsOneWidget);
    await tap(tester, 'Đóng');
    await tap(tester, 'ESP32');
    await tester.tap(find.byTooltip('Chi tiết esp32_smarthome_setup'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nhiệt độ và độ ẩm'), findsOneWidget);
    await tap(tester, 'Đóng');
    await tap(tester, 'Nhật ký quyền');
    expect(find.text('Cấp quyền · test_user'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 1200.0]) {
    testWidgets('House search and role changes at width $width', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'admin_home_directory_dark': true,
      });
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      tester.view.physicalSize = Size(width, 840);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Repository();
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Nhà');
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.pumpAndSettle();
      expect(find.text('Không tìm thấy nhà phù hợp.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'tuan');
      await tester.pumpAndSettle();
      expect(find.text('Nhà của tuannee'), findsOneWidget);

      await tap(tester, 'Tài khoản');
      expect(
        Theme.of(tester.element(find.byType(Scaffold))).brightness,
        Brightness.dark,
      );
      expect(find.text('test_user'), findsOneWidget);
      await tap(tester, 'Cấp quyền');
      expect(repository.admin, false);
      await tester.tap(find.widgetWithText(FilledButton, 'Cấp quyền'));
      await tester.pumpAndSettle();
      expect(repository.admin, true);
      expect(find.text('Thu hồi'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
