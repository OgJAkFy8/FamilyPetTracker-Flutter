// Figures worked out from the records: favorite foods and what a pet ate at stations.

import '../util/format.dart';
import 'models.dart';

class FoodScore {
  final String foodId, name, brand;
  final int timesServed, timesLiked;

  /// Average of the servings whose bowl was checked; null if none were.
  final double? avgQuarters;
  FoodScore(this.foodId, this.name, this.brand, this.timesServed, this.timesLiked, this.avgQuarters);
  double get likedRatio => timesServed == 0 ? 0 : timesLiked / timesServed;

  /// 0..1: thumbs-ups count a bit more than how much was eaten.
  double get score => likedRatio * 0.6 + ((avgQuarters ?? 2.0) / 4.0) * 0.4;
}

/// One visit by a pet to a station, with what was in the bowl then.
class PetStationMeal {
  final StationVisit visit;
  final String stationName;
  final List<StationFeeding> servings;

  /// How many different pets ate from the same fill.
  final int petsSharing;
  PetStationMeal(this.visit, this.stationName, this.servings, this.petsSharing);
}

List<PetStationMeal> stationMealsFor(String petId, List<StationVisit> visits, List<StationFeeding> fills, List<Station> stations) {
  final names = {for (final s in stations) s.id: s.name};
  // One feeding can fill several stations, so a fill is a station and a feeding id.
  String key(String stationId, String? feedingId) => '$stationId|$feedingId';
  final byFill = <String, List<StationFeeding>>{};
  for (final f in fills.where((f) => !f.isCleared)) {
    byFill.putIfAbsent(key(f.stationId, f.feedingId), () => []).add(f);
  }
  final sharing = <String, Set<String>>{};
  for (final v in visits) {
    if (v.feedingId != null && v.petId != null) sharing.putIfAbsent(key(v.stationId, v.feedingId), () => {}).add(v.petId!);
  }
  return [
    for (final v in visits.where((v) => v.petId == petId))
      PetStationMeal(
        v,
        names[v.stationId] ?? 'a station',
        byFill[key(v.stationId, v.feedingId)] ?? const [],
        sharing[key(v.stationId, v.feedingId)]?.length ?? 1,
      ),
  ]..sort((a, b) => b.visit.timestamp.compareTo(a.visit.timestamp));
}

/// Favorite foods from meals and station visits. A shared fill counts toward likes but not the amount.
List<FoodScore> foodScores(String petId, List<Meal> meals, List<PetStationMeal> stationMeals, List<Food> foods) {
  final byId = {for (final f in foods) f.id: f};
  final served = <String, int>{}, liked = <String, int>{}, qCount = <String, int>{};
  final qSum = <String, double>{};
  void add(String? foodId, bool l, int q, bool countAmount) {
    if (foodId == null || !byId.containsKey(foodId)) return;
    served[foodId] = (served[foodId] ?? 0) + 1;
    if (l) liked[foodId] = (liked[foodId] ?? 0) + 1;
    if (countAmount && q >= 0) {
      qSum[foodId] = (qSum[foodId] ?? 0) + q;
      qCount[foodId] = (qCount[foodId] ?? 0) + 1;
    }
  }

  for (final m in meals.where((m) => m.petId == petId)) {
    add(m.foodId, m.liked, m.quartersEaten, true);
  }
  // A pet fed at a station already counts through its meal.
  final fedHere = {for (final m in meals.where((m) => m.petId == petId)) m.feedingId};
  for (final sm in stationMeals.where((sm) => !fedHere.contains(sm.visit.feedingId))) {
    for (final f in sm.servings) {
      add(f.foodId, sm.visit.liked, f.quartersEaten, sm.petsSharing <= 1);
    }
  }
  return [
    for (final id in served.keys)
      FoodScore(
        id,
        byId[id]!.flavor.isEmpty ? byId[id]!.name : '${byId[id]!.name} · ${byId[id]!.flavor}',
        byId[id]!.brand,
        served[id]!,
        liked[id] ?? 0,
        qCount[id] == null ? null : qSum[id]! / qCount[id]!,
      ),
  ]..sort((a, b) {
    final c = b.score.compareTo(a.score);
    return c != 0 ? c : b.timesServed.compareTo(a.timesServed);
  });
}

/// Whether a pet was already marked as arriving in the two hours before [feedTime],
/// with no departure since, so feeding it needs no new arrival.
bool alreadyHere(Iterable<PresenceEvent> events, int feedTime) {
  final before = events.where((e) => e.timestamp <= feedTime).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  final last = before.firstOrNull;
  return last != null && last.arrived && feedTime - last.timestamp <= 2 * 3600 * 1000;
}

