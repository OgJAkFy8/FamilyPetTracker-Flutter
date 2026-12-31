// App state: who is signed in, which household this phone uses, who is holding the
// phone, and live lists of every kind of record in the household.

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/buttons.dart';
import 'data/care_alerts.dart';
import 'data/chores.dart';
import 'data/insights.dart';
import 'data/models.dart';
import 'data/repo.dart';
import 'data/sun.dart';

final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('Set in main()'));
final repoProvider = Provider<Repo>((ref) => Repo(FirebaseFirestore.instance));

final authProvider = StreamProvider<User?>((ref) => FirebaseAuth.instance.authStateChanges());

/// A setting saved on this phone only.
class _PrefNotifier<T> extends Notifier<T> {
  _PrefNotifier(this.key, this.read, this.write);
  final String key;
  final T Function(SharedPreferences p, String key) read;
  final Future<void> Function(SharedPreferences p, String key, T value) write;
  @override
  T build() => read(ref.watch(prefsProvider), key);
  void set(T value) {
    write(ref.read(prefsProvider), key, value);
    state = value;
  }
}

NotifierProvider<_PrefNotifier<String?>, String?> _stringPref(String key) =>
    NotifierProvider(() => _PrefNotifier<String?>(key, (p, k) => p.getString(k), (p, k, v) => v == null ? p.remove(k) : p.setString(k, v)));

/// The household this phone shows.
final householdIdProvider = _stringPref('householdId');

/// The family member holding this phone. Reminders assigned to others don't ring here.
final currentMemberIdProvider = _stringPref('currentMemberId');

/// A pet's tile changes color if it ate within this many hours.
final fedWindowHoursProvider = NotifierProvider(() => _PrefNotifier<int>('fedWindowHours', (p, k) => p.getInt(k) ?? 3, (p, k, v) => p.setInt(k, v)));

/// Basic shows one-tap buttons; Advanced adds foods, portions and how much was eaten.
final advancedModeProvider = NotifierProvider(() => _PrefNotifier<bool>('advancedMode', (p, k) => p.getBool(k) ?? false, (p, k, v) => p.setBool(k, v)));

/// Feeding an outdoor pet logs its arrival this many minutes earlier, unless it was
/// already marked as here. 0 turns it off.
final arrivalLeadMinutesProvider = NotifierProvider(() => _PrefNotifier<int>('arrivalLeadMinutes', (p, k) => p.getInt(k) ?? 3, (p, k, v) => p.setInt(k, v)));

NotifierProvider<_PrefNotifier<bool>, bool> _boolPref(String key, bool fallback) =>
    NotifierProvider(() => _PrefNotifier<bool>(key, (p, k) => p.getBool(k) ?? fallback, (p, k, v) => p.setBool(k, v)));
NotifierProvider<_PrefNotifier<int>, int> _intPref(String key, int fallback) =>
    NotifierProvider(() => _PrefNotifier<int>(key, (p, k) => p.getInt(k) ?? fallback, (p, k, v) => p.setInt(k, v)));

// The evening pick-up reminder. Kept on this phone only, including the city, which is
// never uploaded.
final pickupOnProvider = _boolPref('pickupOn', true);
final pickupAtSunsetProvider = _boolPref('pickupAtSunset', false);
final pickupTimeProvider = _intPref('pickupTime', 19 * 60);
final pickupSunsetOffsetProvider = _intPref('pickupSunsetOffset', 60);
final pickupCityProvider = _stringPref('pickupCity');
final leftoverOnProvider = _boolPref('leftoverOn', false);

/// Points, stars and streaks for chores. Off: chores are just reminders that check
/// themselves off.
final chorePointsProvider = _boolPref('chorePoints', false);
final leftoverAfterProvider = _intPref('leftoverAfter', 60);

/// Hours before a water bowl is due to be cleaned; 0 turns the reminder off. On this phone.
final waterHoursProvider = _intPref('waterHours', 24);

