// The records the app keeps. Field names match the Android (Kotlin) app exactly,
// so both apps can share one Firebase household.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

const _uuid = Uuid();
String newId() => _uuid.v4();
int nowMs() => DateTime.now().millisecondsSinceEpoch;

/// A serving whose bowl hasn't been checked yet.
const notChecked = -1;

typedef Json = Map<String, dynamic>;

String _s(Json d, String k, [String fallback = '']) => (d[k] as String?) ?? fallback;
String? _sn(Json d, String k) => d[k] as String?;
List<String>? _strings(Json d, String k) => (d[k] as List?)?.whereType<String>().toList();
int _i(Json d, String k, [int fallback = 0]) => (d[k] as num?)?.toInt() ?? fallback;
bool _b(Json d, String k, [bool fallback = false]) => (d[k] as bool?) ?? fallback;

abstract class Record {
  String get id;
  Json toMap();
}

class Pet implements Record {
  @override
  final String id;
  final String name, species, notes;
  final String? photoPath;
  final int createdAt;
  final bool outdoor;

  /// Shows a Walk button and walk totals, e.g. for dogs.
  final bool walks;

  /// The food logged when someone taps Dry or Wet without picking or scanning one.
  final String? usualDryFoodId, usualWetFoodId;

  /// The main buttons the head of household picked (ActionButton names), or null for
  /// the usual ones.
  final List<String>? buttons;
  Pet({
    String? id,
    required this.name,
    this.species = 'Cat',
    this.notes = '',
    this.photoPath,
    int? createdAt,
    this.outdoor = false,
    bool? walks,
    this.usualDryFoodId,
    this.usualWetFoodId,
    this.buttons,
  }) : id = id ?? newId(),
      createdAt = createdAt ?? nowMs(),
      walks = walks ?? species == 'Dog';
  factory Pet.fromDoc(String id, Json d) => Pet(
    id: id,
    name: _s(d, 'name', '?'),
    species: _s(d, 'species', 'Other'),
    notes: _s(d, 'notes'),
    photoPath: _sn(d, 'photoPath'),
    createdAt: _i(d, 'createdAt'),
    outdoor: _b(d, 'outdoor'),
    walks: d['walks'] as bool?,
    usualDryFoodId: _sn(d, 'usualDryFoodId'),
    usualWetFoodId: _sn(d, 'usualWetFoodId'),
    buttons: _strings(d, 'buttons'),
  );
  @override
  Json toMap() => {
    'name': name,
    'species': species,
    'photoPath': photoPath,
    'notes': notes,
    'createdAt': createdAt,
    'outdoor': outdoor,
    'walks': walks,
    'usualDryFoodId': usualDryFoodId,
    'usualWetFoodId': usualWetFoodId,
    'buttons': buttons,
  };

  /// The usual food of a kind, if one is set.
  String? usualFoodFor(FoodType t) => switch (t) {
    FoodType.dry => usualDryFoodId,
    FoodType.wet => usualWetFoodId,
    _ => null,
  };
  Pet copyWith({
    String? name,
    String? species,
    String? notes,
    String? photoPath,
    bool clearPhoto = false,
    bool? outdoor,
    bool? walks,
    (String?, String?)? usualFoods,
    (List<String>?,)? buttons,
  }) => Pet(
    id: id,
    name: name ?? this.name,
    species: species ?? this.species,
    notes: notes ?? this.notes,
    photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
    createdAt: createdAt,
    outdoor: outdoor ?? this.outdoor,
    walks: walks ?? this.walks,
    usualDryFoodId: usualFoods != null ? usualFoods.$1 : usualDryFoodId,
    usualWetFoodId: usualFoods != null ? usualFoods.$2 : usualWetFoodId,
    buttons: buttons != null ? buttons.$1 : this.buttons,
  );
}

class Member implements Record {
  @override
  final String id;
  final String name;

