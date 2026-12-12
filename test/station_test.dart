import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/insights.dart';
import 'package:pettracker/data/models.dart';

int ms(int h, [int min = 0]) => DateTime(2026, 12, 12, h, min).millisecondsSinceEpoch;

void main() {
  test('an outdoor cat already marked as here gets no second arrival', () {
    final events = [
      PresenceEvent(petId: 'f', arrived: true, timestamp: ms(6)),
      PresenceEvent(petId: 'f', arrived: false, timestamp: ms(6, 30)),
    ];
    expect(alreadyHere(events, ms(7)), isFalse, reason: 'left since');
    expect(alreadyHere([events.first], ms(7)), isTrue);
    expect(alreadyHere([events.first], ms(9)), isFalse, reason: 'arrived too long ago');
    expect(alreadyHere(const [], ms(7)), isFalse);
  });

  test('one feeding at two stations keeps each bowl separate, and favorites count it once', () {
    final stations = [Station(id: 'porch', name: 'Porch'), Station(id: 'shed', name: 'Shed')];
    final food = Food(id: 'tuna', name: 'Tuna');
    final meal = Meal(petId: 'f', foodId: 'tuna', foodType: 'WET', feedingId: 'x', timestamp: ms(7));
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
    final scores = foodScores('f', [meal], sm, [food]);
    expect(scores.single.timesServed, 1);
  });

  test('bowls down: the newest fresh serving plus top-offs, until picked up', () {
    final wet = Meal(petId: 'f', foodType: 'WET', timestamp: ms(7));
    final dry = Meal(petId: 'f', foodType: 'DRY', timestamp: ms(7));
    final top = Meal(petId: 'f', foodType: 'DRY', topOff: true, timestamp: ms(12));
    final oldDry = Meal(petId: 'f', foodType: 'DRY', timestamp: ms(6));
    var bowls = bowlsDown([oldDry, wet, dry, top], ms(13));
    expect(bowls[FoodType.wet], [wet]);
    expect(bowls[FoodType.dry], [dry, top]);
    // Before the top-off, only the fresh dry was down.
    expect(bowlsDown([oldDry, wet, dry, top], ms(8))[FoodType.dry], [dry]);
    // Wet picked up at 9: nothing wet down at 13, but still down at 8.
    final picked = wet.withResult(4, false, pickedUpAt: ms(9));
    bowls = bowlsDown([picked, dry, top], ms(13));
    expect(bowls.containsKey(FoodType.wet), isFalse);
    expect(bowlsDown([picked], ms(8))[FoodType.wet], [picked]);
  });
}