final pickupSettingsProvider = Provider<PickupSettings>(
  (ref) => PickupSettings(
    on: ref.watch(pickupOnProvider),
    atSunset: ref.watch(pickupAtSunsetProvider),
    timeOfDay: ref.watch(pickupTimeProvider),
    sunsetOffset: ref.watch(pickupSunsetOffsetProvider),
    city: City.parse(ref.watch(pickupCityProvider) ?? ''),
    leftover: ref.watch(leftoverOnProvider),
    leftoverAfter: ref.watch(leftoverAfterProvider),
  ),
);

final householdProvider = StreamProvider<Household?>((ref) {
  final hid = ref.watch(householdIdProvider);
  if (hid == null) return Stream.value(null);
  return ref.watch(repoProvider).watchHousehold(hid);
});

StreamProvider<List<T>> _collection<T>(String col, FromDoc<T> from, {List<T> builtIn = const []}) => StreamProvider<List<T>>((ref) {
  final hid = ref.watch(householdIdProvider);
  final user = ref.watch(authProvider).value;
  if (hid == null || user == null) return Stream.value(<T>[...builtIn]);
  final docs = ref.watch(repoProvider).watch(hid, col, from);
  return builtIn.isEmpty ? docs : docs.map((l) => [...builtIn, ...l]);
});

final petsProvider = _collection(Col.pets, Pet.fromDoc);
final membersProvider = _collection(Col.members, Member.fromDoc);
/// Includes the built-in wet and dry (unspecified).
final foodsProvider = _collection(Col.foods, Food.fromDoc, builtIn: genericFoods);
final mealsProvider = _collection(Col.meals, Meal.fromDoc);
final healthProvider = _collection(Col.health, HealthEvent.fromDoc);
final presenceProvider = _collection(Col.presence, PresenceEvent.fromDoc);
final remindersProvider = _collection(Col.reminders, Reminder.fromDoc);
final stationsProvider = _collection(Col.stations, Station.fromDoc);
final stationFeedingsProvider = _collection(Col.stationFeedings, StationFeeding.fromDoc);
final stationVisitsProvider = _collection(Col.stationVisits, StationVisit.fromDoc);
final medsProvider = _collection(Col.meds, MedDose.fromDoc);
final walksProvider = _collection(Col.walks, Walk.fromDoc);
final choresProvider = _collection(Col.chores, Chore.fromDoc);
final choreMarksProvider = _collection(Col.choreMarks, ChoreMark.fromDoc);

/// Chores is on once the head of household has moved someone into Settings → Chores.
final choresOnProvider = Provider<bool>((ref) => (ref.watch(membersProvider).value ?? const <Member>[]).any((m) => m.chores));

/// This phone's person's chores today, as buttons, by pet or station id: they come first.
final myChoreButtonsProvider = Provider<Map<String, Set<ActionButton>>>((ref) {
  final me = ref.watch(currentMemberIdProvider);
  if (me == null || !ref.watch(choresOnProvider)) return const {};
  final out = <String, Set<ActionButton>>{};
  for (final cd in ref.watch(choreBookProvider).day(DateTime.now(), nowMs()).where((cd) => cd.doers.contains(me))) {
    final b = buttonForChore(ChoreKind.from(cd.chore.kind));
    final where = cd.chore.stationId ?? cd.chore.petId;
    if (b != null && where != null) (out[where] ??= {}).add(b);
  }
  return out;
});

/// How many of this phone's person's chores are due or overdue right now.
final myOpenChoresProvider = Provider<int>((ref) {
  final me = ref.watch(currentMemberIdProvider);
  if (me == null || !ref.watch(choresOnProvider)) return 0;
  final now = nowMs();
  return ref
      .watch(choreBookProvider)
      .day(DateTime.now(), now)
      .where((cd) => cd.doers.contains(me) && (cd.state == ChoreState.due || cd.state == ChoreState.overdue))
      .length;
});

/// Who has which chore and whether it's done, worked out from everything logged.
final choreBookProvider = Provider<ChoreBook>((ref) {
  List<T> l<T>(StreamProvider<List<T>> p) => ref.watch(p).value ?? <T>[];
  return ChoreBook(
    chores: l(choresProvider),
    marks: l(choreMarksProvider),
    visits: l(stationVisitsProvider),
    health: l(healthProvider),
    walks: l(walksProvider),
    meds: l(medsProvider),
    stationFeedings: l(stationFeedingsProvider),
  );
});

