import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/data/station_slot.dart';
import 'package:tsugiwa_metro/features/my_room/station_slot_sheet.dart';

class _CountingStore extends MyStore {
  int spins = 0;
  @override
  Future<SlotResult?> spinSlot({math.Random? random, DateTime? now}) {
    spins++;
    return super.spinSlot(random: math.Random(4));
  }
}

void main() {
  testWidgets('large balance on a small phone and a quick AUTO restart', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = _CountingStore();
    Services.my = store;
    final catalog = MyCatalog.fromJson(
      jsonDecode(File('assets/my/catalog.json').readAsStringSync()) as Map<String, dynamic>,
    );
    await store.load(catalog: catalog);
    await store.addCoins(123456);
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(devicePixelRatio: 2, textScaler: TextScaler.linear(1.3)),
            child: const Padding(padding: EdgeInsets.all(18), child: StationSlotSheet()),
          ),
        ),
      ),
    );
    expect(find.text('123456'), findsWidgets);
    Future<void> press(String name) async {
      final button = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == name);
      await tester.tap(button);
      await tester.pump();
    }

    Future<void> elapse(int steps) async {
      for (var i = 0; i < steps; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    await press('SKIP');
    await press('AUTO');
    await elapse(44);
    expect(store.spins, 1);
    await press('AUTO');
    await press('AUTO');
    await elapse(55);
    expect(store.spins, 3);
    await press('AUTO');
    await elapse(65);
    expect(store.spins, 3);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
