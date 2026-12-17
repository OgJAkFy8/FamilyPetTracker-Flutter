import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/insights.dart';
import 'package:pettracker/data/models.dart';

int ms(int h, [int min = 0]) => DateTime(2026, 12, 12, h, min).millisecondsSinceEpoch;

void main() {
  test('an outdoor cat already marked as here gets no second arrival', () {
    final events = [PresenceEvent(petId: 'f', arrived: true, timestamp: ms(6)), PresenceEvent(petId: 'f', arrived: false, timestamp: ms(6, 30))];
    expect(alreadyHere(events, ms(7)), isFalse, reason: 'left since');
    expect(alreadyHere([events.first], ms(7)), isTrue);
    expect(alreadyHere([events.first], ms(9)), isFalse, reason: 'arrived too long ago');
    expect(alreadyHere(const [], ms(7)), isFalse);
  });

  test('one feeding at two stations keeps each bowl separate, and favorites count it once', () {
    final stations = [Station(id: 'porch', name: 'Porch'), Station(id: 'shed', name: 'Shed')];
    final food = Food(id: 'tuna', name: 'Tuna');
    final fills = [
      StationFeeding(stationId: 'porch', feedingId: 'x', foodId: 'tuna', foodType: 'WET', timestamp: ms(7)),
      StationFeeding(stationId: 'shed', feedingId: 'x', foodId: 'tuna', foodType: 'WET', timestamp: ms(7)),
      StationFeeding(stationId: 'porch', feedingId: 'c', foodType: StationFeeding.cleared, timestamp: ms(22)),
    ];
    final visits = [
      StationVisit(stationId: 'porch', feedingId: 'x', petId: 'f', timestamp: ms(7)),
      StationVisit(stationId: 'shed', feedingId: 'x', petId: 'f', timestamp: ms(7)),
    ];
    final sm = stationMealsFor('f', visits, fills, stations);
    expect(sm.map((m) => m.servings.length), [1, 1]);
    expect(fills.last.isCleared, isTrue);
    final scores = foodScores('f', sm, [food]);
    expect(scores.single.timesServed, 2, reason: 'one serving at each station');
  });

  test('old meals become bowl records, once, with pick-ups and who ate', () {
    final wet = Meal(id: 'w', petId: 'f', foodType: 'WET', feedingId: 'x', quartersEaten: 3, pickedUpAt: ms(9), timestamp: ms(7));
    final dry = Meal(id: 'd', petId: 'f', foodType: 'DRY', feedingId: 'x', timestamp: ms(7));
    final top = Meal(id: 't', petId: 'f', foodType: 'DRY', topOff: true, timestamp: ms(12));
    final (fills, visits) = convertMeals([wet, dry, top], const {}, const {});
    expect(fills.map((f) => f.id), containsAll(['m-w', 'm-d', 'u-w', 'm-t']));
    expect(visits.map((v) => v.stationId).toSet(), {bowlIdFor('f')});
    final bowls = stationBowls(fills, bowlIdFor('f'), ms(13));
    expect(bowls.containsKey(FoodType.wet), isFalse, reason: 'the wet was picked up at 9');
    expect(bowls[FoodType.dry]!.map((f) => f.id), ['m-d', 'm-t']);
    expect(pickupLabel(fills, fills.firstWhere((f) => f.id == 'u-w')), 'Picked up wet: ¼ not eaten');
    // Running it again adds nothing.
    final again = convertMeals([wet, dry, top], {...fills.map((f) => f.id), ...visits.map((v) => v.id)}, const {});
    expect(again.$1, isEmpty);
    expect(again.$2, isEmpty);
  });
}