/// The current value of a list, or empty while it loads.
extension WatchList on WidgetRef {
  List<T> list<T>(StreamProvider<List<T>> p) => watch(p).value ?? <T>[];
}

final storeProvider = Provider<Store>((ref) => Store(ref));

/// One serving (dry or wet) in a feeding.
class Serving {
  final FoodType type;
  final String? selectedFoodId, barcode, photoPath;
  final String foodName, brand, flavor, size;
  final int quarters, portion;
  final bool liked, topOff, hasMeds;
  Serving({
    required this.type,
    this.selectedFoodId,
    required this.foodName,
    this.brand = '',
    this.flavor = '',
    this.size = '',
    this.barcode,
    this.quarters = notChecked,
    this.portion = 4,
    this.topOff = false,
    this.liked = false,
    this.photoPath,
    this.hasMeds = false,
  });
}

/// Everything that changes data.
class Store {
  Store(this.ref);
  final Ref ref;

  Repo get _repo => ref.read(repoProvider);
  String get _hid => ref.read(householdIdProvider) ?? (throw StateError('No household'));
  List<T> _list<T>(StreamProvider<List<T>> p) => ref.read(p).value ?? <T>[];

  void _put(String col, Record r) => _repo.save(_hid, col, r);
  void _del(String col, String id) => _repo.delete(_hid, col, id);

  void _deletePhoto(String? path) {
    if (path == null) return;
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
  }

  // Pets
  void savePet(Pet p) => _put(Col.pets, p);

  void deletePet(Pet p) {
    bool mine(String petId) => petId == p.id;
    _repo.deleteAll(_hid, {
      Col.meals: _list(mealsProvider).where((m) => mine(m.petId)).map((m) => m.id),
      Col.stationFeedings: _list(stationFeedingsProvider).where((f) => f.stationId == bowlIdFor(p.id)).map((f) => f.id),
      Col.stations: _list(stationsProvider).where((s) => s.id == bowlIdFor(p.id)).map((s) => s.id),
      Col.health: _list(healthProvider).where((m) => mine(m.petId)).map((m) => m.id),
      Col.presence: _list(presenceProvider).where((m) => mine(m.petId)).map((m) => m.id),
      Col.stationVisits: _list(stationVisitsProvider).where((m) => m.petId == p.id).map((m) => m.id),
      Col.meds: _list(medsProvider).where((m) => mine(m.petId)).map((m) => m.id),
      Col.walks: _list(walksProvider).where((m) => mine(m.petId)).map((m) => m.id),
      Col.reminders: _list(remindersProvider).where((m) => m.petId == p.id).map((m) => m.id),
      Col.pets: [p.id],
    });
    _deletePhoto(p.photoPath);
  }

  // Family
  void addMember(String name) {
    final m = Member(name: name);
    _put(Col.members, m);
    if (ref.read(currentMemberIdProvider) == null) ref.read(currentMemberIdProvider.notifier).set(m.id);
  }

  void renameMember(Member m, String name) => _put(Col.members, Member(id: m.id, name: name, chores: m.chores));

  /// Moves someone into or out of Settings → Chores.
  void setMemberChores(Member m, bool on) => _put(Col.members, Member(id: m.id, name: m.name, chores: on));

  void deleteMember(Member m) {
    _del(Col.members, m.id);
    if (ref.read(currentMemberIdProvider) == m.id) ref.read(currentMemberIdProvider.notifier).set(null);
  }

