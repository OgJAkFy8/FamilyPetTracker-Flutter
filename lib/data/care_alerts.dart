// Phone alerts worked out from the household's data, not set by hand in the calendar:
// the evening pick-up of outdoor bowls, and an indoor dry bowl that's been down too long.

import 'insights.dart';
import 'models.dart';
import 'sun.dart';

class CareAlert {
  final int at;
  final String title, body;
  const CareAlert(this.at, this.title, this.body);
}

/// The evening pick-up reminder, as set on this phone.
class PickupSettings {
  final bool on, atSunset, leftover;

  /// Minutes after midnight, for a set time.
  final int timeOfDay;

  /// Minutes after sunset.
  final int sunsetOffset;
  final int leftoverAfter;
  final City? city;
  const PickupSettings({
    this.on = true,
    this.atSunset = false,
    this.timeOfDay = 19 * 60,
    this.sunsetOffset = 60,
    this.city,
    this.leftover = false,
    this.leftoverAfter = 60,
  });

  /// When to pick up on [day]: sunset plus the offset if a city is chosen, else the set time.
  DateTime pickupOn(DateTime day) {
    final c = city;
    if (atSunset && c != null) {
      final set = sunsetUtc(day, c.lat, c.lon);
      if (set != null) return set.toLocal().add(Duration(minutes: sunsetOffset));
    }
    return DateTime(day.year, day.month, day.day).add(Duration(minutes: timeOfDay));
  }
}

const _hour = 3600 * 1000;

/// How long an indoor dry bowl may stay down: until the next day with medicine in it,
/// otherwise three days.
int dryBowlLimit(List<Meal> bowl) => bowl.any((m) => m.hasMeds) ? 24 * _hour : 72 * _hour;

List<CareAlert> careAlerts({
  required int now,
  required PickupSettings pickup,
  required bool hasStations,
  required bool foodDownOutside,
  required List<Pet> pets,
  required List<Meal> meals,
  int days = 7,
}) {
  final alerts = <CareAlert>[];
  if (pickup.on && hasStations) {
    final today = DateTime.fromMillisecondsSinceEpoch(now);
    for (var d = 0; d < days; d++) {
      final at = pickup.pickupOn(DateTime(today.year, today.month, today.day + d)).millisecondsSinceEpoch;
      if (at > now) alerts.add(CareAlert(at, '🌙 Pick up the outdoor bowls', 'Tap to record how much was left.'));
      // Once today's bowls are all up, today's leftover reminder isn't needed.
      final left = at + pickup.leftoverAfter * 60000;
      if (pickup.leftover && left > now && (d > 0 || foodDownOutside || at > now)) {
        alerts.add(CareAlert(left, '🍽️ Food is still out', 'The outdoor bowls haven\'t been picked up yet.'));
      }
    }
  }
  for (final pet in pets.where((p) => !p.outdoor)) {
    final bowl = bowlsDown(meals.where((m) => m.petId == pet.id), now)[FoodType.dry];
    if (bowl == null) continue;
    final meds = bowl.any((m) => m.hasMeds);
    final at = bowl.first.timestamp + dryBowlLimit(bowl);
    if (at <= now) continue;
    alerts.add(
      meds
          ? CareAlert(at, '💊 Pick up ${pet.name}\'s medicated dry', 'It has been down since yesterday.')
          : CareAlert(at, '🥣 Time to replace ${pet.name}\'s dry', 'It has been down for three days.'),
    );
  }
  return alerts..sort((a, b) => a.at.compareTo(b.at));
}
