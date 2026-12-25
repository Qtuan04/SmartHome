import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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

class _Repository implements AdminRepository, AdminServiceRepository {
  @override
  Future<Map<String, dynamic>> dailyReport(int days) async => {
    'days': [
      for (var i = 1; i <= days; i++)
        {
          'bucket': '2026-11-${i.toString().padLeft(2, '0')}',
          'messages': 1,
          'alerts': 0,
          'accounts': 2,
          'houses': 0,
          'gaps': 0,
        },
    ],
  };
  Map<String, dynamic>? resolution;
  Map<String, dynamic>? batchCloseRequest;
  List<Map<String, dynamic>> extraClosedPending = [];
  bool safetyBatchReady = false;
  String? generatedAtOverride;
  @override
  Future<Map<String, dynamic>> service(Map<String, dynamic> request) async {
    if (request['action'] == 'device_profile' || request['action'] == 'house') {
      houseRequest = request;
      return {'saved': true};
    }
    if (request['action'] == 'resolve') {
      resolution = request;
      return {'resolved': true};
    }
    if (request['action'] == 'close_safety') {
      batchCloseRequest = request;
      final events = (request['events'] as List).cast<String>().toSet();
      extraClosedPending.removeWhere((e) => events.contains(e['alert_id']));
      if (events.contains('101')) {
        reviewNote ??= request['result'] as String?;
        resolution = request;
      }
      return {'closed': events.length, 'skipped': 0};
    }
    return {
      'nodes': [
        {
          'device_id': 'esp32_smarthome_setup',
          'home_login': 'tuannee',
          'channels': [
            {'topic': 'esp32/sys/status', 'firmware': 'home-remote-v8'},
          ],
        },
      ],
      'jobs': [],
    };
  }

  final requests = <Map<String, dynamic>>[];
  @override
  Future<void> manageAccount(Map<String, dynamic> request) async {
    requests.add(request);
    if (request['action'] == 'lock') banned = true;
    if (request['action'] == 'unlock') banned = false;
  }

  _Repository({this.readOnly = false});

  final bool readOnly;
  bool locked = false;
  bool deleted = false;
  String? savedLogin;
  List<String>? savedMembers;
  String? openedHomeId;
  int dashboardCalls = 0;
  bool scopedApiMissing = false;
  bool includeSilentNode = false;
  bool nodeAssigned = true;
  bool checkAssignment = false;
  String? reviewNote;
  String? reviewedHomeId;
  String? eventDevice;
  String? beforeEventId;
  Object? accessError;
  Object? dashboardError;
  Object? eventsError;
  Object? deviceError;
  Completer<Map<String, dynamic>>? nextDashboard;
  int accountCount = 46;
  bool enhanced = true;
  bool doorAlarm = false;
  bool sensorFailure = false;
  String? deviceHome;
  int deviceCalls = 0;
  String? accountTerm;
  String? accountFilter;
  List<String>? savedNodes;
  String? savedRevision;
  final extraDevices = <Map<String, dynamic>>[];
  ({String? home, String kind, bool alerts, int hours, String search})?
  eventFilter;
  ({String group, String search, int offset})? auditFilter;

  static const _fireEvent = {
    'id': '101',
    'device_id': 'esp32_smarthome_setup',
    'kind': 'safety',
    'entity': 'fire',
    'state': true,
    'occurred_at': '2026-12-04T08:59:00Z',
  };

  bool profilesReady = false;
  Map<String, dynamic>? houseRequest;
  bool includeInventoryEntities = true;

