import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iot_controller/features/home/home_access.dart';
import 'package:iot_controller/core/services/smart_home_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Access timeout closes controls and a late response cannot restore them',
    (tester) async {
      final pending = Completer<List<dynamic>>();
      final homes = [
        {
          'name': 'A',
          'nodes': ['esp32_smarthome_a'],
          'locked': false,
        },
      ];
      var requests = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: HomeAccess(
            load: () => ++requests == 2 ? pending.future : Future.value(homes),
            accountPage: (_) => const SizedBox(),
            builder: (device, choose) => Text(device),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('esp32_smarthome_a'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.text('esp32_smarthome_a'), findsNothing);
      pending.complete(homes);
      await tester.pumpAndSettle();
      expect(find.text('esp32_smarthome_a'), findsNothing);
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('esp32_smarthome_a'), findsOneWidget);
    },
  );
  testWidgets(
    'Assignment, switching, lock and revocation while a detail page is open',
    (tester) async {
      final homes = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: HomeAccess(
            load: () async => homes,
            accountPage: (_) => const SizedBox(),
            builder: (id, choose) => Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    TextButton(onPressed: choose, child: Text(id)),
                    TextButton(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const Scaffold(body: Text('Detail')),
                        ),
                      ),
                      child: const Text('Open'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tick() async {
        await tester.pump(const Duration(seconds: 15));
        await tester.pumpAndSettle();
      }

      await tester.pumpAndSettle();
      expect(find.text('Đang chờ cấp quyền vào nhà'), findsOneWidget);
      homes.add({
        'name': 'A',
        'nodes': ['esp32_smarthome_a'],
        'locked': false,
      });
      await tick();
      expect(find.text('esp32_smarthome_a'), findsOneWidget);
      homes.add({
        'name': 'B',
        'nodes': ['esp32_smarthome_b'],
        'locked': false,
      });
      await tester.tap(find.text('esp32_smarthome_a'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();
      expect(find.text('esp32_smarthome_b'), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      homes.removeAt(0);
      homes.single['locked'] = true;
      await tick();
      expect(find.text('Detail'), findsNothing);
      expect(find.text('Nhà đã bị khóa'), findsOneWidget);
      homes.clear();
      await tick();
      expect(find.text('Đang chờ cấp quyền vào nhà'), findsOneWidget);
    },
  );
  test('assigned device and activity ignore previous local sessions', () async {
    SharedPreferences.setMockInitialValues({
      'home_device': 'esp32_smarthome_old',
      'home_events': ['{"title":"old","category":"x","time":"2026-01-01"}'],
    });
    final home = SmartHome(
      start: false,
      assignedDevice: 'esp32_smarthome_new',
      storageOwner: 'user',
    );
    await home.restorePreferences();
    expect(home.device, 'esp32_smarthome_new');
    expect(home.events, isEmpty);
    home.dispose();
    expect(home.command({'light': 'on'}), isFalse);
  });
}
