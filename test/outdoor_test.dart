import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/care_alerts.dart';
import 'package:pettracker/data/insights.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/data/sun.dart';

int ms(int h, [int min = 0, int d = 12]) => DateTime(2026, 12, d, h, min).millisecondsSinceEpoch;

void main() {
  test('station bowls: fresh dishes, top-offs, a new wet dish, and the evening pick-up', () {
    final fills = [
      StationFeeding(stationId: 'p', feedingId: 'm', foodType: 'WET', timestamp: ms(7)),
      StationFeeding(stationId: 'p', feedingId: 'm', foodType: 'DRY', timestamp: ms(7)),
      StationFeeding(stationId: 'p', feedingId: 't', foodType: 'DRY', topOff: true, timestamp: ms(15)),
      StationFeeding(stationId: 'p', feedingId: 'w', foodType: 'WET', timestamp: ms(16)),
      StationFeeding(stationId: 'p', feedingId: 'c', foodType: StationFeeding.cleared, timestamp: ms(19)),
      StationFeeding(stationId: 'other', feedingId: 'o', foodType: 'WET', timestamp: ms(8)),
    ];
    final afternoon = stationBowls(fills, 'p', ms(17));
    expect(afternoon[FoodType.dry]!.map((f) => f.feedingId), ['m', 't']);
    expect(afternoon[FoodType.wet]!.map((f) => f.feedingId), ['w'], reason: 'a new wet dish replaces the morning one');
    expect(stationBowls(fills, 'p', ms(20)), isEmpty);
    expect(stationBowls(fills, 'p', ms(6)), isEmpty);
  });

  test('outdoor cats: last ate is the newest station sighting with food down', () {
    final frankie = Pet(id: 'f', name: 'Frankie', outdoor: true);
    final stations = [Station(id: 'p', name: 'Porch')];
    final visits = [
      StationVisit(stationId: 'p', feedingId: 'm', petId: 'f', memberId: 'e', timestamp: ms(7, 5)),
      StationVisit(stationId: 'p', petId: 'f', timestamp: ms(20)), // seen with no food down
    ];
    final a = lastAte(frankie, const [], visits, stations)!;
    expect(lastAteLine(a, {'e': 'Erik'}, (t) => t == ms(7, 5) ? '7:05 AM' : '?'), '🍽️ At Porch 7:05 AM by Erik');
    // At its own bowl the line says who fed it and how much was eaten.
    final own = [StationFeeding(stationId: bowlIdFor('f'), feedingId: 'o', foodType: 'WET', quartersEaten: 3, timestamp: ms(7, 5))];
    final ownVisit = [StationVisit(stationId: bowlIdFor('f'), feedingId: 'o', petId: 'f', memberId: 'e', timestamp: ms(7, 5))];
    final b = lastAte(Pet(id: 'f', name: 'Frankie'), own, ownVisit, allBowls([frankie], stations))!;
    expect(lastAteLine(b, {'e': 'Erik'}, (t) => '7:05 AM'), '🍽️ Fed 7:05 AM by Erik · ate ¾');
  });

  test('alerts: evening pick-up, leftover only while food is out, and the dry bowl', () {
    final lilBit = Pet(id: 'l', name: "Lil' Bit");
    final now = ms(12);
    final medDry = StationFeeding(stationId: bowlIdFor('l'), feedingId: 'a', foodType: 'DRY', hasMeds: true, timestamp: ms(8));
    const pickup = PickupSettings(leftover: true);
    var alerts = careAlerts(now: now, pickup: pickup, hasStations: true, foodDownOutside: true, pets: [lilBit], fills: [medDry], days: 1);
    expect(alerts.map((a) => a.at), [ms(19), ms(20), ms(8, 0, 13)]);
    expect(alerts.last.title, contains('medicated'));

    // After tonight's pick-up time with the bowls already up: no leftover reminder.
    alerts = careAlerts(now: ms(19, 30), pickup: pickup, hasStations: true, foodDownOutside: false, pets: const [], fills: const [], days: 1);
    expect(alerts, isEmpty);

    // Plain dry: replace after three days.
    final dry = StationFeeding(stationId: bowlIdFor('l'), feedingId: 'b', foodType: 'DRY', timestamp: ms(8));
    alerts = careAlerts(now: now, pickup: const PickupSettings(on: false), hasStations: true, foodDownOutside: true, pets: [lilBit], fills: [dry]);
    expect(alerts.single.at, ms(8, 0, 15));
    expect(dryBowlLine(lilBit, [medDry], ms(10, 0, 13)), '🥣 Dry down 26 h 💊');
  });

  test('sunset pick-up time comes from the chosen city', () {
    const s = PickupSettings(atSunset: true, sunsetOffset: 60, city: City('London', '', 'GB', 51.51, -0.13));
    final at = s.pickupOn(DateTime(2026, 12, 21)).toUtc();
    expect(at.difference(DateTime.utc(2026, 12, 21, 16, 53)).inMinutes.abs(), lessThan(5));
    // No city yet: the set time.
    expect(const PickupSettings(atSunset: true).pickupOn(DateTime(2026, 12, 21)), DateTime(2026, 12, 21, 19));
  });

  test('feeding headlines are the same everywhere', () {
    expect(fedLabel(['WET', 'DRY']), 'Fed wet and dry');
    expect(fedLabel(['DRY']), 'Fed dry');
    expect(fedLabel(['DRY'], topOff: true), 'Topped off dry');
  });

  test('water: a reminder to freshen it a day after it went down', () {
    final lilBit = Pet(id: 'l', name: "Lil' Bit");
    final fills = [StationFeeding(stationId: bowlIdFor('l'), feedingId: 'w', foodType: 'WATER', timestamp: ms(8))];
    final alerts = careAlerts(now: ms(12), pickup: const PickupSettings(on: false), hasStations: false, foodDownOutside: false, pets: [lilBit], fills: fills);
    expect(alerts.single.at, ms(8, 0, 13));
    expect(alerts.single.title, "🚰 Time to clean Lil' Bit's water");
    expect(alerts.single.body, 'It has been down for a day.');
    expect(waterLine(bowlIdFor('l'), fills, ms(12), (t) => '8:00 AM'), '🚰 Water since 8:00 AM');

    // The time is adjustable, and 0 turns it off.
    final twelve = careAlerts(
      now: ms(12),
      pickup: const PickupSettings(on: false),
      hasStations: false,
      foodDownOutside: false,
      pets: [lilBit],
      fills: fills,
      waterHours: 12,
    );
    expect(twelve.single.at, ms(20));
    expect(twelve.single.body, 'It has been down for 12 hours.');
    expect(
      careAlerts(now: ms(12), pickup: const PickupSettings(on: false), hasStations: false, foodDownOutside: false, pets: [lilBit], fills: fills, waterHours: 0),
      isEmpty,
    );

    // Due once the time has passed; a refill doesn't reset it.
    final refilled = [...fills, StationFeeding(stationId: bowlIdFor('l'), feedingId: 'r', foodType: 'WATER', topOff: true, timestamp: ms(18))];
    expect(waterDueAt(bowlIdFor('l'), refilled, ms(19), 6), ms(14));
    expect(waterDueAt(bowlIdFor('l'), const [], ms(19), 6), isNull);
  });
}
