import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/stamp_extras.dart';
import 'package:tsugiwa_metro/features/my_room/stamp_book_screen.dart';

/// The stamp with its season corners and 常連 diamonds draws without errors.
void main() {
  testWidgets('stamp with seasons and every 常連 level', (tester) async {
    for (var level = 0; level <= 4; level++) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 80,
              height: 80,
              child: StationStamp(
                name: '渋谷',
                day: '2026-04-01',
                color: Colors.orange,
                seasons: const {StampSeason.spring, StampSeason.autumn},
                regular: level,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    }
  });
}
