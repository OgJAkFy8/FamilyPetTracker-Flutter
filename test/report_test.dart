import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/insights.dart';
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
    health: [HealthEvent(petId: 'x', type: 'VOMIT', timestamp: ms(12, 8), notes: 'after breakfast')],
    meds: const [],
    presence: [PresenceEvent(petId: 'f', arrived: true, timestamp: ms(12, 6, 57))],
    walks: const [],
    stations: [porch],
    fills: [
      // Frankie's own bowl: fed at 7, picked up at 9; and a meal the day before.
      StationFeeding(stationId: bowlIdFor('f'), feedingId: 'a', foodId: 'tuna', foodType: 'WET', quartersEaten: 3, memberId: 'e', timestamp: ms(12, 7)),
      StationFeeding(stationId: bowlIdFor('f'), feedingId: 'u', foodType: StationFeeding.cleared, clears: 'WET', timestamp: ms(12, 9)),
      StationFeeding(stationId: bowlIdFor('f'), feedingId: 't', foodType: 'DRY', topOff: true, timestamp: ms(12, 14, 10)),
      StationFeeding(stationId: bowlIdFor('f'), feedingId: 'old', foodType: 'WET', timestamp: ms(11, 7)),
      StationFeeding(stationId: 'p', feedingId: 'b', foodId: 'tuna', foodType: 'WET', timestamp: ms(12, 7)),
      StationFeeding(stationId: 'p', feedingId: 'c', foodType: StationFeeding.cleared, timestamp: ms(12, 22)),
    ],
    members: [Member(id: 'e', name: 'Erik')],
    visits: [
      StationVisit(stationId: bowlIdFor('f'), feedingId: 'a', petId: 'f', memberId: 'e', timestamp: ms(12, 7)),
      StationVisit(stationId: bowlIdFor('f'), feedingId: 'old', petId: 'f', timestamp: ms(11, 7)),
      StationVisit(stationId: bowlIdFor('f'), feedingId: 't', petId: 'f', timestamp: ms(12, 14, 10)),
      StationVisit(stationId: 'p', petId: 'f', timestamp: ms(12, 6, 50)),
      StationVisit(stationId: 'p', feedingId: 'b', visitor: 'RACCOON', timestamp: ms(12, 23)),
    ],
  );

  test('a pet report covers only that pet and that day, in order', () {
    final r = dayReport(data, DateTime(2026, 12, 12), petId: 'f', full: true);
    expect(r.split('\n').first, '🐾 Frankie · Sat, Dec 12');
    expect(r, contains('Fed wet (Tuna, Chicken), ate ¾'));
    expect(r, contains('👀 Seen at Porch'));
    expect(r, contains('Picked up wet: ¼ not eaten'));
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
    expect(r, isNot(contains("Frankie's bowl")), reason: 'own bowls are on the pet lines');
    expect(dayReport(data, DateTime(2026, 12, 13), full: true), contains('Nothing logged.'));
  });

  test('the summary is only what happened that day, pets and stations', () {
    final r = dayReport(data, DateTime(2026, 12, 12));
    expect(r, contains('FRANKIE\n🍽️ Fed wet 7:00 AM, topped off dry 2:10 PM\n🧹 Picked up wet 9:00 AM: ¼ not eaten\n\n'));
    expect(r, contains('FELIX\n🤢 Vomit ×1\n📝 after breakfast'));
    expect(r, contains('PORCH\n🍽️ Fed wet 7:00 AM\n🧹 Picked up 10:00 PM\n👀 Seen: Frankie, 🦝 Raccoon'));
    // Frankie ate on the 11th too, but nothing on the 13th: nobody shows.
    expect(dayReport(data, DateTime(2026, 12, 13)), endsWith('Nothing logged.'));
    expect(dayReport(data, DateTime(2026, 12, 12), petId: 'x').split('\n').skip(1).join('\n'), '\n🤢 Vomit ×1\n📝 after breakfast');
  });

  test('leftovers show when fresh food replaces the old, or on a pick-up', () {
    final lilBit = Pet(id: 'l', name: "Lil' Bit");
    final bowl = bowlIdFor('l');
    final d = ReportData(
      pets: [lilBit],
      foods: const [],
      health: [HealthEvent(petId: 'l', type: 'PEE', count: 2, timestamp: ms(12, 9)), HealthEvent(petId: 'l', type: 'VOMIT', notes: 'on the couch', timestamp: ms(12, 10))],
      meds: const [],
      presence: const [],
      walks: const [],
      stations: const [],
      fills: [
        // Morning wet, ¼ left when the evening wet replaced it; evening wet picked up, amount not noted.
        StationFeeding(stationId: bowl, feedingId: 'a', foodType: 'WET', quartersEaten: 3, timestamp: ms(12, 6, 30)),
        StationFeeding(stationId: bowl, feedingId: 'b', foodType: 'WET', timestamp: ms(12, 18, 30)),
        StationFeeding(stationId: bowl, feedingId: 'c', foodType: StationFeeding.cleared, clears: 'WET', timestamp: ms(12, 21)),
      ],
      members: const [],
      visits: [
        StationVisit(stationId: bowl, feedingId: 'a', petId: 'l', timestamp: ms(12, 6, 30)),
        StationVisit(stationId: bowl, feedingId: 'b', petId: 'l', timestamp: ms(12, 18, 30)),
      ],
    );
    final r = dayReport(d, DateTime(2026, 12, 12));
    expect(
      r,
      contains(
        "LIL' BIT\n🍽️ Fed wet 6:30 AM, fed wet 6:30 PM\n🧹 Picked up wet 6:30 PM: ¼ not eaten\n🧹 Picked up wet 9:00 PM: amount unknown\n"
        '🟡 Pee ×2, 🤢 Vomit ×1\n📝 on the couch',
      ),
    );
    expect(dayReport(d, DateTime(2026, 12, 12), full: true), contains('🧹 Picked up wet: ¼ not eaten'));
  });

  test('food put down without picking one: brand not recorded, and not in likes', () {
    final lilBit = Pet(id: 'l', name: "Lil' Bit", usualDryFoodId: 'kibble');
    expect(Pet.fromDoc('l', lilBit.toMap()).usualFoodFor(FoodType.dry), 'kibble');
    expect(lilBit.usualFoodFor(FoodType.wet), isNull);
    expect(lilBit.copyWith(usualFoods: (null, 'tuna')).usualDryFoodId, isNull);
    final bowl = bowlIdFor('l');
    final d = ReportData(
      pets: [lilBit],
      foods: genericFoods,
      health: const [],
      meds: const [],
      presence: const [],
      walks: const [],
      stations: const [],
      fills: [StationFeeding(stationId: bowl, feedingId: 'a', foodId: genericWetFoodId, foodType: 'WET', timestamp: ms(12, 6, 30))],
      members: const [],
      visits: [StationVisit(stationId: bowl, feedingId: 'a', petId: 'l', liked: true, timestamp: ms(12, 6, 30))],
    );
    expect(dayReport(d, DateTime(2026, 12, 12), full: true), contains('🍽️ Fed wet, brand not recorded'));
    expect(foodScores('l', stationMealsFor('l', d.visits, d.fills, const []), genericFoods), isEmpty);
  });

  test('water is its own line, not a meal, and picking up food leaves it down', () {
    final lilBit = Pet(id: 'l', name: "Lil' Bit");
    final bowl = bowlIdFor('l');
    final fills = [
      StationFeeding(stationId: bowl, feedingId: 'w1', foodType: 'WATER', timestamp: ms(12, 7)),
      StationFeeding(stationId: bowl, feedingId: 'w2', foodType: 'WATER', topOff: true, timestamp: ms(12, 15)),
      StationFeeding(stationId: bowl, feedingId: 'f', foodType: 'WET', timestamp: ms(12, 7)),
      StationFeeding(stationId: bowl, feedingId: 'u', foodType: StationFeeding.cleared, clears: 'WET', timestamp: ms(12, 19)),
    ];
    final d = ReportData(
      pets: [lilBit],
      foods: const [],
      health: const [],
      meds: const [],
      presence: const [],
      walks: const [],
      stations: const [],
      fills: fills,
      members: const [],
      visits: [StationVisit(stationId: bowl, feedingId: 'f', petId: 'l', timestamp: ms(12, 7))],
    );
    final r = dayReport(d, DateTime(2026, 12, 12));
    expect(r, contains("LIL' BIT\n🍽️ Fed wet 7:00 AM\n🧹 Picked up wet 7:00 PM: amount unknown\n🚰 Clean water 7:00 AM, refilled 3:00 PM"));
    expect(feedingsOf(fills, d.visits).length, 1, reason: 'water is not a meal');
    expect(stationBowls(fills, bowl, ms(12, 20)).keys, [FoodType.water], reason: 'still down after the wet was picked up');
    expect(fedLabel(['WATER']), 'Clean water');
  });

  test('summary has walks and notes; the full log can be one list in time order', () {
    final dog = Pet(id: 'd', name: 'Rex', species: 'Dog', walks: true);
    final d2 = ReportData(
      pets: [dog, ...data.pets],
      foods: data.foods,
      health: [...data.health, HealthEvent(petId: 'd', type: 'POOP', notes: 'on the walk', timestamp: ms(12, 8))],
      meds: const [],
      presence: data.presence,
      walks: [Walk(petId: 'd', minutes: 20, meters: 1200, notes: 'met the neighbor', timestamp: ms(12, 7, 30))],
      stations: data.stations,
      fills: data.fills,
      members: data.members,
      visits: data.visits,
    );
    final sum = dayReport(d2, DateTime(2026, 12, 12));
    expect(sum, contains('REX\n💩 Poop ×1\n🦮 Walk 20 min'));
    expect(sum, contains('📝 on the walk, met the neighbor'));

    final ordered = dayReport(d2, DateTime(2026, 12, 12), full: true, inOrder: true);
    final lines = ordered.split('\n').skip(2).toList();
    expect(lines.first, startsWith('6:50 AM Frankie: 👀 Seen at Porch'));
    expect(ordered, contains('7:30 AM Rex: 🦮 Walk'));
    expect(ordered, contains('Porch: picked up'));
    expect(ordered, isNot(contains('FRANKIE')), reason: 'no per-pet groups');
  });
}