  // Foods
  String _resolveFood(Serving s) {
    final foods = _list(foodsProvider);
    Food? existing;
    if (s.selectedFoodId != null) {
      existing = foods.where((f) => f.id == s.selectedFoodId).firstOrNull;
    } else {
      existing =
          (s.barcode == null ? null : foods.where((f) => f.barcode == s.barcode).firstOrNull) ??
          foods
              .where(
                (f) =>
                    f.name.toLowerCase() == s.foodName.toLowerCase() &&
                    f.brand.toLowerCase() == s.brand.toLowerCase() &&
                    f.flavor.toLowerCase() == s.flavor.toLowerCase(),
              )
              .firstOrNull;
    }
    if (existing == null) {
      final f = Food(name: s.foodName, brand: s.brand, flavor: s.flavor, size: s.size, barcode: s.barcode);
      _put(Col.foods, f);
      return f.id;
    }
    // Fill in details the saved food is missing, such as a barcode scanned later.
    final updated = Food(
      id: existing.id,
      name: existing.name,
      brand: existing.brand.isEmpty ? s.brand : existing.brand,
      flavor: existing.flavor.isEmpty ? s.flavor : existing.flavor,
      size: existing.size.isEmpty ? s.size : existing.size,
      barcode: existing.barcode ?? s.barcode,
    );
    if (updated.brand != existing.brand || updated.flavor != existing.flavor || updated.size != existing.size || updated.barcode != existing.barcode) {
      _put(Col.foods, updated);
    }
    return existing.id;
  }

  // Feeding. Every bowl works the same: a pet's own bowl (id bowl-<petId>) or a shared
  // feeding station. Food put down together shares a feedingId, and the pets ticked as
  // eating are station visits with that id and the same time.

  /// Turns meals logged the old way (by the original app, or before this version) into
  /// bowl records. Safe to run again: it only adds what's missing.
  void convertOldMeals() {
    final meals = _list(mealsProvider);
    if (meals.isEmpty) return;
    final fills = _list(stationFeedingsProvider);
    final have = {for (final f in fills) f.id, for (final v in _list(stationVisitsProvider)) v.id};
    final (newFills, newVisits) = convertMeals(meals, have, {for (final f in fills) f.feedingId});
    for (final f in newFills) {
      _put(Col.stationFeedings, f);
    }
    for (final v in newVisits) {
      _put(Col.stationVisits, v);
    }
  }

  /// Outdoor pets have to be here to eat: log the arrival a few minutes before the
  /// feeding, unless the pet was already marked as arriving in the two hours before.
  PresenceEvent? _autoArrive(String petId, int feedTime, String? memberId) {
    final lead = ref.read(arrivalLeadMinutesProvider);
    final pet = _list(petsProvider).where((p) => p.id == petId).firstOrNull;
    if (lead <= 0 || pet == null || !pet.outdoor) return null;
    if (alreadyHere(_list(presenceProvider).where((e) => e.petId == petId), feedTime)) return null;
    final e = PresenceEvent(petId: petId, arrived: true, memberId: memberId, timestamp: feedTime - lead * 60000);
    _put(Col.presence, e);
    return e;
  }

  /// The food in a bowl at [before], oldest first (water is separate). Empty once
  /// picked up.
  List<StationFeeding> lastFill(String stationId, int before) =>
      stationBowls(_list(stationFeedingsProvider), stationId, before).entries.where((e) => e.key != FoodType.water).expand((e) => e.value).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  /// The bowl a pet was last fed or seen at, to choose it again by default.
  String lastBowlFor(String petId) {
    final ids = {for (final s in allBowls(_list(petsProvider), _list(stationsProvider))) s.id};
    final visits = _list(stationVisitsProvider).where((v) => v.petId == petId && ids.contains(v.stationId)).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return visits.firstOrNull?.stationId ?? bowlIdFor(petId);
  }

  /// The food for Dry or Wet tapped without picking one: the pet's usual food at its own
  /// bowl, the last one served at a shared station, else the unspecified one.
  String? _foodFor(String stationId, FoodType t) {
    final generic = genericFoodFor(t);
    final shared = _list(stationsProvider).any((s) => s.id == stationId);
    final owner = _list(petsProvider).where((p) => p.id == petOfBowl(stationId)).firstOrNull;
    if (!shared && owner != null && generic != null) return owner.usualFoodFor(t) ?? generic;
    final fills = _list(stationFeedingsProvider).where((f) => f.foodId != null && f.foodType == t.key).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return fills.where((f) => f.stationId == stationId).firstOrNull?.foodId ?? generic ?? fills.firstOrNull?.foodId;
  }