  /// Moved into Settings → Chores: gets chores and earns points. Chores only shows
  /// once someone has this on.
  final bool chores;
  Member({String? id, required this.name, this.chores = false}) : id = id ?? newId();
  factory Member.fromDoc(String id, Json d) => Member(id: id, name: _s(d, 'name', '?'), chores: _b(d, 'chores'));
  @override
  Json toMap() => {'name': name, 'chores': chores};
}

class Food implements Record {
  @override
  final String id;
  final String name, brand, flavor, size;
  final String? barcode;
  Food({String? id, required this.name, this.brand = '', this.flavor = '', this.size = '', this.barcode}) : id = id ?? newId();
  factory Food.fromDoc(String id, Json d) =>
      Food(id: id, name: _s(d, 'name', '?'), brand: _s(d, 'brand'), flavor: _s(d, 'flavor'), size: _s(d, 'size'), barcode: _sn(d, 'barcode'));
  @override
  Json toMap() => {'name': name, 'brand': brand, 'flavor': flavor, 'size': size, 'barcode': barcode};

  /// "Friskies Pate · Salmon · 5.5 oz".
  String get description => [name, if (flavor.isNotEmpty) flavor, if (size.isNotEmpty) size].join(' · ');
}

/// Built in, for food put down without picking or scanning one: "Fed wet, brand not
/// recorded". Not stored, can't be edited or deleted, and left out of likes and trends.
const genericWetFoodId = 'generic-wet', genericDryFoodId = 'generic-dry';
final genericFoods = [Food(id: genericWetFoodId, name: 'Wet (unspecified)'), Food(id: genericDryFoodId, name: 'Dry (unspecified)')];
bool isGenericFood(String? id) => id == genericWetFoodId || id == genericDryFoodId;
String? genericFoodFor(FoodType t) => switch (t) {
  FoodType.wet => genericWetFoodId,
  FoodType.dry => genericDryFoodId,
  _ => null,
};

/// Water is a faucet; the blue drop is gone (pee is a yellow drop).
const waterEmoji = '🚰';

enum FoodType {
  dry('DRY', 'Dry'),
  wet('WET', 'Wet'),
  treat('TREAT', 'Treat'),

  /// A water bowl: put down, topped off and picked up like food, but not a meal.
  water('WATER', 'Water');

  const FoodType(this.key, this.label);
  final String key, label;
  static FoodType from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => dry);
}

/// The headline for a feeding, the same everywhere: "Fed wet and dry", "Fed dry",
/// "Topped off dry". Which food it was is a detail.
String fedLabel(Iterable<String> foodTypes, {bool topOff = false}) {
  final types = foodTypes.map((k) => FoodType.from(k)).toSet();
  if (types.length == 1 && types.single == FoodType.water) return topOff ? 'Refilled water' : 'Clean water';
  final names = [
    for (final t in const [FoodType.wet, FoodType.dry, FoodType.treat])
      if (types.contains(t)) t.label.toLowerCase(),
  ];
  final what = names.length <= 1 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
  return '${topOff ? 'Topped off' : 'Fed'} $what';
}

/// One serving of one food. Dry and wet served together share a feedingId and timestamp.
class Meal implements Record {
  @override
  final String id;
  final String petId;
  final String? foodId, photoPath, memberId, feedingId;
  final int quartersEaten, timestamp;

  /// How much was served, in quarters of the usual portion (4 = a whole can).
  final int portion;

  /// Added to a bowl that was already down, rather than a fresh bowl.
  final bool topOff;

  /// When the bowl was picked up; null while it's still down.
  final int? pickedUpAt;

