import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/sun.dart';

void main() {
  test('sunset matches published times within a few minutes', () {
    // Austin, TX on 2026-06-21: about 8:37 PM CDT (01:37 UTC next day).
    final austin = sunsetUtc(DateTime(2026, 6, 21), 30.27, -97.74)!;
    expect(austin.difference(DateTime.utc(2026, 6, 22, 1, 37)).inMinutes.abs(), lessThan(5));
    // London on 2026-12-21: about 3:53 PM GMT.
    final london = sunsetUtc(DateTime(2026, 12, 21), 51.51, -0.13)!;
    expect(london.difference(DateTime.utc(2026, 12, 21, 15, 53)).inMinutes.abs(), lessThan(5));
    // No sunset at the North Pole in June.
    expect(sunsetUtc(DateTime(2026, 6, 21), 89.0, 0), isNull);
  });

  test('cities round-trip through their saved form', () {
    final c = City.parse('Austin|TX|US|30.27|-97.74')!;
    expect(c.label, 'Austin, TX, US');
    expect(City.parse(c.line)!.lat, 30.27);
  });
}