  /// Food put down (or topped off) at a bowl, with the pets who ate. Uses the food last
  /// served there, or anywhere, of each type. [lastEaten] is how much was eaten of the
  /// food it replaces, by type. Returns what was saved, so it can be undone.
  (List<StationFeeding>, List<StationVisit>, List<PresenceEvent>) putDown(
    String stationId,
    List<FoodType> types, {
    bool topOff = false,
    Set<String> eaters = const {},
    int? at,
    bool dryHasMeds = false,
    Map<FoodType, int> lastEaten = const {},
    Map<FoodType, String> foodIds = const {},
  }) {
    final time = at ?? nowMs();
    final me = ref.read(currentMemberIdProvider);
    final before = stationBowls(_list(stationFeedingsProvider), stationId, time);
    lastEaten.forEach((type, q) {
      final old = before[type]?.first;
      if (old != null && q != notChecked) _put(Col.stationFeedings, old.withQuarters(q));
    });
    final feedingId = newId();
    final saved = [
      for (final t in types)
        StationFeeding(
          stationId: stationId,
          feedingId: feedingId,
          foodId: foodIds[t] ?? _foodFor(stationId, t),
          foodType: t.key,
          topOff: topOff,
          memberId: me,
          timestamp: time,
          hasMeds: dryHasMeds && t == FoodType.dry,
        ),
    ];
    for (final f in saved) {
      _put(Col.stationFeedings, f);
    }
    final visits = [for (final id in eaters) StationVisit(stationId: stationId, feedingId: feedingId, petId: id, memberId: me, timestamp: time)];
    for (final v in visits) {
      _put(Col.stationVisits, v);
    }
    final arrivals = [for (final id in eaters) ?_autoArrive(id, time, me)];
    return (saved, visits, arrivals);
  }

  /// The full form: chosen foods, portions, photos, how much of the last food was
  /// eaten, and meds given with the feeding (for [medsPetId]).
  void fillStation({
    required String stationId,
    required Map<String, int> lastFillResults,
    required List<Serving> servings,
    required String? memberId,
    required String notes,
    required int timestamp,
    Set<String> eaters = const {},
    Map<String, bool> liked = const {},
    List<MedDose> meds = const [],
  }) {
    final fills = _list(stationFeedingsProvider);
    lastFillResults.forEach((id, q) {
      final f = fills.where((f) => f.id == id).firstOrNull;
      if (f != null) _put(Col.stationFeedings, f.withQuarters(q));
    });
    final feedingId = newId();
    for (final s in servings) {
      _put(
        Col.stationFeedings,
        StationFeeding(
          stationId: stationId,
          feedingId: feedingId,
          foodId: _resolveFood(s),
          foodType: s.type.key,
          quartersEaten: s.quarters,
          portion: s.portion,
          topOff: s.topOff,
          photoPath: s.photoPath,
          memberId: memberId,
          notes: notes,
          timestamp: timestamp,
          hasMeds: s.hasMeds,
        ),
      );
    }
    for (final id in eaters) {
      _put(
        Col.stationVisits,
        StationVisit(stationId: stationId, feedingId: feedingId, petId: id, liked: liked[id] ?? false, memberId: memberId, timestamp: timestamp),
      );
      _autoArrive(id, timestamp, memberId);
    }
    for (final d in meds) {
      _put(
        Col.meds,
        MedDose(
          petId: d.petId,
          name: d.name,
          dose: d.dose,
          method: d.method,
          outcome: d.outcome,
          feedingId: feedingId,
          memberId: memberId,
          notes: d.notes,
          timestamp: timestamp,
        ),
      );
    }
  }