  /// Medicine was mixed into this serving (a medicated dry bowl gets picked up the next day).
  final bool hasMeds;
  final bool liked;
  final String notes, foodType;
  Meal({
    String? id,
    required this.petId,
    this.foodId,
    this.quartersEaten = notChecked,
    this.portion = 4,
    this.topOff = false,
    this.liked = false,
    this.photoPath,
    this.memberId,
    this.notes = '',
    int? timestamp,
    this.foodType = 'DRY',
    this.feedingId,
    this.pickedUpAt,
    this.hasMeds = false,
  }) : id = id ?? newId(),
       timestamp = timestamp ?? nowMs();
  factory Meal.fromDoc(String id, Json d) => Meal(
    id: id,
    petId: _s(d, 'petId'),
    foodId: _sn(d, 'foodId'),
    quartersEaten: _i(d, 'quartersEaten', notChecked),
    portion: _i(d, 'portion', 4),
    topOff: _b(d, 'topOff'),
    pickedUpAt: (d['pickedUpAt'] as num?)?.toInt(),
    hasMeds: _b(d, 'hasMeds'),
    liked: _b(d, 'liked'),
    photoPath: _sn(d, 'photoPath'),
    memberId: _sn(d, 'memberId'),
    notes: _s(d, 'notes'),
    timestamp: _i(d, 'timestamp'),
    foodType: _s(d, 'foodType', 'DRY'),
    feedingId: _sn(d, 'feedingId'),
  );
  @override
  Json toMap() => {
    'petId': petId,
    'foodId': foodId,
    'quartersEaten': quartersEaten,
    'portion': portion,
    'topOff': topOff,
    'pickedUpAt': pickedUpAt,
    'hasMeds': hasMeds,
    'liked': liked,
    'photoPath': photoPath,
    'memberId': memberId,
    'notes': notes,
    'timestamp': timestamp,
    'foodType': foodType,
    'feedingId': feedingId,
  };
  Meal withResult(int quarters, bool liked, {int? pickedUpAt}) => Meal(
    id: id,
    petId: petId,
    foodId: foodId,
    quartersEaten: quarters,
    portion: portion,
    topOff: topOff,
    liked: liked,
    photoPath: photoPath,
    memberId: memberId,
    notes: notes,
    timestamp: timestamp,
    foodType: foodType,
    feedingId: feedingId,
    pickedUpAt: pickedUpAt ?? this.pickedUpAt,
    hasMeds: hasMeds,
  );
}

/// There's no yellow drop emoji, so pee is written as a yellow circle in shared text,
/// and the app draws a yellow drop wherever it appears (see EmojiText).
const peeEmoji = '🟡';

enum HealthType {
  vomit('VOMIT', 'Vomit', '🤢'),
  poop('POOP', 'Poop', '💩'),
  diarrhea('DIARRHEA', 'Diarrhea', '⚠️'),
  pee('PEE', 'Pee', peeEmoji),
  hairball('HAIRBALL', 'Hairball', '🧶'),
  other('OTHER', 'Other', '📝'),
  // Care given rather than something that happened to the pet: not on the health form.
  water('WATER', 'Water', waterEmoji, care: true),
  litter('LITTER', 'Litter', '🪣', care: true);

  const HealthType(this.key, this.label, this.emoji, {this.care = false});
  final String key, label, emoji;
  final bool care;
  static HealthType from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => other);

  /// What the health form offers.
  static List<HealthType> get symptoms => values.where((t) => !t.care).toList();
}

class HealthEvent implements Record {
  @override
  final String id;
  final String petId, type, notes;
  final String? photoPath, memberId;
  final int timestamp, count;
  HealthEvent({String? id, required this.petId, required this.type, this.notes = '', this.photoPath, this.memberId, int? timestamp, this.count = 1})
    : id = id ?? newId(),
      timestamp = timestamp ?? nowMs();
  factory HealthEvent.fromDoc(String id, Json d) => HealthEvent(
    id: id,
    petId: _s(d, 'petId'),
    type: _s(d, 'type', 'OTHER'),
    notes: _s(d, 'notes'),
    photoPath: _sn(d, 'photoPath'),
    memberId: _sn(d, 'memberId'),
    timestamp: _i(d, 'timestamp'),
    count: _i(d, 'count', 1),
  );
  @override
  Json toMap() => {'petId': petId, 'type': type, 'notes': notes, 'photoPath': photoPath, 'memberId': memberId, 'timestamp': timestamp, 'count': count};
}