/// The bowls a pet has down at [at], one per food type (treats aside): the newest
/// fresh serving that hasn't been picked up, and any top-offs since, oldest first.
/// Servings over four days old don't count.
Map<FoodType, List<Meal>> bowlsDown(Iterable<Meal> petMeals, int at) {
  final bowls = <FoodType, List<Meal>>{};
  for (final type in [FoodType.wet, FoodType.dry]) {
    final recent = petMeals.where((m) => m.foodType == type.key && m.timestamp <= at && m.timestamp > at - 4 * 24 * 3600 * 1000).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final bowl = <Meal>[];
    for (final m in recent) {
      if (m.pickedUpAt != null && m.pickedUpAt! <= at) break;
      bowl.add(m);
      if (!m.topOff) break;
    }
    if (bowl.isNotEmpty) bowls[type] = bowl.reversed.toList();
  }
  return bowls;
}

/// What's in a station's bowls at [at], by food type: the newest fresh serving of each
/// type and any top-offs since, oldest first. Picking up the bowls empties them all.
Map<FoodType, List<StationFeeding>> stationBowls(Iterable<StationFeeding> fills, String stationId, int at) {
  final recent = fills.where((f) => f.stationId == stationId && f.timestamp <= at).toList()
    ..sort((a, b) {
      final c = b.timestamp.compareTo(a.timestamp);
      // A pick-up logged at the same minute as a fill counts as after it.
      if (c != 0) return c;
      return (b.isCleared ? 1 : 0) - (a.isCleared ? 1 : 0);
    });
  final bowls = <FoodType, List<StationFeeding>>{};
  final closed = <FoodType>{};
  for (final f in recent) {
    if (f.isCleared) break;
    final type = FoodType.from(f.foodType);
    if (closed.contains(type)) continue;
    bowls.putIfAbsent(type, () => []).add(f);
    if (!f.topOff) closed.add(type);
  }
  return {for (final e in bowls.entries) e.key: e.value.reversed.toList()};
}

/// The newest sign a pet ate: a meal, or being seen at a station while food was down.
/// Station sightings only count for outdoor pets, who eat from shared dishes.
class LastAte {
  final int time;
  final String? memberId, stationName;
  final Meal? meal;
  const LastAte(this.time, this.memberId, {this.meal, this.stationName});
}

LastAte? lastAte(Pet pet, Iterable<Meal> meals, Iterable<StationVisit> visits, List<Station> stations, {int? before}) {
  bool ok(int t) => before == null || t <= before;
  Meal? meal;
  for (final m in meals.where((m) => m.petId == pet.id && ok(m.timestamp))) {
    if (meal == null || m.timestamp > meal.timestamp) meal = m;
  }
  StationVisit? visit;
  if (pet.outdoor) {
    for (final v in visits.where((v) => v.petId == pet.id && v.feedingId != null && ok(v.timestamp))) {
      if (visit == null || v.timestamp > visit.timestamp) visit = v;
    }
  }
  if (visit != null && (meal == null || visit.timestamp > meal.timestamp)) {
    final name = stations.where((s) => s.id == visit!.stationId).firstOrNull?.name ?? 'a station';
    return LastAte(visit.timestamp, visit.memberId, stationName: name);
  }
  return meal == null ? null : LastAte(meal.timestamp, meal.memberId, meal: meal);
}

/// "Fed 7:05 AM by Erik · ate ¼" or "At Porch 7:05 AM by Erik".
String lastAteLine(LastAte? a, Map<String, String> memberNames, String Function(int) time) {
  if (a == null) return '🍽️ No meals logged yet';
  final by = memberNames[a.memberId] != null ? ' by ${memberNames[a.memberId]}' : '';
  if (a.stationName != null) return '🍽️ At ${a.stationName} ${time(a.time)}$by';
  final q = a.meal!.quartersEaten;
  return '🍽️ Fed ${time(a.time)}$by${q >= 0 ? ' · ${eatenLabel(q)}' : ''}';
}


/// "Dry down 26 h" for an indoor pet's dry bowl, with 💊 if medicine is in it; null if
/// none is down.
String? dryBowlLine(Pet pet, Iterable<Meal> meals, int now) {
  if (pet.outdoor) return null;
  final bowl = bowlsDown(meals.where((m) => m.petId == pet.id), now)[FoodType.dry];
  if (bowl == null) return null;
  final hours = ((now - bowl.first.timestamp) / 3600000).floor();
  final age = hours < 48 ? '$hours h' : '${(hours / 24).floor()} days';
  return '🥣 Dry down $age${bowl.any((m) => m.hasMeds) ? ' 💊' : ''}';
}

/// Meals grouped into feedings (the servings put down together), newest first.
List<List<Meal>> feedingsOf(Iterable<Meal> meals) {
  final groups = <String, List<Meal>>{};
  for (final m in meals) {
    groups.putIfAbsent(m.feedingId ?? m.id, () => []).add(m);
  }
  return groups.values.toList()..sort((a, b) => b.first.timestamp.compareTo(a.first.timestamp));
}
