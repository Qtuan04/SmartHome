import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class AdminRepository {
  Future<bool> canManage();
  Future<Map<String, dynamic>> dashboard({String? homeId});
  Future<Map<String, dynamic>> accounts(String search, int offset);
  Future<void> setRole(String id, bool admin);
  Future<Map<String, dynamic>> homes();
  Future<void> saveHome({
    String? id,
    required String login,
    required List<String> members,
    required List<String> nodes,
  });
  Future<void> changeHome(String id, String action);
}

class SupabaseAdminRepository implements AdminRepository {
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
      'device_count': hasOwner ? 6 : 0,
      'nodes': nodes,
      'homes': [
        if (hasOwner)
          {
            'id': 'legacy-$_installationOwner',
            'login': _installationOwner,
            'locked': false,
            'device_count': 6,
            'members': <String>[],
            'nodes': [if (nodes.length == 1) nodes.single['device_id']],
          },
      ],
    };
  }

  @override
  Future<void> saveHome({
    String? id,
    required String login,
    required List<String> members,
    required List<String> nodes,
  }) async {
    await client.rpc<void>(
      'iothome_admin_save_home',
      params: {
        'p_id': id,
        'p_login': login,
        'p_members': members,
        'p_nodes': nodes,
      },
    );
  }

  @override
  Future<void> changeHome(String id, String action) async {
    await client.rpc<void>(
      'iothome_admin_change_home',
      params: {'p_id': id, 'p_action': action},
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
  Future<Map<String, dynamic>> accounts(String search, int offset) =>
      client.rpc<Map<String, dynamic>>(
        'iothome_admin_accounts',
        params: {'p_search': search, 'p_offset': offset},
      );

  @override
  Future<void> setRole(String id, bool admin) async {
    await client.rpc<void>(
      'iothome_admin_set_role',
      params: {'p_user_id': id, 'p_is_admin': admin},
    );
  }
}
