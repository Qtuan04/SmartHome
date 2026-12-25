import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<void> handleXiaozhiMessage(
  String raw,
  String scopeJson,
  Uri endpoint,
  void Function(Map data) send,
) async {
  final scope = jsonDecode(scopeJson) as List;
  if (scope.first == null || scope.last == null) return;
  final auth = Supabase.instance.client.auth;
  if (auth.currentUser?.id != scope.first) return;
  final key = 'xiaozhi_${scope.last}';
  if (raw.startsWith('xiaozhi-history:')) {
    try {
      final token = auth.currentSession?.accessToken;
      if (token == null ||
          !['127.0.0.1', 'localhost', '::1'].contains(endpoint.host)) {
        throw StateError('History requires a local backend and login');
      }
      final updates = jsonDecode(raw.substring('xiaozhi-history:'.length));
      final result = await Dio().postUri(
        endpoint,
        data: {'owner': scope.first, 'device': scope.last, 'updates': updates},
        options: Options(
          headers: {'Authorization': 'Bearer $token'},
          followRedirects: false,
          receiveTimeout: const Duration(seconds: 15),
        ),
      );
      if (auth.currentUser?.id == scope.first) {
        send({'history': result.data});
      }
    } catch (_) {
      send({'history': false});
    }
    return;
  }
  if (raw.length > 2048) return;
  if (raw == 'xiaozhi-ready') {
    send({'memory': auth.currentUser?.userMetadata?[key]});
    return;
  }
  if (!raw.startsWith('xiaozhi-save:')) return;
  try {
    final data = jsonDecode(raw.substring('xiaozhi-save:'.length));
    if (data is! Map || data['aliases'] is! Map) return;
    await auth.updateUser(UserAttributes(data: {key: data}));
    send({'saved': true});
  } catch (_) {
    send({'saved': false});
  }
}