  /// The bowls at [stationId] were picked up at [time]: all of them, or only [only].
  /// [eaten] is how much of each food type was eaten.
  List<StationFeeding> pickUp(String stationId, {int? time, Map<FoodType, int> eaten = const {}, Set<FoodType>? only}) {
    final me = ref.read(currentMemberIdProvider);
    final at = time ?? nowMs();
    final bowls = stationBowls(_list(stationFeedingsProvider), stationId, at);
    if (bowls.isEmpty) return const [];
    final types = only == null ? bowls.keys.toSet() : bowls.keys.toSet().intersection(only);
    for (final t in types) {
      final q = eaten[t];
      // How much was eaten goes on the fresh serving; top-offs just close with it.
      if (q != null && q != notChecked) _put(Col.stationFeedings, bowls[t]!.first.withQuarters(q));
    }
    final all = types.length == bowls.length;
    final saved = [
      if (all)
        StationFeeding(stationId: stationId, feedingId: newId(), foodType: StationFeeding.cleared, memberId: me, timestamp: at)
      else
        for (final t in types) StationFeeding(stationId: stationId, feedingId: newId(), foodType: StationFeeding.cleared, clears: t.key, memberId: me, timestamp: at),
    ];
    for (final f in saved) {
      _put(Col.stationFeedings, f);
    }
    return saved;
  }

  /// One tap on Wet, Dry or Water: the old bowl of that kind is picked up 5 seconds
  /// earlier (how much was left not tracked), then the fresh one goes down, with the
  /// pet's usual food if one is set, else "not recorded". Topped off leaves the old one.
  /// [ignore] is entries just deleted that the list may still show.
  QuickFill quickFill(String bowl, FoodType type, {String? petId, bool topOff = false, int? at, String? foodId, String notes = '', Set<String> ignore = const {}}) {
    final time = at ?? nowMs();
    final me = ref.read(currentMemberIdProvider);
    final fills = _list(stationFeedingsProvider).where((f) => !ignore.contains(f.id));
    final old = topOff ? null : stationBowls(fills, bowl, time)[type]?.first;
    final marker = old == null
        ? null
        : StationFeeding(stationId: bowl, feedingId: newId(), foodType: StationFeeding.cleared, clears: type.key, memberId: me, timestamp: time - 5000);
    if (marker != null) _put(Col.stationFeedings, marker);
    // Who ate: the pet it was tapped for, or the owner of a pet's own bowl.
    final owner = petId ?? (_list(stationsProvider).any((s) => s.id == bowl) ? null : petOfBowl(bowl));
    final usual = _list(petsProvider).where((p) => p.id == owner).firstOrNull?.usualFoodFor(type);
    final fill = StationFeeding(
      stationId: bowl,
      feedingId: newId(),
      foodId: type == FoodType.water ? null : (foodId ?? usual ?? genericFoodFor(type)),
      foodType: type.key,
      topOff: topOff,
      memberId: me,
      notes: notes,
      timestamp: time,
    );
    _put(Col.stationFeedings, fill);
    final visit = owner == null || type == FoodType.water
        ? null
        : StationVisit(stationId: bowl, feedingId: fill.feedingId, petId: owner, memberId: me, timestamp: time);
    if (visit != null) _put(Col.stationVisits, visit);
    final arrival = visit == null ? null : _autoArrive(owner!, time, me);
    return QuickFill(fill, marker: marker, old: old, visit: visit, arrival: arrival);
  }

  /// Takes back a quick fill: the fresh food, the pick-up before it, and who ate.
  void undoQuickFill(QuickFill q) => _repo.deleteAll(_hid, {
    Col.stationFeedings: [q.fill.id, ?q.marker?.id],
    Col.stationVisits: [?q.visit?.id],
    Col.presence: [?q.arrival?.id],
  });

  /// Pets (and other animals) seen at a bowl between feedings. Outdoor pets are marked
  /// as arrived if they weren't already.
  List<StationVisit> stationSeen(String stationId, {Set<String> petIds = const {}, Set<Visitor> others = const {}, int? at}) {
    final time = at ?? nowMs();
    final me = ref.read(currentMemberIdProvider);
    final visits = [
      for (final id in petIds) StationVisit(stationId: stationId, petId: id, memberId: me, timestamp: time),
      for (final v in others) StationVisit(stationId: stationId, visitor: v.key, memberId: me, timestamp: time),
    ];
    logStationVisits(stationId, visits);
    for (final id in petIds) {
      _autoArrive(id, time, me);
    }
    return visits;
  }

