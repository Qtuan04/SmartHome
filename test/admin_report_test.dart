import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/features/admin/admin_console.dart';
import 'package:iot_controller/features/admin/report.dart';

void main() {
  test('CSV preserves scope, timestamps and totals', () {
    final csv = hourlyReport(
      [
        {'bucket': '2026-12-15T07:00:00+07:00', 'messages': 21, 'alerts': 2},
      ],
      'Nhà của "Lan", A',
      '2026-12-15T01:00:00Z',
    );
    expect(
      csv.split('\r\n').last,
      '"Nhà của ""Lan"", A",2026-12-15T01:00:00.000Z,2026-12-15T00:00:00.000Z,21,2',
    );
  });
  test('CSV treats formula-like scope names as text', () {
    final csv = hourlyReport([{}], ' =1+1', null);
    expect(csv.split('\r\n').last, startsWith("\"' =1+1\""));
  });

  testWidgets('Bridge diagnostics can retry and hide raw errors', (
    tester,
  ) async {
    int attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BridgeDiagnostics(
            load: () {
              if (++attempts == 1) throw Exception('private');
              return Future.value({
                'mqtt_connected': false,
                'configured': true,
                'database_error': 'private',
                'queued': 5,
                'dropped': '2',
              });
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Không đọc được'), findsOneWidget);
    await tester.tap(find.text('Kiểm tra lại'));
    await tester.pumpAndSettle();
    expect(find.text('Mất kết nối'), findsOneWidget);
    expect(find.text('Lỗi ghi dữ liệu'), findsOneWidget);
    expect(find.textContaining('private'), findsNothing);
  });
}
