// Trends worked out from the log: what a pet's week looks like next to its usual week,
// and what was logged on each day. Outdoor pets come and go, so what their bodies do
// isn't tracked; for them it's only the days they were seen.

import 'models.dart';
import 'reminder_logic.dart';

/// What the trends count. Diarrhea counts as a poop; hairballs and other notes are
/// [other], which gets a dot on the calendar but no count of its own.
enum TrendKind {
  pee(peeEmoji, 'Pee'),
  poop('💩', 'Poop'),
  vomit('🤢', 'Vomit'),
  meds('💊', 'Meds'),
  walks('🦮', 'Walks'),
  other('📝', 'Other');

  const TrendKind(this.emoji, this.label);
  final String emoji, label;
}

class TrendEvent {
  final TrendKind kind;
  final int time, count;
  const TrendEvent(this.kind, this.time, [this.count = 1]);
}

/// Everything about one pet that the trends count. Care such as water and litter isn't
/// something the pet did, and a refused dose wasn't given, so neither counts.
List<TrendEvent> trendEvents(String petId, {required List<HealthEvent> health, required List<MedDose> meds, required List<Walk> walks}) => [
  for (final h in health)
    if (h.petId == petId && !HealthType.from(h.type).care)
      TrendEvent(
        switch (HealthType.from(h.type)) {
          HealthType.pee => TrendKind.pee,
          HealthType.poop || HealthType.diarrhea => TrendKind.poop,
          HealthType.vomit => TrendKind.vomit,
          _ => TrendKind.other,
        },
        h.timestamp,
        h.count,
      ),
  for (final d in meds)
    if (d.petId == petId && MedOutcome.from(d.outcome) != MedOutcome.refused) TrendEvent(TrendKind.meds, d.timestamp),
  for (final w in walks)
    if (w.petId == petId) TrendEvent(TrendKind.walks, w.timestamp),
];

/// The kinds worth showing for a pet: meds and walks only if it has any.
List<TrendKind> trendKinds(Pet pet, List<TrendEvent> events) => [
  TrendKind.pee,
  TrendKind.poop,
  TrendKind.vomit,
  if (events.any((e) => e.kind == TrendKind.meds)) TrendKind.meds,
  if (pet.walks || events.any((e) => e.kind == TrendKind.walks)) TrendKind.walks,
];

DateTime dayOf(int ms) => dateOnly(DateTime.fromMillisecondsSinceEpoch(ms));

/// How many of each kind on each day.
Map<DateTime, Map<TrendKind, int>> countsByDay(List<TrendEvent> events) {
  final out = <DateTime, Map<TrendKind, int>>{};
  for (final e in events) {
    final day = out.putIfAbsent(dayOf(e.time), () => {});
    day[e.kind] = (day[e.kind] ?? 0) + e.count;
  }
  return out;
}

/// The last [n] days, oldest first, ending with the day of [now].
List<DateTime> lastDays(int now, int n) {
  final today = dayOf(now);
  return [for (var i = n - 1; i >= 0; i--) DateTime(today.year, today.month, today.day - i)];
}

enum Compared { more, same, fewer }

const _week = 7 * 24 * 3600 * 1000;

/// The last seven days next to the average of the (up to four) weeks before.
class WeekVsUsual {
  final int count;

  /// Null until there are two weeks to compare with.
  final double? usual;
  const WeekVsUsual(this.count, this.usual);

  /// Counts wobble from week to week, more so when they're big, so a difference only
  /// shows once it's bigger than that.
  Compared? get compared {
    final u = usual;
    if (u == null) return null;
    final diff = count - u;
    if (diff.abs() < 1 || diff * diff < u) return Compared.same;
    return diff > 0 ? Compared.more : Compared.fewer;
  }

  /// "usually 21", "usually less than 1".
  String get usualLabel => switch (usual) {
    null => 'still learning what’s usual',
    0 => 'usually none',
    final u when u < 1 => 'usually less than 1',
    final u => 'usually ${u.round()}',
  };
}

/// Weeks run back from this moment, not midnight, so a morning isn't compared with
/// whole days.
WeekVsUsual weekVsUsual(List<TrendEvent> events, TrendKind kind, int now) {
  int between(int from, int to) => events.where((e) => e.kind == kind && e.time > from && e.time <= to).fold(0, (a, e) => a + e.count);
  final count = between(now - _week, now);
  if (events.isEmpty) return WeekVsUsual(count, null);
  // Weeks from before this pet was being tracked would drag the average down.
  final first = events.map((e) => e.time).reduce((a, b) => a < b ? a : b);
  final weeks = ((now - _week - first) ~/ _week).clamp(0, 4);
  return WeekVsUsual(count, weeks < 2 ? null : between(now - (weeks + 1) * _week, now - _week) / weeks);
}

/// Every time a pet was seen, newest first: arriving or leaving, eating, or spotted at a
/// feeding station.
List<int> sightings(String petId, {required List<PresenceEvent> presence, required List<StationVisit> visits}) => [
  for (final p in presence)
    if (p.petId == petId) p.timestamp,
  for (final v in visits)
    if (v.petId == petId) v.timestamp,
]..sort((a, b) => b.compareTo(a));

/// "today", "yesterday" or "3 days ago", by the calendar rather than by hours.
String daysAgo(int ms, int now) {
  final a = dayOf(ms), b = dayOf(now);
  // In UTC every day is 24 hours, so clock changes don't matter.
  final days = DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
  return days <= 0 ? 'today' : (days == 1 ? 'yesterday' : '$days days ago');
}