/// An outdoor pet showing up (arrived) or leaving.
class PresenceEvent implements Record {
  @override
  final String id;
  final String petId, notes;
  final bool arrived;
  final String? memberId;
  final int timestamp;
  PresenceEvent({String? id, required this.petId, required this.arrived, this.notes = '', this.memberId, int? timestamp})
    : id = id ?? newId(),
      timestamp = timestamp ?? nowMs();
  factory PresenceEvent.fromDoc(String id, Json d) => PresenceEvent(
    id: id,
    petId: _s(d, 'petId'),
    arrived: _b(d, 'arrived', true),
    notes: _s(d, 'notes'),
    memberId: _sn(d, 'memberId'),
    timestamp: _i(d, 'timestamp'),
  );
  @override
  Json toMap() => {'petId': petId, 'arrived': arrived, 'notes': notes, 'memberId': memberId, 'timestamp': timestamp};
}

enum ReminderKind {
  medication('MEDICATION', 'Medication', '💊'),
  appointment('APPOINTMENT', 'Appointment', '🩺'),
  feeding('FEEDING', 'Feeding', '🍽️'),
  other('OTHER', 'Other', '🔔');

  const ReminderKind(this.key, this.label, this.emoji);
  final String key, label, emoji;
  static ReminderKind from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => other);
}

enum Repeat {
  none('NONE', 'Once'),
  daily('DAILY', 'Daily'),
  weekly('WEEKLY', 'Weekly'),
  monthly('MONTHLY', 'Monthly');

  const Repeat(this.key, this.label);
  final String key, label;
  static Repeat from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => none);
}

class Reminder implements Record {
  @override
  final String id;
  final String? petId;
  final String title, kind, repeat, notes;

  /// Whose job it is: none, one or several family members. Saved as comma-separated
  /// ids in assignedMemberIds, plus the first one in assignedMemberId for the Android app.
  final List<String> assignees;

  /// First occurrence; repeats count forward from here.
  final int timeMillis;
  final bool active;

  /// Every occurrence up to this time has been marked done.
  final int doneThrough;
  Reminder({
    String? id,
    this.petId,
    required this.title,
    this.kind = 'MEDICATION',
    required this.timeMillis,
    this.repeat = 'NONE',
    this.assignees = const [],
    this.notes = '',
    this.active = true,
    this.doneThrough = 0,
  }) : id = id ?? newId();
  factory Reminder.fromDoc(String id, Json d) {
    final many = _s(d, 'assignedMemberIds').split(',').where((s) => s.isNotEmpty).toList();
    final one = _sn(d, 'assignedMemberId');
    return Reminder(
      id: id,
      petId: _sn(d, 'petId'),
      title: _s(d, 'title', '?'),
      kind: _s(d, 'kind', 'OTHER'),
      timeMillis: _i(d, 'timeMillis'),
      repeat: _s(d, 'repeat', 'NONE'),
      assignees: many.isNotEmpty ? many : [?one],
      notes: _s(d, 'notes'),
      active: _b(d, 'active', true),
      doneThrough: _i(d, 'doneThrough'),
    );
  }
  @override
  Json toMap() => {
    'petId': petId,
    'title': title,
    'kind': kind,
    'timeMillis': timeMillis,
    'repeat': repeat,
    'assignedMemberId': assignees.isEmpty ? null : assignees.first,
    'assignedMemberIds': assignees.join(','),
    'notes': notes,
    'active': active,
    'doneThrough': doneThrough,
  };
  Reminder withDoneThrough(int t) => Reminder(
    id: id,
    petId: petId,
    title: title,
    kind: kind,
    timeMillis: timeMillis,
    repeat: repeat,
    assignees: assignees,
    notes: notes,
    active: active,
    doneThrough: t,
  );

  /// Whether this reminder should ring on the phone of [memberId].
  bool ringsFor(String? memberId) => assignees.isEmpty || memberId == null || assignees.contains(memberId);
}

