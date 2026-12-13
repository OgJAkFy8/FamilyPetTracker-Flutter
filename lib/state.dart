// App state: who is signed in, which household this phone uses, who is holding the
// phone, and live lists of every kind of record in the household.

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
final leftoverAfterProvider = _intPref('leftoverAfter', 60);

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

StreamProvider<List<T>> _collection<T>(String col, FromDoc<T> from) => StreamProvider<List<T>>((ref) {
  final hid = ref.watch(householdIdProvider);
  final user = ref.watch(authProvider).value;
  if (hid == null || user == null) return Stream.value(<T>[]);
  return ref.watch(repoProvider).watch(hid, col, from);
});

final petsProvider = _collection(Col.pets, Pet.fromDoc);
final membersProvider = _collection(Col.members, Member.fromDoc);
final foodsProvider = _collection(Col.foods, Food.fromDoc);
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

/// This phone uses the kid-friendly look (when Chores is on).
final kidLookProvider = _boolPref('kidLook', false);

/// Chores is on once the head of household has moved someone into Settings → Chores.
final choresOnProvider = Provider<bool>((ref) => (ref.watch(membersProvider).value ?? const <Member>[]).any((m) => m.chores));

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
    meals: l(mealsProvider),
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
  final bool liked, topOff;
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

  /// Saves how much of the last meal was eaten, and what was served now, all at [timestamp].
  /// Returns the arrival logged for an outdoor pet, if one was.
  PresenceEvent? logFeeding({
    required String petId,
    required Map<String, (int, bool)> lastMealResults,
    required List<Serving> servings,
    required String? memberId,
    required String notes,
    required int timestamp,
    List<MedDose> meds = const [],
    Set<String> stationIds = const {},
  }) {
    final meals = _list(mealsProvider);
    lastMealResults.forEach((id, r) {
      final m = meals.where((m) => m.id == id).firstOrNull;
      // Checking the last bowl while feeding means it was picked up then, if not before.
      if (m != null) _put(Col.meals, m.withResult(r.$1, r.$2, pickedUpAt: m.pickedUpAt ?? timestamp));
    });
    final feedingId = newId();
    for (final d in meds) {
      _put(
        Col.meds,
        MedDose(
          petId: petId,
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
    final saved = [
      for (final s in servings)
        Meal(
          petId: petId,
          foodId: _resolveFood(s),
          quartersEaten: s.quarters,
          portion: s.portion,
          topOff: s.topOff,
          liked: s.liked,
          photoPath: s.photoPath,
          memberId: memberId,
          notes: notes,
          timestamp: timestamp,
          foodType: s.type.key,
          feedingId: feedingId,
        ),
    ];
    for (final m in saved) {
      _put(Col.meals, m);
    }
    _feedAtStations(saved, stationIds);
    return saved.isEmpty ? null : _autoArrive(petId, timestamp, memberId);
  }

  /// Feeding a pet at stations puts that food in each station's bowl, and records the
  /// pet eating there. All of it shares the feeding's id, so it moves and goes with it.
  void _feedAtStations(List<Meal> meals, Set<String> stationIds) {
    if (meals.isEmpty) return;
    final first = meals.first;
    for (final stationId in stationIds) {
      for (final m in meals) {
        _put(
          Col.stationFeedings,
          StationFeeding(
            stationId: stationId,
            feedingId: first.feedingId!,
            foodId: m.foodId,
            foodType: m.foodType,
            memberId: m.memberId,
            notes: m.topOff ? 'Topped off' : '',
            timestamp: m.timestamp,
          ),
        );
      }
      _put(
        Col.stationVisits,
        StationVisit(stationId: stationId, feedingId: first.feedingId, petId: first.petId, memberId: first.memberId, timestamp: first.timestamp),
      );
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

  /// One tap: serve [types] (or top off the dry), using the food last served of each type.
  /// Returns what was saved, and the arrival logged for an outdoor pet, if one was.
  (List<Meal>, PresenceEvent?) quickFeed(
    String petId,
    List<FoodType> types, {
    bool topOff = false,
    Map<FoodType, String> foodIds = const {},
    Set<String> stationIds = const {},
    int? at,
    bool dryHasMeds = false,
  }) {
    final meals = _list(mealsProvider).where((m) => m.petId == petId && m.foodId != null).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final feedingId = newId();
    final time = at ?? nowMs();
    final me = ref.read(currentMemberIdProvider);
    final saved = [
      for (final t in types)
        Meal(
          petId: petId,
          foodId: foodIds[t] ?? meals.where((m) => m.foodType == t.key).firstOrNull?.foodId,
          foodType: t.key,
          topOff: topOff,
          memberId: me,
          timestamp: time,
          feedingId: feedingId,
          hasMeds: dryHasMeds && t == FoodType.dry,
        ),
    ];
    for (final m in saved) {
      _put(Col.meals, m);
    }
    _feedAtStations(saved, stationIds);
    return (saved, _autoArrive(petId, time, me));
  }

  /// Picks up a pet's bowls at [at]: [eaten] is how much of each was eaten, by food
  /// type. A station bowl filled by the same feeding is picked up too.
  void pickUp(String petId, int at, Map<FoodType, int> eaten, {Set<FoodType>? only}) {
    final bowls = bowlsDown(_list(mealsProvider).where((m) => m.petId == petId), at)..removeWhere((t, _) => only != null && !only.contains(t));
    final feedings = <String>{};
    bowls.forEach((type, bowl) {
      for (final (i, m) in bowl.indexed) {
        // How much was eaten goes on the first serving; top-offs just close.
        final q = i == 0 ? (eaten[type] ?? m.quartersEaten) : m.quartersEaten;
        _put(Col.meals, m.withResult(q, m.liked, pickedUpAt: at));
        if (m.feedingId != null) feedings.add(m.feedingId!);
      }
    });
    final me = ref.read(currentMemberIdProvider);
    for (final s in _list(stationsProvider)) {
      final fill = lastFill(s.id, at);
      if (only != null || fill.isEmpty || !fill.every((f) => feedings.contains(f.feedingId))) continue;
      for (final f in fill.where((f) => !f.topOff)) {
        final q = eaten[FoodType.from(f.foodType)];
        if (q != null) _put(Col.stationFeedings, f.withQuarters(q));
      }
      _put(Col.stationFeedings, StationFeeding(stationId: s.id, feedingId: newId(), foodType: StationFeeding.cleared, memberId: me, timestamp: at));
    }
  }

  /// The stations this pet was fed at last time, to check them again by default.
  Set<String> lastFeedingStations(String petId) {
    final fed = {for (final m in _list(mealsProvider).where((m) => m.petId == petId && m.feedingId != null)) m.feedingId!: m.timestamp};
    final visits = _list(stationVisitsProvider).where((v) => v.petId == petId && fed.containsKey(v.feedingId)).toList();
    if (visits.isEmpty) return {};
    final newest = visits.map((v) => fed[v.feedingId]!).reduce((a, b) => a > b ? a : b);
    final lastMeal = fed.values.reduce((a, b) => a > b ? a : b);
    // Only if the newest feeding was at a station: a feeding with none checked means none.
    if (newest != lastMeal) return {};
    final stations = {for (final s in _list(stationsProvider)) s.id};
    return {for (final v in visits.where((v) => fed[v.feedingId] == newest)) v.stationId}.intersection(stations);
  }

  /// Removes a whole feeding: its servings, meds, and what it put in station bowls.
  void deleteFeeding(String feedingId, String petId) {
    _repo.deleteAll(_hid, {
      Col.meals: _list(mealsProvider).where((m) => m.feedingId == feedingId).map((m) => m.id),
      Col.meds: _list(medsProvider).where((d) => d.feedingId == feedingId).map((d) => d.id),
      Col.stationFeedings: _list(stationFeedingsProvider).where((f) => f.feedingId == feedingId).map((f) => f.id),
      Col.stationVisits: _list(stationVisitsProvider).where((v) => v.feedingId == feedingId && v.petId == petId).map((v) => v.id),
    });
  }

  /// Puts back the meals from [quickFeed] or anything else, by removing them.
  void undo(String col, Iterable<String> ids) => _repo.deleteAll(_hid, {col: ids});

  /// Changes the time, pet or notes of an entry. A feeding moves together: all its
  /// servings and any meds given in it.
  /// For a meal, [pickedUpAt] and [quartersEaten] change too (pass [clearPickedUp] to put
  /// the bowl back down).
  void editEntry(
    String col,
    Record r, {
    int? time,
    String? petId,
    String? notes,
    int? pickedUpAt,
    bool clearPickedUp = false,
    int? quartersEaten,
    bool? hasMeds,
  }) {
    Json change(Record x) {
      final m = x.toMap();
      if (time != null && m.containsKey('timestamp')) m['timestamp'] = time;
      if (petId != null && m.containsKey('petId')) m['petId'] = petId;
      return m;
    }

    final map = change(r);
    if (notes != null && map.containsKey('notes')) map['notes'] = notes;
    if (col == Col.meals) {
      if (clearPickedUp) {
        map['pickedUpAt'] = null;
      } else if (pickedUpAt != null) {
        map['pickedUpAt'] = pickedUpAt;
      }
      if (quartersEaten != null) map['quartersEaten'] = quartersEaten;
      if (hasMeds != null) map['hasMeds'] = hasMeds;
    }
    _repo.saveMap(_hid, col, r.id, map);
    final feedingId = r.toMap()['feedingId'] as String?;
    final moves = col == Col.meals || col == Col.meds || col == Col.stationFeedings;
    if (feedingId != null && moves && (time != null || petId != null)) {
      for (final m in _list(mealsProvider).where((m) => m.feedingId == feedingId && m.id != r.id)) {
        final c = change(m);
        // A bowl picked up at the same time moves with the rest of the meal.
        if (col == Col.meals && pickedUpAt != null && m.pickedUpAt != null && m.pickedUpAt == r.toMap()['pickedUpAt']) {
          c['pickedUpAt'] = pickedUpAt;
        }
        _repo.saveMap(_hid, Col.meals, m.id, c);
      }
      for (final d in _list(medsProvider).where((d) => d.feedingId == feedingId && d.id != r.id)) {
        _repo.saveMap(_hid, Col.meds, d.id, change(d));
      }
      final petBefore = r.toMap()['petId'];
      for (final f in _list(stationFeedingsProvider).where((f) => f.feedingId == feedingId && f.id != r.id)) {
        _repo.saveMap(_hid, Col.stationFeedings, f.id, change(f));
      }
      for (final v in _list(stationVisitsProvider).where((v) => petBefore != null && v.feedingId == feedingId && v.petId == petBefore)) {
        _repo.saveMap(_hid, Col.stationVisits, v.id, change(v));
      }
    }
  }

  void saveFood(Food f) => _put(Col.foods, f);

  void deleteMeal(Meal m) {
    _del(Col.meals, m.id);
    _deletePhoto(m.photoPath);
  }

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

  void deleteStation(Station s) {
    _repo.deleteAll(_hid, {
      Col.stationVisits: _list(stationVisitsProvider).where((v) => v.stationId == s.id).map((v) => v.id),
      Col.stationFeedings: _list(stationFeedingsProvider).where((v) => v.stationId == s.id).map((v) => v.id),
      Col.stations: [s.id],
    });
  }

  /// The servings in the bowl at [before]: the newest fill at or before that time.
  /// Everything in a station's bowls at [before], oldest first. Empty once picked up.
  List<StationFeeding> lastFill(String stationId, int before) =>
      stationBowls(_list(stationFeedingsProvider), stationId, before).values.expand((b) => b).toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  /// All the bowls at these stations were picked up: the next fill starts from empty.
  /// [eaten] is how much of each food type was eaten. A pet's meal that filled the
  /// bowl is marked picked up too.
  List<StationFeeding> clearStations(Iterable<String> stationIds, {int? time, Map<FoodType, int> eaten = const {}}) {
    final me = ref.read(currentMemberIdProvider);
    final at = time ?? nowMs();
    final meals = _list(mealsProvider);
    final ids = stationIds.toList();
    for (final id in ids) {
      stationBowls(_list(stationFeedingsProvider), id, at).forEach((type, bowl) {
        final q = eaten[type];
        // How much was eaten goes on the fresh serving; top-offs just close with it.
        if (q != null) _put(Col.stationFeedings, bowl.first.withQuarters(q));
        final feedings = {for (final f in bowl) f.feedingId};
        for (final m in meals.where((m) => feedings.contains(m.feedingId) && m.foodType == type.key && m.pickedUpAt == null)) {
          _put(Col.meals, m.withResult(q ?? m.quartersEaten, m.liked, pickedUpAt: at));
        }
      });
    }
    final saved = [
      for (final id in ids) StationFeeding(stationId: id, feedingId: newId(), foodType: StationFeeding.cleared, memberId: me, timestamp: at),
    ];
    for (final f in saved) {
      _put(Col.stationFeedings, f);
    }
    return saved;
  }

  /// Food put down (or topped off) at a station, with the pets seen there then. Uses the
  /// food last served at that station, or anywhere, of each type.
  (List<StationFeeding>, List<StationVisit>, List<PresenceEvent>) stationPutDown(
    String stationId,
    List<FoodType> types, {
    bool topOff = false,
    Set<String> seenPetIds = const {},
    int? at,
  }) {
    final time = at ?? nowMs();
    final me = ref.read(currentMemberIdProvider);
    final fills = _list(stationFeedingsProvider).where((f) => f.foodId != null).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final meals = _list(mealsProvider).where((m) => m.foodId != null).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    String? foodFor(FoodType t) =>
        fills.where((f) => f.stationId == stationId && f.foodType == t.key).firstOrNull?.foodId ??
        fills.where((f) => f.foodType == t.key).firstOrNull?.foodId ??
        meals.where((m) => m.foodType == t.key).firstOrNull?.foodId;
    final feedingId = newId();
    final saved = [
      for (final t in types)
        StationFeeding(stationId: stationId, feedingId: feedingId, foodId: foodFor(t), foodType: t.key, topOff: topOff, memberId: me, timestamp: time),
    ];
    for (final f in saved) {
      _put(Col.stationFeedings, f);
    }
    final visits = [
      for (final id in seenPetIds) StationVisit(stationId: stationId, feedingId: feedingId, petId: id, memberId: me, timestamp: time),
    ];
    for (final v in visits) {
      _put(Col.stationVisits, v);
    }
    final arrivals = [for (final id in seenPetIds) ?_autoArrive(id, time, me)];
    return (saved, visits, arrivals);
  }

  /// Pets (and other animals) seen at a station, between feedings. Outdoor pets are
  /// marked as arrived if they weren't already.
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

  void fillStation({
    required String stationId,
    required Map<String, int> lastFillResults,
    required List<Serving> servings,
    required String? memberId,
    required String notes,
    required int timestamp,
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
          photoPath: s.photoPath,
          memberId: memberId,
          notes: notes,
          timestamp: timestamp,
        ),
      );
    }
  }

  /// Records who ate at a station, linked to the fill that was in the bowl at that time.
  void logStationVisits(String stationId, List<StationVisit> visits) {
    for (final v in visits) {
      // Linked to the newest food put down there, so the station shows who came by after it.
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