  /// Records who ate at a bowl, linked to the newest food put down there.
  void logStationVisits(String stationId, List<StationVisit> visits) {
    for (final v in visits) {
      final fill = lastFill(stationId, v.timestamp).lastOrNull?.feedingId;
      _put(
        Col.stationVisits,
        StationVisit(
          id: v.id,
          stationId: stationId,
          feedingId: fill,
          visitor: v.visitor,
          petId: v.petId,
          liked: v.liked,
          memberId: v.memberId,
          notes: v.notes,
          timestamp: v.timestamp,
        ),
      );
    }
  }

  bool _sameFeeding(String? a, String b) => a == b || 'm-$a' == b;

  /// Removes a whole feeding: its servings, who was ticked as eating it, and meds given with it.
  void deleteFeeding(StationFeeding f) {
    final old = _list(mealsProvider).where((m) => _sameFeeding(m.feedingId ?? m.id, f.feedingId)).map((m) => m.id);
    _repo.deleteAll(_hid, {
      Col.stationFeedings: _list(stationFeedingsProvider).where((x) => x.stationId == f.stationId && x.feedingId == f.feedingId).map((x) => x.id),
      Col.stationVisits: _list(stationVisitsProvider).where((v) => v.stationId == f.stationId && v.feedingId == f.feedingId && v.timestamp == f.timestamp).map((v) => v.id),
      Col.meds: _list(medsProvider).where((d) => d.feedingId != null && _sameFeeding(d.feedingId, f.feedingId)).map((d) => d.id),
      // Old-style meals it came from, so it isn't converted again.
      Col.meals: old,
    });
  }

  /// Puts back what a quick action saved, by removing it.
  void undo(String col, Iterable<String> ids) => _repo.deleteAll(_hid, {col: ids});

  /// Changes the time, pet or notes of an entry. A feeding moves together: all its
  /// servings, the pets ticked as eating it, and meds given with it. For a serving,
  /// [quartersEaten] and [hasMeds] change too.
  void editEntry(String col, Record r, {int? time, String? petId, String? notes, int? quartersEaten, bool? hasMeds, String? foodId, String? name, int? minutes}) {
    Json change(Record x) {
      final m = x.toMap();
      if (time != null && m.containsKey('timestamp')) m['timestamp'] = time;
      if (petId != null && m.containsKey('petId')) m['petId'] = petId;
      return m;
    }

    final map = change(r);
    if (notes != null && map.containsKey('notes')) map['notes'] = notes;
    if (col == Col.stationFeedings) {
      if (quartersEaten != null) map['quartersEaten'] = quartersEaten;
      if (hasMeds != null) map['hasMeds'] = hasMeds;
      if (foodId != null) map['foodId'] = foodId;
    }
    if (col == Col.meds && name != null && name.isNotEmpty) map['name'] = name;
    if (col == Col.walks && minutes != null) map['minutes'] = minutes;
    _repo.saveMap(_hid, col, r.id, map);
    if (col != Col.stationFeedings || time == null || r is! StationFeeding || r.isCleared) return;
    for (final f in _list(stationFeedingsProvider).where((f) => f.stationId == r.stationId && f.feedingId == r.feedingId && f.id != r.id)) {
      _repo.saveMap(_hid, Col.stationFeedings, f.id, change(f));
    }
    for (final v in _list(stationVisitsProvider).where((v) => v.stationId == r.stationId && v.feedingId == r.feedingId && v.timestamp == r.timestamp)) {
      _repo.saveMap(_hid, Col.stationVisits, v.id, change(v));
    }
    for (final d in _list(medsProvider).where((d) => d.feedingId != null && _sameFeeding(d.feedingId, r.feedingId))) {
      _repo.saveMap(_hid, Col.meds, d.id, change(d));
    }
  }

  void saveFood(Food f) => _put(Col.foods, f);

  /// Removes a food from the list. Feedings that used it stay, without its name.
  void deleteFood(Food f) => _del(Col.foods, f.id);

  // Health, meds, arrivals
  void logHealth(List<HealthEvent> events, List<MedDose> meds) {
    for (final e in events) {
      _put(Col.health, e);
    }
    for (final d in meds) {
      _put(Col.meds, d);
    }
  }