/// A bowl several animals share, such as an outdoor feeding spot.
class Station implements Record {
  @override
  final String id;
  final String name, notes;

  /// Pets who usually eat here, comma-separated ids.
  final String petIds;
  final int createdAt;

  /// The main buttons the head of household picked, or null for the usual ones.
  final List<String>? buttons;
  Station({String? id, required this.name, this.petIds = '', this.notes = '', int? createdAt, this.buttons})
    : id = id ?? newId(),
      createdAt = createdAt ?? nowMs();
  List<String> get petIdList => petIds.split(',').where((s) => s.isNotEmpty).toList();
  factory Station.fromDoc(String id, Json d) => Station(
    id: id,
    name: _s(d, 'name', '?'),
    petIds: _s(d, 'petIds'),
    notes: _s(d, 'notes'),
    createdAt: _i(d, 'createdAt'),
    buttons: _strings(d, 'buttons'),
  );
  @override
  Json toMap() => {'name': name, 'petIds': petIds, 'notes': notes, 'createdAt': createdAt, 'buttons': buttons};
}

/// One serving put in a bowl, at a pet's own bowl or a shared feeding station. Servings
/// put down together share a feedingId. A pick-up is recorded the same way, as a
/// [cleared] entry.
class StationFeeding implements Record {
  @override
  final String id;
  final String stationId, feedingId, foodType, notes;
  final String? foodId, photoPath, memberId;
  final int quartersEaten, timestamp;

  /// Added to food already in the bowl, rather than a fresh bowl.
  final bool topOff;

  /// How much was served, in quarters of the usual portion (4 = a whole can).
  final int portion;

  /// Medicine was mixed in (a medicated dry bowl gets picked up the next day).
  final bool hasMeds;

  /// For a pick-up: which food type was picked up ('WET', 'DRY'), or '' for every bowl.
  final String clears;
  StationFeeding({
    String? id,
    required this.stationId,
    required this.feedingId,
    this.foodId,
    this.foodType = 'DRY',
    this.quartersEaten = notChecked,
    this.photoPath,
    this.memberId,
    this.notes = '',
    int? timestamp,
    this.topOff = false,
    this.portion = 4,
    this.hasMeds = false,
    this.clears = '',
  }) : id = id ?? newId(),
       timestamp = timestamp ?? nowMs();
  factory StationFeeding.fromDoc(String id, Json d) => StationFeeding(
    id: id,
    stationId: _s(d, 'stationId'),
    feedingId: _s(d, 'feedingId', id),
    foodId: _sn(d, 'foodId'),
    foodType: _s(d, 'foodType', 'DRY'),
    quartersEaten: _i(d, 'quartersEaten', notChecked),
    photoPath: _sn(d, 'photoPath'),
    memberId: _sn(d, 'memberId'),
    notes: _s(d, 'notes'),
    timestamp: _i(d, 'timestamp'),
    topOff: _b(d, 'topOff'),
    portion: _i(d, 'portion', 4),
    hasMeds: _b(d, 'hasMeds'),
    clears: _s(d, 'clears'),
  );
  @override
  Json toMap() => {
    'stationId': stationId,
    'topOff': topOff,
    'feedingId': feedingId,
    'foodId': foodId,
    'foodType': foodType,
    'quartersEaten': quartersEaten,
    'photoPath': photoPath,
    'memberId': memberId,
    'notes': notes,
    'timestamp': timestamp,
    'portion': portion,
    'hasMeds': hasMeds,
    'clears': clears,
  };

  /// Marks the moment the bowls were picked up: all of them, or the [clears] type.
  static const cleared = 'CLEARED';
  bool get isCleared => foodType == cleared;
  bool clearsType(FoodType t) => isCleared && (clears.isEmpty || clears == t.key);

