import 'package:supabase_flutter/supabase_flutter.dart';

class AccountFailure implements Exception {
  const AccountFailure(this.code);
  final String code;
  String get message => switch (code) {
    'busy' => 'Tài khoản đang được xử lý ở phiên khác. Vui lòng thử lại sau.',
    'setup' => 'Cần cài SUPABASE_ADMIN.sql và triển khai hàm admin-accounts.',
    'duplicate' => 'Tên đăng nhập đã được sử dụng.',
    'weak' => 'Mật khẩu chưa đáp ứng chính sách của máy chủ.',
    'home' => 'Nhà đã bị khóa hoặc bị xóa. Vui lòng chọn lại.',
    'owner' => 'Cần chuyển chủ nhà trước khi xóa tài khoản.',
    'protected' ||
    'denied' => 'Tài khoản được bảo vệ hoặc quyền quản trị đã thay đổi.',
    'partial' => 'Đã tạo người dùng. Hãy kiểm tra lại quyền và nhà được gán.',
    'invalid' => 'Thông tin tài khoản không hợp lệ.',
    'rejected' => 'Máy chủ từ chối thay đổi. Kiểm tra lại tài khoản.',
    'unavailable' => 'Không kết nối được máy chủ tài khoản.',
    _ =>
      'Chưa xác định kết quả. Kiểm tra danh sách và nhật ký trước khi thử lại.',
  };
}

abstract interface class AdminRepository {
  Future<void> manageAccount(Map<String, dynamic> request);
  Future<bool> canManage();
  Future<Map<String, dynamic>> dashboard({String? homeId});
  Future<Map<String, dynamic>> events({
    String? homeId,
    required String kind,
    required bool alertsOnly,
    required int hours,
    required String search,
    String? deviceId,
    String? beforeAt,
    String? beforeId,
  });
  Future<Map<String, dynamic>> device(String deviceId, {String? homeId});
  Future<void> acknowledge(String eventId, String note, {String? homeId});
  Future<Map<String, dynamic>> audit(String search, String group, int offset);
  Future<Map<String, dynamic>> accounts(
    String search,
    int offset, {
    String filter = 'all',
  });
  Future<void> setRole(String id, bool admin);
  Future<Map<String, dynamic>> homes();
  Future<void> saveHome({
    String? id,
    String? revision,
    required String login,
    required List<String> members,
    required List<String> nodes,
  });
  Future<void> changeHome(String id, String action, {String? revision});
}

abstract interface class AdminServiceRepository {
  Future<Map<String, dynamic>> dailyReport(int days);
  Future<Map<String, dynamic>> service(Map<String, dynamic> request);
}

