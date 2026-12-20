import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/buttons.dart';
import 'package:pettracker/data/insights.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/data/repo.dart';
import 'package:pettracker/state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps what the app saves, instead of sending it to Firestore.
class FakeRepo implements Repo {
  final saved = <String, Map<String, Map<String, dynamic>>>{};
  final deleted = <String>{};
  @override
  void save(String hid, String col, Record r) => (saved[col] ??= {})[r.id] = r.toMap();
  @override
  void saveMap(String hid, String col, String id, Map<String, dynamic> map) => (saved[col] ??= {})[id] = map;
  @override
  void deleteAll(String hid, Map<String, Iterable<String>> idsByCol) => idsByCol.values.forEach(deleted.addAll);
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError('${i.memberName}');
}

void main() {
  test('Wet in one tap: the old wet picked up 5 seconds before, the usual food down', () async {
    SharedPreferences.setMockInitialValues({'householdId': 'h', 'currentMemberId': 'mom'});
    final prefs = await SharedPreferences.getInstance();
    final repo = FakeRepo();
    final lilBit = Pet(id: 'l', name: "Lil' Bit", usualWetFoodId: 'tuna');
    final bowl = bowlIdFor('l');
    final now = nowMs();
    final old = StationFeeding(id: 'old', stationId: bowl, feedingId: 'a', foodType: 'WET', timestamp: now - 3600000);
    final dry = StationFeeding(id: 'dry', stationId: bowl, feedingId: 'b', foodType: 'DRY', timestamp: now - 3600000);
    final c = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        repoProvider.overrideWithValue(repo),
        petsProvider.overrideWith((ref) => Stream.value([lilBit])),
        stationsProvider.overrideWith((ref) => Stream.value(const <Station>[])),
        stationFeedingsProvider.overrideWith((ref) => Stream.value([old, dry])),
        stationVisitsProvider.overrideWith((ref) => Stream.value(const <StationVisit>[])),
        presenceProvider.overrideWith((ref) => Stream.value(const <PresenceEvent>[])),
      ],
    );
    addTearDown(c.dispose);
    c.listen(petsProvider, (_, _) {});
    c.listen(stationsProvider, (_, _) {});
    c.listen(stationFeedingsProvider, (_, _) {});
    c.listen(stationVisitsProvider, (_, _) {});
    c.listen(presenceProvider, (_, _) {});
    await c.read(petsProvider.future);
    await c.read(stationsProvider.future);
    await c.read(stationFeedingsProvider.future);
    await c.read(stationVisitsProvider.future);
    await c.read(presenceProvider.future);

    final store = c.read(storeProvider);
    final q = store.quickFill(bowl, FoodType.wet, at: now);
    expect(q.old?.id, 'old');
    expect(q.marker!.timestamp, now - 5000);
    expect(q.marker!.clears, 'WET', reason: 'the dry stays down');
    expect(q.fill.foodId, 'tuna');
    expect(q.visit!.petId, 'l');
    final after = stationBowls([old, dry, q.marker!, q.fill], bowl, now);
    expect(after[FoodType.wet]!.single.id, q.fill.id);
    expect(after[FoodType.dry]!.single.id, 'dry');

    // Dry with no usual food: not recorded. Topped off: nothing picked up.
    final top = store.quickFill(bowl, FoodType.dry, topOff: true, at: now);
    expect(top.marker, isNull);
    expect(top.fill.foodId, genericDryFoodId);

    // Water: no food, nobody "ate".
    final water = store.quickFill(bowl, FoodType.water, at: now);
    expect(water.fill.foodId, isNull);
    expect(water.visit, isNull);

    store.undoQuickFill(q);
    expect(repo.deleted, containsAll([q.fill.id, q.marker!.id, q.visit!.id]));
  });

  test('the simple view splits Put down into Wet and Dry', () {
    expect(oneTapFeeding([ActionButton.feed, ActionButton.poop]), [ActionButton.wet, ActionButton.dry, ActionButton.poop]);
    final (all, _) = petButtons(Pet(name: 'x'), hasStations: false);
    expect(all, isNot(contains(ActionButton.wet)), reason: 'admins pick Put down, not Wet and Dry');
  });
}
