// Figures worked out from the records: what's in each bowl, when each pet last ate,
// favorite foods. Every bowl works the same way, whether it's a pet's own bowl or a
// shared feeding station.

import '../util/format.dart';
import 'models.dart';

/// A pet's own bowl, before it has been shared (when it's shared, a station with the
/// same id takes its place).
Station ownBowl(Pet p) => Station(id: bowlIdFor(p.id), name: "${p.name}'s bowl", petIds: p.id, createdAt: p.createdAt);

/// Every place food goes down: the feeding stations, and each pet's own bowl.
List<Station> allBowls(List<Pet> pets, List<Station> stations) {
  final ids = {for (final s in stations) s.id};
  return [...stations, for (final p in pets) if (!ids.contains(bowlIdFor(p.id))) ownBowl(p)];
}

/// A pet's own bowl is shared once a station exists with its id.
bool isShared(Pet p, List<Station> stations) => stations.any((s) => s.id == bowlIdFor(p.id));

const _day = 24 * 3600 * 1000;

/// What's in a bowl at [at], by food type: the newest fresh serving of each type and
/// any top-offs since, oldest first. A pick-up empties all of them, or one type.
/// Food over four days old doesn't count.
Map<FoodType, List<StationFeeding>> stationBowls(Iterable<StationFeeding> fills, String stationId, int at) {
  final recent = fills.where((f) => f.stationId == stationId && f.timestamp <= at && f.timestamp > at - 4 * _day).toList()
    ..sort((a, b) {
      final c = b.timestamp.compareTo(a.timestamp);
      // A pick-up logged at the same minute as a fill counts as after it.
      if (c != 0) return c;
      return (b.isCleared ? 1 : 0) - (a.isCleared ? 1 : 0);
    });
  final bowls = <FoodType, List<StationFeeding>>{};
  final closed = <FoodType>{};
  for (final f in recent) {
    if (f.isCleared) {
      if (f.clears.isEmpty) break;
      closed.add(FoodType.from(f.clears));
      continue;
    }
    final type = FoodType.from(f.foodType);
    if (closed.contains(type)) continue;
    bowls.putIfAbsent(type, () => []).add(f);
    if (!f.topOff) closed.add(type);
  }
  return {for (final e in bowls.entries) e.key: e.value.reversed.toList()};
}

/// Food put down together at one bowl, and the pets who ate it then.
class Feeding {
  final List<StationFeeding> servings;
  final List<StationVisit> eaters;
  Feeding(this.servings, this.eaters);
  StationFeeding get first => servings.first;
  String get stationId => first.stationId;
  int get time => first.timestamp;
  bool get topOff => first.topOff;
  String get label => fedLabel(servings.map((s) => s.foodType), topOff: topOff);

  /// How much was eaten, if it was checked: "ate ¾", or "wet: ate ¾, dry: ate all".
  String get eaten {
    final checked = servings.where((s) => s.quartersEaten >= 0 && !s.topOff).toList();
    if (checked.isEmpty) return '';
    if (checked.length == 1) return eatenLabel(checked.first.quartersEaten);
    return checked.map((s) => '${FoodType.from(s.foodType).label.toLowerCase()}: ${eatenLabel(s.quartersEaten)}').join(', ');
  }
}

/// Every feeding (fills grouped by bowl and feeding id, pick-ups left out), newest first.
List<Feeding> feedingsOf(Iterable<StationFeeding> fills, Iterable<StationVisit> visits) {
  final groups = <String, List<StationFeeding>>{};
  // Water isn't a meal.
  for (final f in fills.where((f) => !f.isCleared && !f.isWater)) {
    groups.putIfAbsent('${f.stationId}|${f.feedingId}', () => []).add(f);
  }
  final eaters = <String, List<StationVisit>>{};
  for (final v in visits.where((v) => v.feedingId != null)) {
    eaters.putIfAbsent('${v.stationId}|${v.feedingId}', () => []).add(v);
  }
  return [
    for (final e in groups.entries)
      Feeding(e.value, [
        // Who was there when it went down, not who came by later.
        for (final v in eaters[e.key] ?? const <StationVisit>[])
          if (v.timestamp == e.value.first.timestamp) v,
      ]),
  ]..sort((a, b) => b.time.compareTo(a.time));
}

/// The feedings a pet ate: put down with that pet ticked, at its own bowl or a station.
List<Feeding> feedingsFor(String petId, List<Feeding> all) => all.where((f) => f.eaters.any((v) => v.petId == petId)).toList();

/// The newest sign a pet ate: a feeding it was ticked for, or being seen at a bowl
/// while food was down.
class LastAte {
  final int time;
  final String? memberId;