class SupabaseAdminRepository
    implements AdminRepository, AdminServiceRepository {
  @override
  Future<Map<String, dynamic>> dailyReport(int days) =>
      client.rpc<Map<String, dynamic>>(
        'iothome_admin_days',
        params: {'p_days': days},
      );
  @override
  Future<Map<String, dynamic>> service(Map<String, dynamic> request) =>
      client.rpc<Map<String, dynamic>>(
        'iothome_admin_service',
        params: {'p_request': request},
      );
  @override
  Future<void> manageAccount(Map<String, dynamic> request) async {
    try {
      final response = await client.functions.invoke(
        'admin-accounts',
        body: request,
      );
      if (response.data is! Map || response.data['code'] != 'done') {
        throw const AccountFailure('unknown');
      }
    } on FunctionException catch (error) {
      final details = error.details;
      throw AccountFailure(
        error.status == 404
            ? 'setup'
            : details is Map && details['code'] is String
            ? details['code'] as String
            : 'unknown',
      );
    } on AccountFailure {
      rethrow;
    } catch (_) {
      throw const AccountFailure('unknown');
    }
  }

  SupabaseAdminRepository(this.client);

  final SupabaseClient client;
  static const _installationOwner = 'tuannee';

  @override
  Future<Map<String, dynamic>> homes() async {
    try {
      return await client.rpc<Map<String, dynamic>>('iothome_admin_homes');
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202' && error.code != '42883') rethrow;
    }

    final accountData = await accounts(_installationOwner, 0);
    final hasOwner = (accountData['rows'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .any((account) => account['login'] == _installationOwner);
    final legacy = await dashboard();
    final nodes = (legacy['devices'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where(
          (node) =>
              node['device_id'] is String &&
              (node['device_id'] as String).startsWith('esp32_smarthome_'),
        )
        .toList();
    return {
      'read_only': true,
      'nodes': nodes,
      'homes': [
        if (hasOwner)
          {
            'id': 'legacy-$_installationOwner',
            'login': _installationOwner,
            'locked': false,
            'members': <String>[],
            'nodes': [if (nodes.length == 1) nodes.single['device_id']],
          },
      ],
    };
  }

  @override
  Future<void> saveHome({
    String? id,
    String? revision,
    required String login,
    required List<String> members,
    required List<String> nodes,
  }) async {
    await client.rpc<void>(
      revision == null ? 'iothome_admin_save_home' : 'iothome_admin_apply_home',
      params: {
        'p_id': id,
        if (revision != null) ...{'p_revision': revision, 'p_action': 'update'},
        'p_login': login,
        'p_members': members,
        'p_nodes': nodes,
      },
    );
  }

  @override
  Future<void> changeHome(String id, String action, {String? revision}) async {
    await client.rpc<void>(
      revision == null
          ? 'iothome_admin_change_home'
          : 'iothome_admin_apply_home',
      params: {
        'p_id': id,
        'p_action': action,
        if (revision != null) 'p_revision': revision,
      },
    );
  }

  @override
  Future<bool> canManage() async {
    try {
      return await client.rpc<bool>('iothome_is_admin');
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202' || error.code == '42501') return false;
      rethrow;
    }
  }

  @override
  Future<Map<String, dynamic>> dashboard({String? homeId}) =>
      client.rpc<Map<String, dynamic>>(
        'iothome_admin_dashboard',
        params: homeId == null ? null : {'p_home_id': homeId},
      );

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
  }) => client.rpc<Map<String, dynamic>>(
    'iothome_admin_events',
    params: {
      'p_home_id': homeId,
      'p_kind': kind,
      'p_alerts_only': alertsOnly,
      'p_hours': hours,
      'p_search': search,
      'p_device_id': deviceId,
      'p_before_at': beforeAt,
      'p_before_id': beforeId,
    },
  );

  @override
  Future<Map<String, dynamic>> device(String deviceId, {String? homeId}) =>
      client.rpc<Map<String, dynamic>>(
        'iothome_admin_device',
        params: {'p_device_id': deviceId, 'p_home_id': homeId},
      );

  @override
  Future<void> acknowledge(
    String eventId,
    String note, {
    String? homeId,
  }) async {
    await client.rpc<void>(
      'iothome_admin_acknowledge',
      params: {'p_event_id': eventId, 'p_note': note, 'p_home_id': homeId},
    );
  }

  @override
  Future<Map<String, dynamic>> audit(String search, String group, int offset) =>
      client.rpc<Map<String, dynamic>>(
        'iothome_admin_audit',
        params: {'p_search': search, 'p_group': group, 'p_offset': offset},
      );

  @override
  Future<Map<String, dynamic>> accounts(
    String search,
    int offset, {
    String filter = 'all',
  }) => client.rpc<Map<String, dynamic>>(
    'iothome_admin_accounts',
    params: {
      'p_search': search,
      'p_offset': offset,
      if (filter != 'all') 'p_filter': filter,
    },
  );

  @override
  Future<void> setRole(String id, bool admin) async {
    await client.rpc<void>(
      'iothome_admin_set_role',
      params: {'p_user_id': id, 'p_is_admin': admin},
    );
  }
}