  StationFeeding copyWith({int? quartersEaten, int? timestamp, bool? hasMeds}) => StationFeeding(
    id: id,
    stationId: stationId,
    feedingId: feedingId,
    foodId: foodId,
    foodType: foodType,
    quartersEaten: quartersEaten ?? this.quartersEaten,
    photoPath: photoPath,
    memberId: memberId,
    notes: notes,
    timestamp: timestamp ?? this.timestamp,
    topOff: topOff,
    portion: portion,
    hasMeds: hasMeds ?? this.hasMeds,
    clears: clears,
  );
  StationFeeding withQuarters(int q) => copyWith(quartersEaten: q);

  /// Water put down, topped off or picked up.
  bool get isWater => foodType == FoodType.water.key || (isCleared && clears == FoodType.water.key);
}

/// Every pet has a bowl of its own, with this id. Its history lives there whether or
/// not it's shared; sharing it makes a feeding station with the same id.
String bowlIdFor(String petId) => 'bowl-$petId';
String? petOfBowl(String stationId) => stationId.startsWith('bowl-') ? stationId.substring(5) : null;

enum Visitor {
  pet('PET', 'Pet', '🐾'),
  raccoon('RACCOON', 'Raccoon', '🦝'),
  possum('POSSUM', 'Possum', '🐀'),
  neighborCat('NEIGHBOR_CAT', 'Neighbor cat', '🐈'),
  unknown('UNKNOWN', 'Unknown', '❓');

  const Visitor(this.key, this.label, this.emoji);
  final String key, label, emoji;
  static Visitor from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => unknown);
}

class StationVisit implements Record {
  @override
  final String id;
  final String stationId, visitor, notes;
  final String? feedingId, petId, memberId;
  final bool liked;
  final int timestamp;
  StationVisit({
    String? id,
    required this.stationId,
    this.feedingId,
    this.visitor = 'PET',
    this.petId,
    this.liked = false,
    this.memberId,
    this.notes = '',
    int? timestamp,
  }) : id = id ?? newId(),
       timestamp = timestamp ?? nowMs();
  factory StationVisit.fromDoc(String id, Json d) => StationVisit(
    id: id,
    stationId: _s(d, 'stationId'),
    feedingId: _sn(d, 'feedingId'),
    visitor: _s(d, 'visitor', 'UNKNOWN'),
    petId: _sn(d, 'petId'),
    liked: _b(d, 'liked'),
    memberId: _sn(d, 'memberId'),
    notes: _s(d, 'notes'),
    timestamp: _i(d, 'timestamp'),
  );
  @override
  Json toMap() => {
    'stationId': stationId,
    'feedingId': feedingId,
    'visitor': visitor,
    'petId': petId,
    'liked': liked,
    'memberId': memberId,
    'notes': notes,
    'timestamp': timestamp,
  };
}

enum MedMethod {
  inFood('IN_FOOD', 'In food', '🍽️'),
  pill('PILL', 'Pill', '💊'),
  injection('INJECTION', 'Injection', '💉'),
  liquid('LIQUID', 'Liquid', '🧪'),
  topical('TOPICAL', 'Cream / drops', '🧴'),
  other('OTHER', 'Other', '📝');

  const MedMethod(this.key, this.label, this.emoji);
  final String key, label, emoji;
  static MedMethod from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => other);
}

enum MedOutcome {
  given('GIVEN', 'Took it'),
  partial('PARTIAL', 'Some of it'),
  refused('REFUSED', 'Refused / spit out');

  const MedOutcome(this.key, this.label);
  final String key, label;
  static MedOutcome from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => given);
}

