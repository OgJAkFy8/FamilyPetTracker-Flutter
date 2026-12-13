// Sunset worked out on the phone (NOAA's sunrise equation), so no location is ever sent
// anywhere: the household picks a nearby city from a list built into the app.

import 'dart:math';

double _rad(double d) => d * pi / 180;
double _deg(double r) => r * 180 / pi;

/// Sunset on [day] (its calendar date) at [lat], [lon], as a UTC time; null where the
/// sun doesn't set (polar summer) or rise (polar winter) that day.
DateTime? sunsetUtc(DateTime day, double lat, double lon) {
  // Days since 2000-01-01 12:00 UTC, at local noon of that date.
  final noon = DateTime.utc(day.year, day.month, day.day, 12);
  final n = noon.difference(DateTime.utc(2000, 1, 1, 12)).inDays.toDouble();
  final jStar = n - lon / 360;
  final m = (357.5291 + 0.98560028 * jStar) % 360;
  final c = 1.9148 * sin(_rad(m)) + 0.02 * sin(_rad(2 * m)) + 0.0003 * sin(_rad(3 * m));
  final lambda = (m + c + 180 + 102.9372) % 360;
  final jTransit = jStar + 0.0053 * sin(_rad(m)) - 0.0069 * sin(_rad(2 * lambda));
  final decl = asin(sin(_rad(lambda)) * sin(_rad(23.4397)));
  final cosH = (sin(_rad(-0.833)) - sin(_rad(lat)) * sin(decl)) / (cos(_rad(lat)) * cos(decl));
  if (cosH < -1 || cosH > 1) return null;
  final h = _deg(acos(cosH));
  final jSet = jTransit + h / 360;
  return DateTime.utc(2000, 1, 1, 12).add(Duration(milliseconds: (jSet * 86400000).round()));
}

/// A place from the built-in list: "Austin, TX, US".
class City {
  final String name, region, country;
  final double lat, lon;
  const City(this.name, this.region, this.country, this.lat, this.lon);

  String get label => [name, if (region.isNotEmpty) region, country].join(', ');

  /// One line of assets/cities.txt, which is also how a chosen city is saved.
  static City? parse(String line) {
    final p = line.split('|');
    if (p.length != 5) return null;
    final lat = double.tryParse(p[3]), lon = double.tryParse(p[4]);
    if (lat == null || lon == null) return null;
    return City(p[0], p[1], p[2], lat, lon);
  }

  String get line => '$name|$region|$country|$lat|$lon';
}
