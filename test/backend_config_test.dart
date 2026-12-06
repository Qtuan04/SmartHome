import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/core/config/backend_config.dart';

void main() {
  test('Android emulator reaches host while web retains Windows loopback', () {
    expect(resolveBackendUrl(web: false, platform: TargetPlatform.android),
        'http://10.0.2.2:8787');
    expect(resolveBackendUrl(web: true, platform: TargetPlatform.android),
        'http://127.0.0.1:8787');
    expect(resolveBackendUrl(web: false, platform: TargetPlatform.windows),
        'http://127.0.0.1:8787');
    expect(
        resolveBackendUrl(
            override: 'https://example.test',
            web: false,
            platform: TargetPlatform.android),
        'https://example.test');
  });
}