class MedDose implements Record {
  @override
  final String id;
  final String petId, name, dose, method, outcome, notes;
  final String? feedingId, memberId;
  final int timestamp;
  MedDose({
    String? id,
    required this.petId,
    required this.name,
    this.dose = '',
    this.method = 'PILL',
    this.outcome = 'GIVEN',
    this.feedingId,
    this.memberId,
    this.notes = '',
    int? timestamp,
  }) : id = id ?? newId(),
       timestamp = timestamp ?? nowMs();
  factory MedDose.fromDoc(String id, Json d) => MedDose(
    id: id,
    petId: _s(d, 'petId'),
    name: _s(d, 'name', '?'),
    dose: _s(d, 'dose'),
    method: _s(d, 'method', 'OTHER'),
    outcome: _s(d, 'outcome', 'GIVEN'),
    feedingId: _sn(d, 'feedingId'),
    memberId: _sn(d, 'memberId'),
    notes: _s(d, 'notes'),
    timestamp: _i(d, 'timestamp'),
  );
  @override
  Json toMap() => {
    'petId': petId,
    'name': name,
    'dose': dose,
    'method': method,
    'outcome': outcome,
    'feedingId': feedingId,
    'memberId': memberId,
    'notes': notes,
    'timestamp': timestamp,
  };

  /// "💊 Amoxicillin 50 mg · Pill · Refused".
  String get label {
    final m = MedMethod.from(method);
    final o = MedOutcome.from(outcome);
    final parts = [m.label, if (m != MedMethod.inFood || o != MedOutcome.given) o.label];
    return '${m.emoji} $name${dose.isNotEmpty ? ' $dose' : ''} · ${parts.join(' · ')}';
  }
}

/// A walk: when it started, how long, and how far.
class Walk implements Record {
  @override
  final String id;
  final String petId, notes;
  final String? memberId;
  final int timestamp, minutes;

  /// Distance in meters; 0 if not recorded.
  final int meters;
  Walk({String? id, required this.petId, this.minutes = 0, this.meters = 0, this.memberId, this.notes = '', int? timestamp})
    : id = id ?? newId(),
      timestamp = timestamp ?? nowMs();
  factory Walk.fromDoc(String id, Json d) => Walk(
    id: id,
    petId: _s(d, 'petId'),
    minutes: _i(d, 'minutes'),
    meters: _i(d, 'meters'),
    memberId: _sn(d, 'memberId'),
    notes: _s(d, 'notes'),
    timestamp: _i(d, 'timestamp'),
  );
  @override
  Json toMap() => {'petId': petId, 'minutes': minutes, 'meters': meters, 'memberId': memberId, 'notes': notes, 'timestamp': timestamp};
}

const metersPerMile = 1609.344;

/// "25 min · 1.2 mi".
String walkSummary(int minutes, int meters) => [
  if (minutes > 0) minutes >= 60 ? '${minutes ~/ 60} h${minutes % 60 > 0 ? ' ${minutes % 60} min' : ''}' : '$minutes min',
  if (meters > 0) '${(meters / metersPerMile).toStringAsFixed(1)} mi',
].join(' · ');

/// Firestore collection names, shared with the Android app.
class Col {
  static const pets = 'pets', members = 'members', foods = 'foods', meals = 'meals', health = 'health_events';
  static const presence = 'presence_events', reminders = 'reminders', stations = 'stations';
  static const stationFeedings = 'station_feedings', stationVisits = 'station_visits', meds = 'med_doses', walks = 'walks';
  static const chores = 'chores', choreMarks = 'chore_marks';
}

enum ChoreKind {
  feed('FEED', 'Feed', '🍽️', 2),
  pickUp('PICKUP', 'Pick up bowls', '🥣', 2),
  water('WATER', 'Water', waterEmoji, 1),
  litter('LITTER', 'Litter box', '🪣', 3),
  walk('WALK', 'Walk', '🦮', 5),
  meds('MEDS', 'Meds', '💊', 2),
  custom('CUSTOM', 'Other job', '⭐', 2);

  const ChoreKind(this.key, this.label, this.emoji, this.points);
  final String key, label, emoji;

  /// Points it's worth unless the head of household changes it.
  final int points;
  static ChoreKind from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => custom);
}

enum Rotate {
  none('NONE', 'Shared'),
  daily('DAILY', 'Take turns each day'),
  weekly('WEEKLY', 'Take turns each week');

  const Rotate(this.key, this.label);
  final String key, label;
  static Rotate from(String? k) => values.firstWhere((v) => v.key == k, orElse: () => none);
}

