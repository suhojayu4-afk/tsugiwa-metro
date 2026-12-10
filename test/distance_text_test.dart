import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';

void main() {
  test('distance to the station: metres, then km, far away whole km', () {
    expect(distanceText(848), '850m');
    expect(distanceText(5234), '5.2km');
    expect(distanceText(99940), '99.9km');
    expect(distanceText(8123900), '8,124km');
    expect(distanceText(123456000), '123,456km');
  });
}