  @override
  Future<Map<String, dynamic>> homes() async => {
    'profiles_ready': profilesReady,
    if (profilesReady) ...{
      'generated_at': '2026-12-04T09:00:00Z',
      'includes_environment_sensors': true,
    },
    'read_only': readOnly,
    'device_count': 6,
    'nodes': [
      {
        'device_id': 'esp32_smarthome_setup',
        if (profilesReady) ...{
          'last_seen': '2026-12-04T08:59:00Z',
          'states': [
            {..._fireEvent, 'entity': 'gas'},
          ],
          'channels': [],
        },
        'home_id': nodeAssigned ? 'home-id' : null,
        if (includeInventoryEntities)
          'entities': ['light', 'fan', 'door', 'gas', 'dht22', 'bh1750'],
      },
    ],
    'homes': [
      if (!deleted)
        {
          'id': 'home-id',
          if (profilesReady) 'profile': {'name': 'Nhà vườn'},
          'revision': 'v1',
          'login': 'tuannee',
          'locked': locked,
          'device_count': 6,
          'members': savedMembers ?? <String>[],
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
    String? revision,
    required String login,
    required List<String> members,
    required List<String> nodes,
  }) async {
    savedLogin = login;
    savedMembers = members;
    savedNodes = nodes;
    savedRevision = revision;
    if (checkAssignment) nodeAssigned = nodes.contains('esp32_smarthome_setup');
  }

  @override
  Future<void> changeHome(String id, String action, {String? revision}) async {
    expect(id, 'home-id');
    expect(revision, 'v1');
    deleted = action == 'delete';
    locked = action == 'lock';
  }

  @override
  Future<bool> canManage() async {
    if (accessError case final error?) throw error;
    return true;
  }

  bool admin = false, banned = false;
  bool recovered = false;

  @override
  Future<Map<String, dynamic>> dashboard({String? homeId}) async {
    openedHomeId = homeId;
    dashboardCalls++;
    if (nextDashboard case final pending?) {
      nextDashboard = null;
      return pending.future;
    }
    if (dashboardError case final error?) throw error;
    if (homeId != null && scopedApiMissing) {
      throw const PostgrestException(
        code: 'PGRST202',
        message: 'Missing scoped RPC',
      );
    }
    return {
      'generated_at': generatedAtOverride ?? '2026-12-04T09:00:00Z',
      'alert_review_ready': true,
      if (safetyBatchReady) 'safety_batch_ready': true,
      'entity_filters': enhanced,
      'messages_today': 46,
      'safety_today': 1,
      'accounts_total': accountCount,
      'admins_total': 1,
      if (homeId == null)
        'operations': {'houses': 1, 'locked': 0, 'devices': 4, 'sensors': 4},
      'hourly': [
        for (var i = 0; i <= 23; i++)
          {
            'bucket': DateTime.utc(2026, 12, 3, 10 + i).toIso8601String(),
            'messages': i % 5,
            'alerts': i == 23 ? 1 : 0,
          },
      ],
      'closed_pending': [
        if (recovered && reviewNote == null)
          {
            ..._fireEvent,
            'alert_id': '101',
            'started_at': '2026-12-04T08:58:55Z',
            'ended_at': '2026-12-04T08:59:00Z',
          },
        ...extraClosedPending,
      ],
      'awaiting_resolution': [
        if (recovered && reviewNote != null && resolution == null)
          {
            ..._fireEvent,
            'alert_id': '101',
            'acknowledged_at': '2026-12-04T09:00:00Z',
            'acknowledged_by': 'admin_test',
            'note': reviewNote,
            'ended_at': '2026-12-04T08:59:00Z',
          },
      ],
      'safety_signals': [
        {
          ..._fireEvent,
          if (recovered) 'state': false,
          'alert_id': '101',
          'started_at': '2026-12-04T08:59:00Z',
          if (reviewNote != null) ...{
            'acknowledged_at': '2026-12-04T09:00:00Z',
            'acknowledged_by': 'admin_test',
            'note': reviewNote,
          },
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
            'home_id': nodeAssigned ? 'home-id' : null,
            if (profilesReady) ...{
              'device_profiles_ready': true,
              'label': 'Bo mạch bếp',
              'location': 'Tầng trệt',
              'home_name': 'Nhà vườn',
            },
            'home_login': nodeAssigned ? 'tuannee' : null,
            'last_seen': '2026-12-04T08:59:30Z',
            'messages_today': 46,
            if (enhanced) ...{
              'channels': [
                {
                  'topic': 'esp32/device/state',
                  'porch_auto': true,
                  'door_alarm': doorAlarm,
                  'last_seen': '2026-12-04T08:59:30Z',
                },
                {
                  'topic': 'esp32/dht22/data',
                  'last_seen': '2026-12-04T08:59:30Z',
                  'status': sensorFailure ? 'FAIL' : 'OK',
                },
                {
                  'topic': 'esp32/bh1750/data',
                  'last_seen': '2026-12-04T08:59:30Z',
                  'status': 'OK',
                  'lux': 83.5,
                },
              ],
              'states': [
                for (final name in [
                  'light',
                  'fan',
                  'door',
                  'porch_light',
                  'gas',
                  'fire',
                ])
                  {
                    'entity': name,
                    'state': ['light', 'fire'].contains(name),
                    'occurred_at': '2026-12-04T08:59:30Z',
                  },
              ],
            },
            'climate': {
              'temperature': 29,
              'humidity': 72,
              'recorded_at': '2026-12-04T08:59:20Z',
            },
          },
        ...extraDevices,
      ],
      'events': [_fireEvent],
    };
  }

  @override
  Future<Map<String, dynamic>> events({
    String? homeId,
    required String kind,
    required bool alertsOnly,
    required int hours,
    required String search,
    String? deviceId,
    String? beforeAt,
    String? beforeId,
  }) async {
    eventDevice = deviceId;
    if (eventsError case final error?) throw error;
    beforeEventId = beforeId;
    eventFilter = (
      home: homeId,
      kind: kind,
      alerts: alertsOnly,
      hours: hours,
      search: search,
    );
    return {
      'entity_filters': enhanced,
      'rows': [if (beforeId == null) _fireEvent],
      'next': beforeId == null
          ? {'id': _fireEvent['id'], 'at': _fireEvent['occurred_at']}
          : null,
    };
  }

  @override
  Future<Map<String, dynamic>> device(String deviceId, {String? homeId}) async {
    deviceHome = homeId;
    deviceCalls++;
    if (deviceError case final error?) throw error;
    return {
      'generated_at': '2026-12-04T09:00:00Z',
      'channels': [
        {
          'topic': 'esp32/dht22/data',
          'status': 'FAIL',
          'last_seen': '2026-12-04T08:59:30Z',
        },
      ],
    };
  }

  @override
  Future<void> acknowledge(
    String eventId,
    String note, {
    String? homeId,
  }) async {
    expect(eventId, '101');
    reviewNote = note;
    reviewedHomeId = homeId;
  }

  @override
  Future<Map<String, dynamic>> audit(
    String search,
    String group,
    int offset,
  ) async {
    if (eventsError case final error?) throw error;
    auditFilter = (group: group, search: search, offset: offset);
    return {
      'total': 1,
      'rows': [
        if (group == 'home')
          {
            'category': 'home',
            'action': 'update',
            'actor': 'admin_test',
            'target': 'tuannee',
            'changed_at': '2026-12-04T08:30:00Z',
            'details': {
              'before': {'id': 'home-id', 'owner': 'tuannee'},
              'after': {
                'id': 'home-id',
                'owner': 'tuannee',
                'members': ['new_member'],
              },
            },
          }
        else
          {
            'category': 'role',
            'action': 'grant',
            'actor': 'admin_test',
            'target': 'test_user',
            'changed_at': '2026-12-04T08:00:00Z',
          },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> accounts(
    String search,
    int offset, {
    String filter = 'all',
  }) async {
    accountTerm = search;
    accountFilter = filter;
    return {
      'counts': {
        'all': 1,
        'pending': 0,
        'unassigned': 0,
        'admin': admin ? 1 : 0,
        'user': admin ? 0 : 1,
      },
      'total': 1,
      'rows': [
        {
          'id': 'test-id',
          'login': 'test_user',
          'display_name': 'Minh Anh',
          'is_admin': admin,
          'banned': banned,
          'is_self': false,
          'confirmed': true,
          'homes': [
            {'login': 'tuannee', 'is_owner': false, 'locked': false},
          ],
        },
      ],
    };
  }

  @override
  Future<void> setRole(String id, bool value) async {
    expect(id, 'test-id');
    admin = value;
  }
}

void main() {
  const capturePreview = bool.fromEnvironment('CAPTURE_ADMIN_PREVIEW');
  if (capturePreview) {
    TestWidgetsFlutterBinding.ensureInitialized();
    setUpAll(() async {
      await (FontLoader(
        'Inter',
      )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final item = find.text(label).first;
    await tester.ensureVisible(item);
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  Future<void> capture(
    WidgetTester tester,
    GlobalKey key,
    String filename,
  ) async {
    if (!capturePreview) return;
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        await Directory('build/previews').create(recursive: true);
        await File('build/previews/$filename').writeAsBytes(
          png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    });
  }

  testWidgets('Stops at the permission check and retries before showing data', (
    tester,
  ) async {
    final auth = _SignedInAuth();
    addTearDown(auth.dispose);
    final repository = _Repository()..accessError = StateError('Offline');
    await tester.pumpWidget(MyApp(auth: auth, adminRepository: repository));
    await tester.pumpAndSettle();
    expect(find.text('Chưa kiểm tra được quyền tài khoản.'), findsOneWidget);
    expect(find.byType(AdminConsole), findsNothing);
    expect(repository.dashboardCalls, 0);
    await tap(tester, 'Thử lại');
    expect(find.text('Chưa kiểm tra được quyền tài khoản.'), findsOneWidget);
    expect(repository.dashboardCalls, 0);
    repository.accessError = null;
    await tap(tester, 'Thử lại');
    expect(find.byType(AdminConsole), findsOneWidget);
    expect(repository.dashboardCalls, 1);
  });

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
    await tap(tester, 'Nhà của tuannee');
    expect(find.text('Tài khoản trong nhà (1)'), findsOneWidget);
    expect(find.text('Chủ nhà'), findsOneWidget);
    expect(find.text('esp32_smarthome_setup'), findsOneWidget);
    await tap(tester, 'Đóng');
    await tap(tester, 'Thêm nhà');
    await tester.enterText(find.byType(TextFormField).first, 'chu_nha');
    await tester.enterText(
      find.byType(TextFormField).last,
      ' Lan, AN, lan, chu_nha',
    );
    await tester.tap(find.byTooltip('Thêm thành viên'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'lan'), findsOneWidget);
    await tester.tap(find.byTooltip('Bỏ an khỏi nhà'));
    await tester.pumpAndSettle();
    await tap(tester, 'Lưu');
    expect(repository.savedLogin, 'chu_nha');
    expect(repository.savedMembers, ['lan']);

    await tap(tester, 'Xem vận hành');
    expect(repository.openedHomeId, 'home-id');
    expect(find.text('ESP32 gửi trong 2 phút'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    Future<void> change(String label) async {
      final menu = find.byTooltip('Thao tác nhà');
      await tester.ensureVisible(menu);
      await tester.tap(menu);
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

  testWidgets('An unassigned ESP32 can be assigned through the home editor', (
    tester,
  ) async {
    final repository = _Repository()
      ..nodeAssigned = false
      ..checkAssignment = true;
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: repository)),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    await tap(tester, '1 ESP32 chưa gán');
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Chưa gán nhà'))
          .selected,
      isTrue,
    );
    await tap(tester, 'esp32_smarthome_setup');
    await tap(tester, 'Gán vào nhà');
    await tap(tester, 'Nhà của tuannee');
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isTrue,
    );
    await tap(tester, 'Lưu');
    expect(repository.nodeAssigned, isTrue);
    expect(find.text('Không có ESP32 phù hợp với bộ lọc.'), findsOneWidget);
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
    await tap(tester, 'Nhà của tuannee');
    expect(find.text('Tài khoản trong nhà (1)'), findsOneWidget);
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
      expect(find.text('ESP32 gửi trong 2 phút'), findsOneWidget);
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
    expect(find.text('Hoạt động gần đây'), findsNothing);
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
    final repository = _Repository()..deviceError = StateError('Offline');
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: repository)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sự kiện'), findsNothing);
    expect(find.text('Cài đặt hệ thống'), findsNothing);
    await tap(tester, 'ESP32');
    await tester.tap(find.byTooltip('Chi tiết esp32_smarthome_setup'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nhiệt độ và độ ẩm'), findsOneWidget);
    expect(find.text('Chưa tải được chẩn đoán ESP32.'), findsOneWidget);
    repository.deviceError = null;
    await tap(tester, 'Thử lại');
    expect(find.textContaining('Cảm biến báo lỗi đọc'), findsOneWidget);
    await tap(tester, 'Đóng');
    await tap(tester, 'Nhật ký quản trị');
    expect(find.text('Cấp quyền · test_user'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Overview stays compact and links to ESP32 filters', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _Repository()
      ..extraDevices.addAll([
        {'device_id': 'esp32_old', 'last_seen': '2026-12-04T08:45:00Z'},
        {
          'device_id': 'esp32_silent',
          'home_login': 'tuannee',
          'home_id': 'home-id',
        },
      ]);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: key,
          child: AdminConsole(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Xem hàng đợi'), findsNothing);
    expect(find.text('Hoạt động gần đây'), findsOneWidget);
    expect(find.text('2 chưa có mẫu mới'), findsOneWidget);
    for (final label in [
      'Trạng thái nhận dữ liệu ESP32',
      'Vấn đề cần xử lý',
      'Trạng thái dịch vụ',
      'Bản tin MQTT',
      'Lưu lượng và cảnh báo',
      'Cảnh báo an toàn',
      'Cần xử lý',
    ]) {
      expect(find.textContaining(label), findsNothing);
    }
    expect(find.byKey(const ValueKey('admin-nav-safety')), findsNothing);

    await capture(tester, key, 'admin-overview.png');

    await tap(tester, 'ESP32 gửi trong 2 phút');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Mất liên lạc'));
    await tester.pumpAndSettle();
    expect(find.text('esp32_old'), findsOneWidget);
    expect(find.text('esp32_silent'), findsNothing);
    expect(find.text('esp32_smarthome_setup'), findsNothing);
    await tap(tester, 'Chưa có mẫu');
    expect(find.text('esp32_silent'), findsOneWidget);
    expect(find.text('Chưa có dữ liệu'), findsOneWidget);
    await tap(tester, 'Tất cả trạng thái');
    final unassigned = find.widgetWithText(FilterChip, 'Chưa gán nhà');
    await tester.tap(unassigned);
    await tester.pumpAndSettle();
    expect(find.text('esp32_old'), findsOneWidget);
    expect(find.text('esp32_silent'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mobile menu reaches admin tabs outside the visible strip', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: _Repository())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mở danh mục quản trị'));
    await tester.pumpAndSettle();
    final audit = find.byKey(const ValueKey('admin-menu-audit'));
    await tester.tap(audit);
    await tester.pumpAndSettle();
    expect(find.text('Nhật ký thao tác'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Auto refresh retains a snapshot only for recoverable failures', (
    tester,
  ) async {
    final repository = _Repository();
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: repository)),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 30));
    expect(repository.dashboardCalls, 1);
    await tap(tester, 'Tự làm mới mỗi 30 giây');

    repository.dashboardError = StateError('Offline');
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(repository.dashboardCalls, 2);
    expect(find.text('46'), findsOneWidget);
    expect(
      find.textContaining('Đang hiển thị dữ liệu lần tải gần nhất'),
      findsOneWidget,
    );
    repository.dashboardError = null;
    repository.accountCount = 63;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('63'), findsOneWidget);
    expect(
      find.textContaining('Đang hiển thị dữ liệu lần tải gần nhất'),
      findsNothing,
    );

    repository.dashboardError = const PostgrestException(
      code: '42501',
      message: 'Access changed',
    );
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('Cần quyền quản trị'), findsOneWidget);
    expect(find.text('63'), findsNothing);
  });

  testWidgets('Late automatic refresh cannot replace the selected house data', (
    tester,
  ) async {
    final repository = _Repository();
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: repository)),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Tự làm mới mỗi 30 giây');
    final oldOverview = Completer<Map<String, dynamic>>();
    repository.nextDashboard = oldOverview;
    await tester.pump(const Duration(seconds: 30));
    expect(repository.dashboardCalls, 2);

    await tap(tester, 'Nhà');
    await tap(tester, 'Xem vận hành');
    expect(repository.openedHomeId, 'home-id');
    oldOverview.complete({'accounts_total': 999});
    await tester.pumpAndSettle();
    expect(find.text('999'), findsNothing);
    expect(find.text('Tài khoản chủ nhà'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Event filters keep the house scope and reset the page cursor', (
    tester,
  ) async {
    final repository = _Repository();
    await tester.pumpWidget(
      MaterialApp(home: AdminConsole(repository: repository)),
    );
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    await tap(tester, 'Xem vận hành');
    await tap(tester, 'Sự kiện');
    await tap(tester, 'Chỉ cảnh báo');
    expect(repository.eventFilter, (
      home: 'home-id',
      kind: 'safety',
      alerts: true,
      hours: 0,
      search: '',
    ));
    final next = find.byTooltip('Trang sau');
    await tester.ensureVisible(next);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(repository.beforeEventId, '101');
    await tap(tester, 'Ra vào');
    expect(repository.beforeEventId, isNull);
    expect(repository.eventFilter?.kind, 'access');
    expect(repository.eventFilter?.alerts, false);
    await tester.enterText(find.byType(TextField), '  esp32_test  ');
    await tester.tap(find.byTooltip('Tìm sự kiện'));
    await tester.pumpAndSettle();
    expect(repository.eventFilter?.search, 'esp32_test');
    expect(repository.eventFilter?.home, 'home-id');
    await tap(tester, 'Xóa bộ lọc sự kiện');
    expect(repository.eventFilter, (
      home: 'home-id',
      kind: '',
      alerts: false,
      hours: 0,
      search: '',
    ));
  });

  testWidgets(
    'Audit filters and exposes the house configuration before and after',
    (tester) async {
      final repository = _Repository();
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repository)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Nhật ký quản trị');
      await tap(tester, 'Quản lý nhà');
      expect(repository.auditFilter, (group: 'home', search: '', offset: 0));
      await tap(tester, 'Cập nhật nhà · tuannee');
      expect(find.textContaining('Trước thay đổi\nMã nhà'), findsOneWidget);
      expect(find.textContaining('Sau thay đổi\nMã nhà'), findsOneWidget);
      expect(find.textContaining('Thành viên · new_member'), findsOneWidget);
    },
  );

  testWidgets('Profile uses the signed-in admin and the same home directory', (
    tester,
  ) async {
    final auth = _SignedInAuth();
    addTearDown(auth.dispose);
    await tester.pumpWidget(
      MyApp(
        auth: auth,
        adminRepository: _Repository(),
        loadHomes: () async => [],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Hồ sơ của tôi'));
    await tester.pumpAndSettle();
    expect(find.text('Quản trị viên Smart Home'), findsOneWidget);
    expect(find.text('Bạn chưa được gán vào nhà nào.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(AdminConsole), findsOneWidget);
    expect(find.byType(SmartHomeScreen), findsNothing);
  });

  testWidgets(
    'House picker scopes readings, entity history and cursor changes',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 970);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository();
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: AdminConsole(repository: repo, accountName: 'admin_test'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tổng quan vận hành'), findsOneWidget);
      expect(find.text('Nhà của tuannee'), findsNothing);
      expect(find.text('Trạng thái nhà'), findsNothing);
      expect(find.text('Tài khoản hệ thống'), findsNothing);
      await tester.tap(find.byTooltip('Chọn phạm vi giám sát'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'ESP32_SMARTHOME_SETUP');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Nhà của tuannee'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.openedHomeId, 'home-id');
      expect(find.text('Vận hành nhà'), findsOneWidget);
      expect(find.text('Nhà của tuannee'), findsOneWidget);
      expect(find.text('Trạng thái nhà'), findsOneWidget);
      expect(repo.deviceCalls, 0);
      expect(find.text('29 °C'), findsOneWidget);
      expect(find.text('83.5 lx'), findsOneWidget);
      expect(find.text('Đèn sân · Tự động'), findsOneWidget);
      expect(find.text('Lửa · Phát hiện'), findsOneWidget);
      await capture(tester, key, 'admin-house-monitor.png');
      await tap(tester, 'Đèn phòng');
      expect(repo.eventFilter?.kind, 'state.light');
      expect(repo.eventFilter?.home, 'home-id');
      expect(repo.eventDevice, 'esp32_smarthome_setup');
      final next = find.byTooltip('Trang sau');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(repo.beforeEventId, '101');
      await tap(tester, 'Quạt');
      expect(repo.eventFilter?.kind, 'state.fan');
      expect(repo.beforeEventId, isNull);
      await tap(tester, 'Ra vào');
      expect(repo.eventFilter?.kind, 'access');
      expect(repo.eventDevice, 'esp32_smarthome_setup');
      await tester.tap(find.byTooltip('Chọn phạm vi giám sát'));
      await tester.pumpAndSettle();
      await tap(tester, 'Toàn hệ thống');
      expect(repo.eventFilter?.home, isNull);
      expect(repo.eventDevice, isNull);
      expect(repo.eventFilter?.kind, '');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'House overview links stale warnings and recent activity to scoped history',
    (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository()
        ..doorAlarm = true
        ..generatedAtOverride = '2026-12-04T09:10:00Z';
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Chọn phạm vi giám sát'));
      await tester.pumpAndSettle();
      await tap(tester, 'Nhà của tuannee');
      expect(find.text('ESP32 cần chú ý'), findsOneWidget);
      expect(find.text('Thiết bị đã ghi nhận'), findsOneWidget);
      expect(find.text('Kênh cảm biến'), findsOneWidget);
      expect(find.text('Thành viên'), findsOneWidget);
      expect(find.text('Khí gas'), findsWidgets);
      expect(find.text('Lửa'), findsWidgets);
      expect(find.text('Thống kê vận hành'), findsOneWidget);
      expect(find.text('Sự kiện gần đây'), findsOneWidget);
      expect(find.text('Cảnh báo cửa · Chưa có mẫu mới'), findsOneWidget);
      await tap(tester, 'Đã phát hiện lửa · Chưa có mẫu mới');
      expect(repo.eventFilter?.home, 'home-id');
      expect(repo.eventFilter?.kind, 'safety.fire');
      expect(repo.eventFilter?.alerts, true);
      expect(repo.eventDevice, 'esp32_smarthome_setup');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Dashboard with older SQL uses the selected home and handles read errors',
    (tester) async {
      final repo = _Repository()..enhanced = false;
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repo)),
      );
      await tester.pumpAndSettle();
      expect(repo.deviceCalls, 0);
      await tap(tester, 'Nhà');
      await tap(tester, 'Xem vận hành');
      expect(repo.deviceHome, 'home-id');
      expect(find.text('Lỗi đọc'), findsNWidgets(2));
      expect(find.text('29 °C'), findsNothing);
      await tap(tester, 'Cửa chính');
      expect(repo.eventFilter?.kind, 'state');
      expect(repo.eventFilter?.home, 'home-id');
      expect(repo.eventDevice, 'esp32_smarthome_setup');
    },
  );

  testWidgets(
    'New controller sample does not hide missing readings or failed DHT',
    (tester) async {
      final repo = _Repository()..sensorFailure = true;
      repo.extraDevices.add({
        'device_id': 'esp32_second',
        'last_seen': '2026-12-04T08:59:00Z',
        'channels': <Map<String, dynamic>>[],
        'states': [
          {
            'entity': 'fire',
            'state': false,
            'occurred_at': '2026-12-04T08:20:00Z',
          },
        ],
      });
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Nhà');
      await tap(tester, 'Xem vận hành');
      expect(find.text('Lỗi đọc'), findsNWidgets(2));
      final picker = find.byKey(const ValueKey('admin-snapshot-device'));
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('esp32_second').last);
      await tester.pumpAndSettle();
      expect(find.text('Lửa · Mẫu cũ'), findsOneWidget);
      expect(find.text('Khí gas · Chưa có mẫu'), findsOneWidget);
      expect(find.text('Lỗi đọc'), findsNothing);
      await tap(tester, 'Lịch sử ra vào');
      expect(repo.eventFilter?.kind, 'access');
      expect(repo.eventDevice, 'esp32_second');
    },
  );

  testWidgets(
    'Account picker saves a login, reviews removals and supports cancel',
    (tester) async {
      final repo = _Repository();
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Nhà');
      await tester.ensureVisible(find.byTooltip('Thao tác nhà'));
      await tester.tap(find.byTooltip('Thao tác nhà'));
      await tester.pumpAndSettle();
      await tap(tester, 'Cấu hình');
      await tap(tester, 'Chọn thành viên');
      await tester.enterText(find.byType(TextField).last, 'Minh');
      await tester.tap(find.byTooltip('Tra cứu tài khoản'));
      await tester.pumpAndSettle();
      expect(repo.accountTerm, 'Minh');
      expect(find.textContaining('Minh Anh'), findsOneWidget);
      await tap(tester, 'test_user');
      expect(find.widgetWithText(InputChip, 'test_user'), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      await tap(tester, 'Lưu');
      expect(find.textContaining('Bỏ gán ESP32'), findsOneWidget);
      await tester.tap(find.text('Hủy').last);
      await tester.pumpAndSettle();
      expect(repo.savedMembers, isNull);
      await tap(tester, 'Lưu');
      await tap(tester, 'Lưu thay đổi');
      expect(repo.savedMembers, ['test_user']);
      expect(repo.savedNodes, isEmpty);
      expect(repo.savedRevision, 'v1');
    },
  );

  testWidgets(
    'Create a home member, edit profile, reset, lock, unlock and confirm removal',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository();
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'Tài khoản');
      await tap(tester, 'Thêm tài khoản');
      Future<void> input(int index, String value) async {
        final field = find.byType(TextFormField).at(index);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
      }

      await input(0, 'Demo_01');
      await input(1, 'Minh');
      await input(2, 'Example123!');
      await input(3, 'wrong');
      await tap(tester, 'Tạo tài khoản');
      expect(repo.requests, isEmpty);
      await input(3, 'Example123!');
      await tap(tester, 'Gán sau');
      await tester.tap(find.text('Nhà của tuannee').last);
      await tester.pumpAndSettle();
      await tap(tester, 'Tạo tài khoản');
      expect(repo.requests.single['login'], 'demo_01');
      expect(repo.requests.single['home'], 'home-id');
      Future<void> menu(String label) async {
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        final button = find.byTooltip('Quản lý test_user');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        await tap(tester, label);
      }

      await menu('Quyền vào nhà');
      await tap(tester, 'Nhà của tuannee');
      await tap(tester, 'Thêm thành viên');
      expect(repo.savedMembers, ['test_user']);
      expect(repo.savedRevision, 'v1');
      expect(repo.savedNodes, ['esp32_smarthome_setup']);
      await menu('Quyền vào nhà');
      await tap(tester, 'Nhà của tuannee');
      await tap(tester, 'Gỡ thành viên');
      expect(repo.savedMembers, isEmpty);
      await menu('Sửa tên hiển thị');
      await input(0, 'Lan');
      await tap(tester, 'Lưu thay đổi');
      expect(repo.requests.last['name'], 'Lan');
      await menu('Đặt lại mật khẩu');
      await input(0, 'NewExample1!');
      await input(1, 'NewExample1!');
      await tap(tester, 'Đặt mật khẩu mới');
      expect(repo.requests.last['action'], 'reset');
      for (final label in ['Khóa tài khoản', 'Mở khóa tài khoản']) {
        await menu(label);
        await tap(tester, label);
      }
      await menu('Xóa tài khoản');
      await input(0, 'other');
      await tap(tester, 'Xóa vĩnh viễn');
      expect(repo.requests.last['action'], 'unlock');
      await input(0, 'test_user');
      await tap(tester, 'Xóa vĩnh viễn');
      expect(repo.requests.last, {
        'action': 'delete',
        'id': 'test-id',
        'login': 'test_user',
      });
    },
  );
  testWidgets('Account filters, details and new home preserve the login', (
    tester,
  ) async {
    final repo = _Repository();
    await tester.pumpWidget(MaterialApp(home: AdminConsole(repository: repo)));
    await tester.pumpAndSettle();
    await tap(tester, 'Tài khoản');
    await tester.enterText(find.byType(TextField), 'Minh Anh');
    await tap(tester, 'Người dùng · 1');
    expect(repo.accountFilter, 'user');
    expect(repo.accountTerm, 'Minh Anh');
    await tap(tester, 'Xóa bộ lọc tài khoản');
    expect(repo.accountFilter, 'all');
    expect(repo.accountTerm, '');
    await tap(tester, 'test_user');
    await tap(tester, 'Tạo nhà cho tài khoản');
    expect(find.widgetWithText(TextFormField, 'test_user'), findsOneWidget);
    await tap(tester, 'Lưu');
    expect(repo.savedLogin, 'test_user');
    expect(repo.savedRevision, isNull);
  });

  testWidgets('The owner picker writes the selected account to the form', (
    tester,
  ) async {
    final repo = _Repository();
    await tester.pumpWidget(MaterialApp(home: AdminConsole(repository: repo)));
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    await tap(tester, 'Thêm nhà');
    await tester.tap(find.byTooltip('Chọn chủ nhà'));
    await tester.pumpAndSettle();
    await tap(tester, 'test_user');
    expect(find.widgetWithText(TextFormField, 'test_user'), findsOneWidget);
    await tap(tester, 'Lưu');
    expect(repo.savedLogin, 'test_user');
    expect(repo.savedMembers, isEmpty);
  });

  testWidgets(
    'An access error on another tab invalidates the dashboard cache',
    (tester) async {
      final repo = _Repository();
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repo)),
      );
      await tester.pumpAndSettle();
      expect(find.text('ESP32 gửi trong 2 phút'), findsOneWidget);
      repo.eventsError = repo.dashboardError = const PostgrestException(
        message: 'permission changed',
        code: '42501',
      );
      await tap(tester, 'Nhật ký quản trị');
      expect(find.text('Cần quyền quản trị'), findsOneWidget);
      await tap(tester, 'Tổng quan');
      expect(repo.dashboardCalls, 2);
      expect(find.text('Hoạt động gần đây'), findsNothing);
      expect(find.text('Cần quyền quản trị'), findsOneWidget);
    },
  );

  testWidgets('Legacy diagnostics can recover without losing the dashboard', (
    tester,
  ) async {
    final repo = _Repository()
      ..enhanced = false
      ..deviceError = StateError('Offline');
    await tester.pumpWidget(MaterialApp(home: AdminConsole(repository: repo)));
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    await tap(tester, 'Xem vận hành');
    repo.deviceError = null;
    await tap(tester, 'Thử lại');
    expect(repo.deviceCalls, 2);
    expect(repo.dashboardCalls, 2);
    expect(find.text('Lỗi đọc'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('House profile, safety priority and guided creation', (
    tester,
  ) async {
    final repo = _Repository()..profilesReady = true;
    await tester.pumpWidget(MaterialApp(home: AdminConsole(repository: repo)));
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    expect(find.text('Nhà vườn'), findsOneWidget);
    expect(find.text('Xem cảnh báo'), findsNothing);
    await tap(tester, 'Thêm nhà');
    await tester.enterText(find.byKey(const ValueKey('name')), 'Nhà mới');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Tên đăng nhập chủ nhà'),
      'demo',
    );
    await tap(tester, 'Tiếp tục');
    await tap(tester, 'Tiếp tục');
    expect(find.text('Nhà mới'), findsOneWidget);
    await tap(tester, 'Lưu');
    expect(repo.houseRequest?['login'], 'demo');
    expect(repo.houseRequest?['profile']['name'], 'Nhà mới');
  });

  testWidgets(
    'Fleet separates sensor failures from connectivity and edits metadata',
    (tester) async {
      final repo = _Repository()
        ..profilesReady = true
        ..sensorFailure = true;
      await tester.pumpWidget(
        MaterialApp(home: AdminConsole(repository: repo)),
      );
      await tester.pumpAndSettle();
      await tap(tester, 'ESP32');
      await tester.enterText(find.byType(TextField), 'tang tret');
      await tester.pumpAndSettle();
      expect(find.text('Bo mạch bếp'), findsOneWidget);
      expect(
        find.textContaining('DHT22 · Cảm biến báo lỗi đọc'),
        findsOneWidget,
      );
      expect(find.text('Trực tuyến'), findsWidgets);
      await tester.ensureVisible(find.byTooltip('Thao tác ESP32'));
      await tester.tap(find.byTooltip('Thao tác ESP32'));
      await tester.pumpAndSettle();
      await tap(tester, 'Tên và vị trí');
      await tester.enterText(find.byType(TextFormField).first, 'Bếp chính');
      await tap(tester, 'Lưu');
      expect(repo.houseRequest?['label'], 'Bếp chính');
      expect(repo.houseRequest?['location'], 'Tầng trệt');
    },
  );

  for (final width in [320.0, 375.0, 912.0, 1366.0]) {
    testWidgets('All admin tabs fit at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository()..profilesReady = true;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(width == 375 ? 1.4 : 1)),
            child: child!,
          ),
          home: RepaintBoundary(
            key: key,
            child: AdminConsole(
              repository: repo,
              accountName: 'admin_smart_home',
              accountPage: (_) => const SizedBox.shrink(),
              onSignOut: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('admin-nav-maintenance')), findsNothing);
      for (final name in ['houses', 'devices', 'accounts', 'audit']) {
        final tab = find.byKey(ValueKey('admin-nav-$name'));
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: name);
        if (width != 912) {
          await capture(tester, key, 'admin-$name-${width.toInt()}.png');
        }
      }
    });
  }

  testWidgets('House directory matches Vietnamese names and handles Back', (
    tester,
  ) async {
    final repo = _Repository()..savedMembers = ['Đặng Ánh'];
    await tester.pumpWidget(MaterialApp(home: AdminConsole(repository: repo)));
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    await tester.enterText(find.byType(TextField), 'dang anh');
    await tester.pumpAndSettle();
    expect(find.text('Nhà của tuannee'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Tổng quan vận hành'), findsOneWidget);
  });

  testWidgets('House inventory opens the recorded items for its ESP32', (
    tester,
  ) async {
    final repo = _Repository()..nodeAssigned = true;
    await tester.pumpWidget(MaterialApp(home: AdminConsole(repository: repo)));
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    final count = find.byKey(const ValueKey('inventory-home-id'));
    await tester.ensureVisible(count);
    await tester.tap(count);
    await tester.pumpAndSettle();
    expect(find.text('Nhà của tuannee · 6 mục'), findsOneWidget);
    expect(find.text('BH1750 · ánh sáng'), findsOneWidget);
    expect(find.text('Cảm biến lửa'), findsNothing);
    await tap(tester, 'Đóng');
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('A house count opens even when the server only returns totals', (
    tester,
  ) async {
    final repo = _Repository()
      ..nodeAssigned = true
      ..includeInventoryEntities = false;
    await tester.pumpWidget(MaterialApp(home: AdminConsole(repository: repo)));
    await tester.pumpAndSettle();
    await tap(tester, 'Nhà');
    final count = find.byKey(const ValueKey('inventory-home-id'));
    await tester.ensureVisible(count);
    await tester.tap(count);
    await tester.pumpAndSettle();
    expect(find.text('Nhà của tuannee · 6 mục'), findsOneWidget);
    expect(find.textContaining('SUPABASE_ADMIN.sql'), findsOneWidget);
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
      await tester.ensureVisible(find.byTooltip('Quản lý test_user'));
      await tester.tap(find.byTooltip('Quản lý test_user'));
      await tester.pumpAndSettle();
      await tap(tester, 'Cấp quyền quản trị');
      expect(repository.admin, false);
      await tester.tap(find.widgetWithText(FilledButton, 'Cấp quyền'));
      await tester.pumpAndSettle();
      expect(repository.admin, true);
      await tester.tap(find.byTooltip('Quản lý test_user'));
      await tester.pumpAndSettle();
      await tap(tester, 'Thu hồi quyền quản trị');
      expect(repository.admin, true);
      await tester.tap(find.widgetWithText(FilledButton, 'Thu hồi'));
      await tester.pumpAndSettle();
      expect(repository.admin, false);
      expect(find.byTooltip('Quản lý test_user'), findsOneWidget);
      await tap(tester, 'test_user');
      await tap(tester, 'Lịch sử phân quyền');
      expect(repository.auditFilter, (
        group: 'role',
        search: 'test_user',
        offset: 0,
      ));
      await tap(tester, 'Xóa bộ lọc nhật ký');
      expect(repository.auditFilter, (group: '', search: '', offset: 0));
      expect(tester.takeException(), isNull);
    });
  }
}