/// A job the head of household hands out. Logging the matching entry (a meal for that
/// pet, a walk, a scoop of the litter box) checks it off; "Done" works for any chore.
class Chore implements Record {
  @override
  final String id;

  /// What it says on the list; the kind's label if left blank.
  final String name;
  final String kind;
  final String? petId, stationId;

  /// Who does it. With [rotate], they take turns in this order.
  final List<String> assignees;
  final String rotate;

  /// Days of the week it happens, 1 (Monday) to 7 (Sunday).
  final List<int> weekdays;

  /// Minutes after midnight it's due, and how long after that it still counts as on time.
  final int dueMinutes, graceMinutes;
  final int points;

  /// It starts counting from this day: nothing before it is missed.
  final int createdAt;
  Chore({
    String? id,
    this.name = '',
    required this.kind,
    this.petId,
    this.stationId,
    this.assignees = const [],
    this.rotate = 'NONE',
    this.weekdays = const [1, 2, 3, 4, 5, 6, 7],
    this.dueMinutes = 8 * 60,
    this.graceMinutes = 120,
    int? points,
    int? createdAt,
  }) : id = id ?? newId(),
       points = points ?? ChoreKind.from(kind).points,
       createdAt = createdAt ?? nowMs();
  factory Chore.fromDoc(String id, Json d) => Chore(
    id: id,
    name: _s(d, 'name'),
    kind: _s(d, 'kind', 'CUSTOM'),
    petId: _sn(d, 'petId'),
    stationId: _sn(d, 'stationId'),
    assignees: _s(d, 'assignees').split(',').where((s) => s.isNotEmpty).toList(),
    rotate: _s(d, 'rotate', 'NONE'),
    weekdays: _s(d, 'weekdays', '1234567').split('').map(int.tryParse).whereType<int>().toList(),
    dueMinutes: _i(d, 'dueMinutes', 8 * 60),
    graceMinutes: _i(d, 'graceMinutes', 120),
    points: _i(d, 'points', ChoreKind.from(_sn(d, 'kind')).points),
    createdAt: _i(d, 'createdAt'),
  );
  @override
  Json toMap() => {
    'name': name,
    'kind': kind,
    'petId': petId,
    'stationId': stationId,
    'assignees': assignees.join(','),
    'rotate': rotate,
    'weekdays': weekdays.join(),
    'dueMinutes': dueMinutes,
    'graceMinutes': graceMinutes,
    'points': points,
    'createdAt': createdAt,
  };
}

/// A chore checked off by hand ("Done"), excused for a day (sick day, sleepover), or
/// checked by someone else (validated), which is when its points count.
class ChoreMark implements Record {
  static const done = 'DONE', excused = 'EXCUSED', validated = 'VALIDATED';
  @override
  final String id;
  final String choreId, mark, notes;

  /// The day it's for, as "2026-12-13".
  final String day;
  final String? memberId;
  final int timestamp;
  ChoreMark({String? id, required this.choreId, required this.day, this.mark = done, this.memberId, this.notes = '', int? timestamp})
    : id = id ?? newId(),
      timestamp = timestamp ?? nowMs();
  factory ChoreMark.fromDoc(String id, Json d) => ChoreMark(
    id: id,
    choreId: _s(d, 'choreId'),
    day: _s(d, 'day'),
    mark: _s(d, 'mark', done),
    memberId: _sn(d, 'memberId'),
    notes: _s(d, 'notes'),
    timestamp: _i(d, 'timestamp'),
  );
  @override
  Json toMap() => {'choreId': choreId, 'day': day, 'mark': mark, 'memberId': memberId, 'notes': notes, 'timestamp': timestamp};
}

typedef FromDoc<T> = T Function(String id, Json d);

T? parseDoc<T>(DocumentSnapshot<Json> doc, FromDoc<T> from) {
  final d = doc.data();
  if (d == null) return null;
  try {
    return from(doc.id, d);
  } catch (_) {
    return null;
  }
}