  /// Null at the pet's own bowl.
  final String? stationName;
  final Feeding? feeding;
  const LastAte(this.time, this.memberId, {this.stationName, this.feeding});
}

LastAte? lastAte(Pet pet, List<StationFeeding> fills, List<StationVisit> visits, List<Station> bowls, {int? before}) {
  StationVisit? newest;
  for (final v in visits.where((v) => v.petId == pet.id && v.feedingId != null && (before == null || v.timestamp <= before))) {
    if (newest == null || v.timestamp > newest.timestamp) newest = v;
  }
  if (newest == null) return null;
  final v = newest;
  final servings = fills.where((f) => f.stationId == v.stationId && f.feedingId == v.feedingId && !f.isCleared).toList();
  final own = v.stationId == bowlIdFor(pet.id);
  final name = bowls.where((s) => s.id == v.stationId).firstOrNull?.name ?? 'a station';
  return LastAte(
    v.timestamp,
    v.memberId,
    stationName: own ? null : name,
    feeding: servings.isNotEmpty && servings.first.timestamp == v.timestamp ? Feeding(servings, [v]) : null,
  );
}

/// "Fed 7:05 AM by Erik · ate ¼" at the pet's own bowl, or "At Porch 7:05 AM by Erik".
String lastAteLine(LastAte? a, Map<String, String> memberNames, String Function(int) time) {
  if (a == null) return '🍽️ No meals logged yet';
  final by = memberNames[a.memberId] != null ? ' by ${memberNames[a.memberId]}' : '';
  if (a.stationName != null) return '🍽️ At ${a.stationName} ${time(a.time)}$by';
  final eaten = a.feeding?.eaten ?? '';
  return '🍽️ Fed ${time(a.time)}$by${eaten.isEmpty ? '' : ' · $eaten'}';
}

/// How long a dry bowl may stay down: until the next day with medicine in it,
/// otherwise three days.
int dryBowlLimit(List<StationFeeding> bowl) => bowl.any((f) => f.hasMeds) ? _day : 3 * _day;

/// "Dry down 26 h" for a pet's own dry bowl, with 💊 if medicine is in it; null if
/// none is down.
String? dryBowlLine(Pet pet, List<StationFeeding> fills, int now) {
  final bowl = stationBowls(fills, bowlIdFor(pet.id), now)[FoodType.dry];
  if (bowl == null) return null;
  final hours = ((now - bowl.first.timestamp) / 3600000).floor();
  final age = hours < 48 ? '$hours h' : '${(hours / 24).floor()} days';
  return '🥣 Dry down $age${bowl.any((f) => f.hasMeds) ? ' 💊' : ''}';
}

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

/// One visit by a pet to a bowl, with what was in it then.
class PetStationMeal {
  final StationVisit visit;
  final String stationName;
  final List<StationFeeding> servings;

