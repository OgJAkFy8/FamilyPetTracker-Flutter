// App state: who is signed in, which household this phone uses, who is holding the
// phone, and live lists of every kind of record in the household.

import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/models.dart';
import 'data/repo.dart';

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
final advancedModeProvider = NotifierProvider(
  () => _PrefNotifier<bool>('advancedMode', (p, k) => p.getBool(k) ?? false, (p, k, v) => p.setBool(k, v)),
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

  void renameMember(Member m, String name) => _put(Col.members, Member(id: m.id, name: name));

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
    if (updated.brand != existing.brand ||
        updated.flavor != existing.flavor ||
        updated.size != existing.size ||
        updated.barcode != existing.barcode) {
      _put(Col.foods, updated);
    }
    return existing.id;
  }

  /// Saves how much of the last meal was eaten, and what was served now, all at [timestamp].
  void logFeeding({
    required String petId,
    required Map<String, (int, bool)> lastMealResults,
    required List<Serving> servings,
    required String? memberId,
    required String notes,
    required int timestamp,
    List<MedDose> meds = const [],
  }) {
    final meals = _list(mealsProvider);
    lastMealResults.forEach((id, r) {
      final m = meals.where((m) => m.id == id).firstOrNull;
      if (m != null) _put(Col.meals, m.withResult(r.$1, r.$2));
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
    for (final s in servings) {
      _put(
        Col.meals,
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
      );
    }
  }

  /// One tap: serve [types] (or top off the dry), using the food last served of each type.
  /// Returns what was saved, so it can be undone.
  List<Meal> quickFeed(String petId, List<FoodType> types, {bool topOff = false, Map<FoodType, String> foodIds = const {}}) {
    final meals = _list(mealsProvider).where((m) => m.petId == petId && m.foodId != null).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final feedingId = newId();
    final time = nowMs();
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
        ),
    ];
    for (final m in saved) {
      _put(Col.meals, m);
    }
    return saved;
  }

  /// Puts back the meals from [quickFeed] or anything else, by removing them.
  void undo(String col, Iterable<String> ids) => _repo.deleteAll(_hid, {col: ids});

  /// Changes the time, pet or notes of an entry. A feeding moves together: all its
  /// servings and any meds given in it.
  void editEntry(String col, Record r, {int? time, String? petId, String? notes}) {
    Json change(Record x) {
      final m = x.toMap();
      if (time != null && m.containsKey('timestamp')) m['timestamp'] = time;
      if (petId != null && m.containsKey('petId')) m['petId'] = petId;
      return m;
    }

    final map = change(r);
    if (notes != null && map.containsKey('notes')) map['notes'] = notes;
    _repo.saveMap(_hid, col, r.id, map);
    final feedingId = r.toMap()['feedingId'] as String?;
    if (feedingId != null && (col == Col.meals || col == Col.meds) && (time != null || petId != null)) {
      for (final m in _list(mealsProvider).where((m) => m.feedingId == feedingId && m.id != r.id)) {
        _repo.saveMap(_hid, Col.meals, m.id, change(m));
      }
      for (final d in _list(medsProvider).where((d) => d.feedingId == feedingId && d.id != r.id)) {
        _repo.saveMap(_hid, Col.meds, d.id, change(d));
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
  List<StationFeeding> lastFill(String stationId, int before) {
    final fills = _list(stationFeedingsProvider).where((f) => f.stationId == stationId && f.timestamp <= before).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (fills.isEmpty) return const [];
    final id = fills.first.feedingId;
    return fills.where((f) => f.feedingId == id).toList();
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
      final fill = lastFill(stationId, v.timestamp).firstOrNull?.feedingId;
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
}
