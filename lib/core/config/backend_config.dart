import 'package:flutter/foundation.dart';

/// Android Emulator uses 10.0.2.2 to reach Windows loopback.
/// A physical phone requires an explicit reachable HTTPS backend URL.
String resolveBackendUrl(
    {String override = const String.fromEnvironment('AI_BACKEND_URL'),
    bool? web,
    TargetPlatform? platform}) {
  if (override.isNotEmpty) return override;
  return !(web ?? kIsWeb) &&
          (platform ?? defaultTargetPlatform) == TargetPlatform.android
      ? 'http://10.0.2.2:8787'
      : 'http://127.0.0.1:8787';
}