  /// How many different pets ate from the same food.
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

/// Favorite foods from everything a pet ate. Food shared with other pets counts toward
/// likes but not the amount.
List<FoodScore> foodScores(String petId, List<PetStationMeal> meals, List<Food> foods) {
  final byId = {for (final f in foods) f.id: f};
  final served = <String, int>{}, liked = <String, int>{}, qCount = <String, int>{};
  final qSum = <String, double>{};
  for (final sm in meals) {
    for (final f in sm.servings.where((f) => !f.topOff)) {
      final foodId = f.foodId;
      if (foodId == null || isGenericFood(foodId) || !byId.containsKey(foodId)) continue;
      served[foodId] = (served[foodId] ?? 0) + 1;
      if (sm.visit.liked) liked[foodId] = (liked[foodId] ?? 0) + 1;
      if (sm.petsSharing <= 1 && f.quartersEaten >= 0) {
        qSum[foodId] = (qSum[foodId] ?? 0) + f.quartersEaten;
        qCount[foodId] = (qCount[foodId] ?? 0) + 1;
      }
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

/// Converts meals logged the old way (one record per pet per serving, which the
/// original app still writes) into bowl records. Ids are derived from the meal's, so
/// running it again adds nothing; [have] is the ids already there.
(List<StationFeeding>, List<StationVisit>) convertMeals(List<Meal> meals, Set<String> have, Set<String> stationFeedingIds) {
  final fills = <StationFeeding>[];
  final visits = <StationVisit>[];
  final groups = <String, List<Meal>>{};
  for (final m in meals) {
    groups.putIfAbsent(m.feedingId ?? m.id, () => []).add(m);
  }
  for (final g in groups.values) {
    final first = g.first;
    // Fed at a station by the new app: already there as station records.
    if (first.feedingId != null && stationFeedingIds.contains(first.feedingId)) continue;
    final bowl = bowlIdFor(first.petId);
    final feedingId = 'm-${first.feedingId ?? first.id}';
    for (final m in g) {
      if (have.contains('m-${m.id}')) continue;
      fills.add(
        StationFeeding(
          id: 'm-${m.id}',
          stationId: bowl,
          feedingId: feedingId,
          foodId: m.foodId,
          foodType: m.foodType,
          quartersEaten: m.quartersEaten,
          photoPath: m.photoPath,
          memberId: m.memberId,
          notes: m.notes,
          timestamp: m.timestamp,
          topOff: m.topOff,
          portion: m.portion,
          hasMeds: m.hasMeds,
        ),
      );
      final up = m.pickedUpAt;
      if (up != null && !m.topOff && !have.contains('u-${m.id}')) {
        fills.add(
          StationFeeding(id: 'u-${m.id}', stationId: bowl, feedingId: 'u-${m.id}', foodType: StationFeeding.cleared, clears: m.foodType, memberId: m.memberId, timestamp: up),
        );
      }
    }
    if (!have.contains('v-$feedingId')) {
      visits.add(StationVisit(id: 'v-$feedingId', stationId: bowl, feedingId: feedingId, petId: first.petId, liked: g.any((m) => m.liked), memberId: first.memberId, timestamp: first.timestamp));
    }
  }
  return (fills, visits);
}

/// What a pick-up took away: "Picked up dry: ¾ not eaten", "Picked up wet and dry",
/// "Picked up wet: amount unknown" (at a station, just "Picked up wet").
String pickupLabel(Iterable<StationFeeding> fills, StationFeeding marker) {
  final before = stationBowls(fills, marker.stationId, marker.timestamp - 1);
  final types = [
    for (final t in const [FoodType.wet, FoodType.dry, FoodType.treat, FoodType.water])
      if (before.containsKey(t) && marker.clearsType(t)) t,
  ];
  if (types.isEmpty) return 'Picked up';
  final names = [for (final t in types) t.label.toLowerCase()];
  final what = names.length == 1 ? names.single : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  final amounts = [
    for (final t in types)
      if (t != FoodType.water && before[t]!.first.quartersEaten >= 0) '${types.length > 1 ? '${t.label.toLowerCase()} ' : ''}${leftLabel(before[t]!.first.quartersEaten)}',
  ];
  // Stations don't track amounts, so say nothing rather than "unknown".
  // Water has no amount; nor do stations.
  if (amounts.isEmpty && (petOfBowl(marker.stationId) == null || types.every((t) => t == FoodType.water))) return 'Picked up $what';
  return 'Picked up $what: ${amounts.isEmpty ? 'amount unknown' : amounts.join(', ')}';
}

/// Food taken away because fresh food of the same type replaced it, when how much was
/// left was noted: (time, "Picked up wet: ¼ not eaten"). Pick-ups logged on their own
/// are separate entries; see [pickupLabel].
List<(int, String)> replacedLines(Iterable<StationFeeding> fills, String bowlId) {
  final mine = fills.where((f) => f.stationId == bowlId).toList();
  return [
    for (final n in mine.where((f) => !f.isCleared && !f.topOff))
      if (stationBowls(mine, bowlId, n.timestamp - 1)[FoodType.from(n.foodType)]?.first case final old? when old.quartersEaten >= 0)
        (n.timestamp, 'Picked up ${FoodType.from(n.foodType).label.toLowerCase()}: ${leftLabel(old.quartersEaten)}'),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}

/// When the water at a bowl is due to be cleaned, [hours] after clean water went down
/// (refills don't count), or null if no water is down or the reminder is off.
int? waterDueAt(String bowlId, List<StationFeeding> fills, int now, int hours) {
  final bowl = stationBowls(fills, bowlId, now)[FoodType.water];
  if (bowl == null || hours <= 0) return null;
  return bowl.first.timestamp + hours * 3600 * 1000;
}

/// "a day", "12 hours", "2 days".
String waterAge(int hours) => hours == 24 ? 'a day' : hours % 24 == 0 ? '${hours ~/ 24} days' : '$hours hours';

/// "🚰 Water since 7:00 AM" (and when it was last topped off) for a bowl, or null if
/// no water is down.
String? waterLine(String bowlId, List<StationFeeding> fills, int now, String Function(int) time) {
  final bowl = stationBowls(fills, bowlId, now)[FoodType.water];
  if (bowl == null) return null;
  return '$waterEmoji Water since ${time(bowl.first.timestamp)}${bowl.length > 1 ? ', refilled ${time(bowl.last.timestamp)}' : ''}';
}
