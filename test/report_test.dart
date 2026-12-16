import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/data/report.dart';

int ms(int d, int h, [int min = 0]) => DateTime(2026, 12, d, h, min).millisecondsSinceEpoch;

void main() {
  final frankie = Pet(id: 'f', name: 'Frankie', species: 'Cat', outdoor: true);
  final felix = Pet(id: 'x', name: 'Felix', species: 'Cat');
  final porch = Station(id: 'p', name: 'Porch');
  final data = ReportData(
    pets: [frankie, felix],
    foods: [Food(id: 'tuna', name: 'Tuna', flavor: 'Chicken')],
    meals: [
      Meal(petId: 'f', foodId: 'tuna', foodType: 'WET', feedingId: 'a', timestamp: ms(12, 7), memberId: 'e', quartersEaten: 3, pickedUpAt: ms(12, 9)),
      Meal(petId: 'f', foodType: 'WET', feedingId: 'old', timestamp: ms(11, 7)),
    ],
    health: [HealthEvent(petId: 'x', type: 'VOMIT', timestamp: ms(12, 8), notes: 'after breakfast')],
    meds: const [],
    presence: [PresenceEvent(petId: 'f', arrived: true, timestamp: ms(12, 6, 57))],
    walks: const [],
    stations: [porch],
    fills: [
      StationFeeding(stationId: 'p', feedingId: 'a', foodId: 'tuna', foodType: 'WET', timestamp: ms(12, 7)),
      StationFeeding(stationId: 'p', feedingId: 'c', foodType: StationFeeding.cleared, timestamp: ms(12, 22)),
    ],
    members: [Member(id: 'e', name: 'Erik')],
    visits: [
      StationVisit(stationId: 'p', feedingId: 'a', petId: 'f', timestamp: ms(12, 7)),
      StationVisit(stationId: 'p', feedingId: 'a', visitor: 'RACCOON', timestamp: ms(12, 23)),
    ],
  );

  test('a pet report covers only that pet and that day, in order', () {
    final r = dayReport(data, DateTime(2026, 12, 12), petId: 'f', full: true);
    expect(r.split('\n').first, '🐾 Frankie · Sat, Dec 12');
    expect(r, contains('Fed wet (Tuna, Chicken) at Porch'));
    expect(r, contains('Picked up wet: ate ¾'));
    expect(r.indexOf('Arrived'), lessThan(r.indexOf('Fed wet')));
    expect(r, isNot(contains('Vomit')));
    expect(r, isNot(contains('Ate at Porch')), reason: 'already on the feeding');
    expect('🍽️ Fed'.allMatches(r).length, 1, reason: "yesterday's meal left out");
  });

  test('the household report has every pet and the stations', () {
    final r = dayReport(data, DateTime(2026, 12, 12), full: true);
    expect(r, contains('FRANKIE'));
    expect(r, contains('FELIX'));
    expect(r, contains('Vomit – after breakfast'));
    expect(r, contains('STATIONS'));
    expect(r, contains('Porch: picked up'));
    expect(r, contains('Raccoon at Porch'));
    expect(dayReport(data, DateTime(2026, 12, 13), full: true), contains('Nothing logged.'));
  });

  test('the summary is only what happened that day, pets and stations', () {
    final r = dayReport(data, DateTime(2026, 12, 12));
    expect(r, contains('FRANKIE\n🍽️ Fed 7:00 AM by Erik · ate ¾\n🏠 Arrived 6:57 AM'));
    expect(r, contains('FELIX\nToday: 🤢×1'));
    expect(r, contains('PORCH\n🍽️ Fed wet 7:00 AM\n🧹 Picked up 10:00 PM\n👀 Seen: Frankie, 🦝 Raccoon'));
    // Frankie ate on the 11th too, but nothing on the 13th: nobody shows.
    expect(dayReport(data, DateTime(2026, 12, 13)), endsWith('Nothing logged.'));
    expect(dayReport(data, DateTime(2026, 12, 12), petId: 'x').split('\n').skip(1).join('\n'), '\nToday: 🤢×1');
  });
}