  void deleteHealth(HealthEvent e) {
    _del(Col.health, e.id);
    _deletePhoto(e.photoPath);
  }

  void deleteMed(MedDose d) => _del(Col.meds, d.id);
  void logWalk(Walk w) => _put(Col.walks, w);
  void deleteWalk(Walk w) => _del(Col.walks, w.id);
  void logPresence(PresenceEvent e) => _put(Col.presence, e);
  void deletePresence(PresenceEvent e) => _del(Col.presence, e.id);

  // Feeding stations
  void saveStation(Station s) => _put(Col.stations, s);

  /// Removes a station. A pet's shared bowl keeps its history: it goes back to being
  /// that pet's own bowl.
  void deleteStation(Station s) {
    if (petOfBowl(s.id) != null) {
      _del(Col.stations, s.id);
      return;
    }
    _repo.deleteAll(_hid, {
      Col.stationVisits: _list(stationVisitsProvider).where((v) => v.stationId == s.id).map((v) => v.id),
      Col.stationFeedings: _list(stationFeedingsProvider).where((v) => v.stationId == s.id).map((v) => v.id),
      Col.stations: [s.id],
    });
  }

  void deleteStationVisit(StationVisit v) => _del(Col.stationVisits, v.id);

  void deleteStationFeeding(StationFeeding f) {
    _del(Col.stationFeedings, f.id);
    _deletePhoto(f.photoPath);
  }

  // Reminders
  void saveReminder(Reminder r) => _put(Col.reminders, r);

  /// Marks the occurrence at [at] done, or not done again.
  void setReminderDone(Reminder r, int at, bool done) {
    final t = done ? (r.doneThrough > at ? r.doneThrough : at) : (r.doneThrough < at - 1 ? r.doneThrough : at - 1);
    _put(Col.reminders, r.withDoneThrough(t));
  }

  void deleteReminder(Reminder r) => _del(Col.reminders, r.id);

  // Chores
  void saveChore(Chore c) => _put(Col.chores, c);

  void deleteChore(Chore c) {
    _repo.deleteAll(_hid, {
      Col.choreMarks: _list(choreMarksProvider).where((m) => m.choreId == c.id).map((m) => m.id),
      Col.chores: [c.id],
    });
  }

  /// Checks off a chore by hand for [day], credited to [memberId], or excuses it.
  ChoreMark markChore(Chore c, DateTime day, {String mark = ChoreMark.done, String? memberId, int? at}) {
    clearChoreMarks(c, day, alsoCheck: false);
    final m = ChoreMark(choreId: c.id, day: dayKey(day), mark: mark, memberId: memberId, timestamp: at);
    _put(Col.choreMarks, m);
    return m;
  }

  /// Takes back a "Done" or "Excused" for that day ([alsoCheck]: and its check too).
  void clearChoreMarks(Chore c, DateTime day, {bool alsoCheck = true}) {
    final key = dayKey(day);
    _repo.deleteAll(_hid, {
      Col.choreMarks: _list(
        choreMarksProvider,
      ).where((m) => m.choreId == c.id && m.day == key && (alsoCheck || m.mark != ChoreMark.validated)).map((m) => m.id),
    });
  }

  /// Someone checked the job was done: its points count now, on the day it was done.
  void validateChore(Chore c, DateTime day, String memberId) {
    unvalidateChore(c, day);
    _put(Col.choreMarks, ChoreMark(choreId: c.id, day: dayKey(day), mark: ChoreMark.validated, memberId: memberId));
  }

  void unvalidateChore(Chore c, DateTime day) {
    final key = dayKey(day);
    _repo.deleteAll(_hid, {
      Col.choreMarks: _list(choreMarksProvider).where((m) => m.choreId == c.id && m.day == key && m.mark == ChoreMark.validated).map((m) => m.id),
    });
  }
}

/// What one tap on Wet, Dry or Water saved.
class QuickFill {
  final StationFeeding fill;
  final StationFeeding? marker, old;
  final StationVisit? visit;
  final PresenceEvent? arrival;
  const QuickFill(this.fill, {this.marker, this.old, this.visit, this.arrival});
}
