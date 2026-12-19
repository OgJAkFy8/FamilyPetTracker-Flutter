// Chores: who has which job on a given day, whether it got done (worked out from what
// was logged, so fixing an entry's time fixes the chore too), and the points and
// streaks that come from that.

import 'care_alerts.dart';
import 'models.dart';
import 'reminder_logic.dart';
import '../util/format.dart';

/// "2026-12-13", the day a [ChoreMark] is for.
String dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// The Sunday a week starts on.
DateTime weekStart(DateTime d) => dateOnly(d).subtract(Duration(days: d.weekday % 7));

/// Whether the chore is on the list for [day].
bool happensOn(Chore c, DateTime day) =>
    !dateOnly(day).isBefore(dateOnly(DateTime.fromMillisecondsSinceEpoch(c.createdAt))) && c.weekdays.contains(day.weekday);

/// Whose job it is on [day]: everyone on it, or whoever's turn it is.
List<String> doersOn(Chore c, DateTime day) {
  if (c.assignees.isEmpty) return const [];
  final start = DateTime.fromMillisecondsSinceEpoch(c.createdAt);
  final n = c.assignees.length;
  switch (Rotate.from(c.rotate)) {
    case Rotate.none:
      return c.assignees;
    case Rotate.daily:
      // Counts only the days it happens, so a Mon/Wed/Fri chore still alternates.
      var turns = 0;
      for (var d = dateOnly(start); d.isBefore(dateOnly(day)); d = DateTime(d.year, d.month, d.day + 1)) {
        if (c.weekdays.contains(d.weekday)) turns++;
      }
      return [c.assignees[turns % n]];
    case Rotate.weekly:
      return [c.assignees[(_daysBetween(weekStart(start), weekStart(day)) ~/ 7) % n]];
  }
}

int dueAt(Chore c, DateTime day) => DateTime(day.year, day.month, day.day, c.dueMinutes ~/ 60, c.dueMinutes % 60).millisecondsSinceEpoch;

enum ChoreState {
  /// Done by the end of the grace time.
  done,

  /// Done, but after the grace time.
  late,
  excused,

  /// Not due yet.
  upcoming,

  /// Due, still within the grace time.
  due,
  overdue,
}

extension ChoreStateX on ChoreState {
  bool get finished => this == ChoreState.done || this == ChoreState.late || this == ChoreState.excused;
}

/// One chore on one day.
class ChoreDay {
  final Chore chore;
  final DateTime day;
  final List<String> doers;
  final int due;
  final ChoreState state;
  final int? doneAt;
  final String? doneBy;

  /// Who gets the points, and how many. They only count once someone has checked
  /// the job was done ([validatedBy]); they still count on the day it was done.
  final String? creditTo;
  final int points;
  final String? validatedBy;
  final int? validatedAt;
  ChoreDay(
    this.chore,
    this.day,
    this.doers,
    this.due,
    this.state, {
    this.doneAt,
    this.doneBy,
    this.creditTo,
    this.points = 0,
    this.validatedBy,
    this.validatedAt,
  });

  bool get done => state == ChoreState.done || state == ChoreState.late;
  bool get validated => done && validatedAt != null;

  /// Done, but nobody has checked it yet.
  bool get awaitingCheck => done && validatedAt == null;

  /// Anyone can check a job, except the person getting the points for it. The head of
  /// household can check their own.
  bool canValidate(String? memberId, {bool head = false}) => awaitingCheck && memberId != null && (head || memberId != creditTo);
}

/// Something logged that can check off a chore.
typedef _Hit = (int at, String? memberId);

/// Works out chores from what the household logged.
class ChoreBook {
  ChoreBook({
    required this.chores,
    List<ChoreMark> marks = const [],
    List<StationVisit> visits = const [],
    List<HealthEvent> health = const [],
    List<Walk> walks = const [],
    List<MedDose> meds = const [],
    List<StationFeeding> stationFeedings = const [],
  }) {
    for (final m in marks) {
      final into = switch (m.mark) {
        ChoreMark.excused => _excused,
        ChoreMark.validated => _validated,
        _ => _doneMarks,
      };
      into['${m.choreId}|${m.day}'] = m;
    }
    for (final c in chores) {
      bool pet(String petId) => c.petId == null || c.petId == petId;
      bool station(String stationId) => c.stationId == null || c.stationId == stationId;
      final hits = <_Hit>[];
      switch (ChoreKind.from(c.kind)) {
        // Every feeding is a bowl record: a pet's own bowl, or a station it was ticked as eating at.
        case ChoreKind.feed:
          final ateAt = {for (final v in visits.where((v) => v.petId == c.petId && v.feedingId != null)) '${v.stationId}|${v.feedingId}'};
          hits.addAll(
            stationFeedings
                .where((f) => !f.isCleared && (c.stationId != null ? station(f.stationId) : (c.petId == null || f.stationId == bowlIdFor(c.petId!) || ateAt.contains('${f.stationId}|${f.feedingId}'))))
                .map((f) => (f.timestamp, f.memberId)),
          );
        case ChoreKind.pickUp:
          hits.addAll(
            stationFeedings
                .where((f) => f.isCleared && (c.stationId != null ? station(f.stationId) : (c.petId == null || f.stationId == bowlIdFor(c.petId!))))
                .map((f) => (f.timestamp, f.memberId)),
          );
        // Fresh or topped-off water at the bowl (and Water taps logged before water bowls).
        case ChoreKind.water:
          hits.addAll(
            stationFeedings
                .where((f) => f.isWater && !f.isCleared && (c.stationId != null ? station(f.stationId) : (c.petId == null || f.stationId == bowlIdFor(c.petId!))))
                .map((f) => (f.timestamp, f.memberId)),
          );
          hits.addAll(health.where((h) => h.type == HealthType.water.key && pet(h.petId)).map((h) => (h.timestamp, h.memberId)));
        case ChoreKind.litter:
          hits.addAll(health.where((h) => h.type == HealthType.litter.key && pet(h.petId)).map((h) => (h.timestamp, h.memberId)));
        case ChoreKind.walk:
          hits.addAll(walks.where((w) => pet(w.petId)).map((w) => (w.timestamp, w.memberId)));
        case ChoreKind.meds:
          hits.addAll(meds.where((d) => pet(d.petId)).map((d) => (d.timestamp, d.memberId)));
        case ChoreKind.custom:
          break;
      }
      hits.sort((a, b) => a.$1.compareTo(b.$1));
      _hits[c.id] = hits;
    }
  }

  final List<Chore> chores;
  final _hits = <String, List<_Hit>>{};
  final _doneMarks = <String, ChoreMark>{};
  final _excused = <String, ChoreMark>{};
  final _validated = <String, ChoreMark>{};

  /// The part of [day] whose logs count for [c]. When the same job for the same pet or
  /// station comes up more than once a day (breakfast and dinner), the day is split
  /// halfway between their due times.
  (int, int) window(Chore c, DateTime day) {
    final same = chores.where((o) => o.kind == c.kind && o.petId == c.petId && o.stationId == c.stationId && happensOn(o, day)).toList()
      ..sort((a, b) => a.dueMinutes != b.dueMinutes ? a.dueMinutes.compareTo(b.dueMinutes) : a.id.compareTo(b.id));
    final i = same.indexWhere((o) => o.id == c.id);
    final d = dateOnly(day);
    int at(double minutes) => d.add(Duration(seconds: (minutes * 60).round())).millisecondsSinceEpoch;
    final start = i <= 0 ? d.millisecondsSinceEpoch : at((same[i - 1].dueMinutes + c.dueMinutes) / 2);
    final end = i < 0 || i == same.length - 1 ? DateTime(d.year, d.month, d.day + 1).millisecondsSinceEpoch : at((c.dueMinutes + same[i + 1].dueMinutes) / 2);
    return (start, end);
  }

  ChoreDay on(Chore c, DateTime day, int now) {
    final doers = doersOn(c, day);
    final due = dueAt(c, day);
    final key = '${c.id}|${dayKey(day)}';
    if (_excused.containsKey(key)) return ChoreDay(c, day, doers, due, ChoreState.excused);
    final (start, end) = window(c, day);
    _Hit? hit = _hits[c.id]?.where((h) => h.$1 >= start && h.$1 < end).firstOrNull;
    final mark = _doneMarks[key];
    if (mark != null && (hit == null || mark.timestamp < hit.$1)) hit = (mark.timestamp, mark.memberId);
    if (hit != null) {
      final onTime = hit.$1 <= due + c.graceMinutes * 60000;
      // Whoever did it gets the credit; if nobody was recorded, whose job it was.
      final credit = hit.$2 ?? (doers.length == 1 ? doers.first : null);
      return ChoreDay(
        c,
        day,
        doers,
        due,
        onTime ? ChoreState.done : ChoreState.late,
        doneAt: hit.$1,
        doneBy: hit.$2,
        creditTo: credit,
        points: onTime ? c.points : (c.points + 1) ~/ 2,
        validatedBy: _validated[key]?.memberId,
        validatedAt: _validated[key]?.timestamp,
      );
    }
    final state = now < due ? ChoreState.upcoming : (now <= due + c.graceMinutes * 60000 ? ChoreState.due : ChoreState.overdue);
    return ChoreDay(c, day, doers, due, state);
  }

  /// Every chore on [day], by due time.
  List<ChoreDay> day(DateTime day, int now) =>
      [for (final c in chores.where((c) => happensOn(c, day))) on(c, day, now)]..sort((a, b) => a.due.compareTo(b.due));

  /// Jobs done over the last [days] days that nobody has checked yet, newest first.
  List<ChoreDay> awaitingCheck(int now, {int days = 7}) {
    final today = dateOnly(DateTime.fromMillisecondsSinceEpoch(now));
    return [
      for (var i = 0; i < days; i++) ...day(DateTime(today.year, today.month, today.day - i), now).where((cd) => cd.awaitingCheck),
    ]..sort((a, b) => b.doneAt!.compareTo(a.doneAt!));
  }

  /// Points earned from [from] up to today, per member: only jobs someone has checked,
  /// counted on the day they were done.
  Map<String, int> points(DateTime from, int now) {
    final totals = <String, int>{};
    final today = dateOnly(DateTime.fromMillisecondsSinceEpoch(now));
    for (var d = dateOnly(from); !d.isAfter(today); d = DateTime(d.year, d.month, d.day + 1)) {
      for (final cd in day(d, now)) {
        if (cd.validated && cd.creditTo != null && cd.points > 0) totals[cd.creditTo!] = (totals[cd.creditTo!] ?? 0) + cd.points;
      }
    }
    return totals;
  }

  /// Days in a row that every chore (only [memberId]'s, if given) was done or excused.
  /// Today counts once it's all done; until then it doesn't break the streak, since a
  /// late chore still counts. Days with no chores are skipped.
  int streak(int now, {String? memberId}) {
    if (chores.isEmpty) return 0;
    final first = dateOnly(DateTime.fromMillisecondsSinceEpoch(chores.map((c) => c.createdAt).reduce((a, b) => a < b ? a : b)));
    var d = dateOnly(DateTime.fromMillisecondsSinceEpoch(now));
    var count = 0;
    var isToday = true;
    while (!d.isBefore(first)) {
      final list = day(d, now).where((cd) => memberId == null || cd.doers.contains(memberId)).toList();
      if (list.isNotEmpty) {
        if (list.every((cd) => cd.state.finished)) {
          count++;
        } else if (!isToday) {
          break;
        }
      }
      isToday = false;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return count;
  }
}

/// Phone alerts for [me]'s chores: one when each is due over the next week, and a
/// nudge when today's are still not done at the end of their grace time.
List<CareAlert> choreAlerts(
  ChoreBook book, {
  required String? me,
  required List<Member> members,
  required List<Pet> pets,
  required List<Station> stations,
  required int now,
  bool points = false,
}) {
  if (me == null || !members.any((m) => m.id == me && m.chores)) return const [];
  final names = {for (final p in pets) p.id: p.name, for (final s in stations) s.id: s.name};
  String title(Chore c) {
    final kind = ChoreKind.from(c.kind);
    final what = names[c.petId ?? c.stationId];
    return '${kind.emoji} ${c.name.trim().isNotEmpty ? c.name.trim() : kind.label}${what == null ? '' : ' · $what'}';
  }

  final alerts = <CareAlert>[];
  final today = dateOnly(DateTime.fromMillisecondsSinceEpoch(now));
  for (var i = 0; i < 7; i++) {
    final d = DateTime(today.year, today.month, today.day + i);
    for (final cd in book.day(d, now)) {
      if (!cd.doers.contains(me) || cd.state.finished) continue;
      if (cd.due > now) alerts.add(CareAlert(cd.due, title(cd.chore), points ? 'Your chore · ${cd.chore.points} ⭐' : 'Your chore'));
      final late = cd.due + cd.chore.graceMinutes * 60000;
      if (i == 0 && late > now) alerts.add(CareAlert(late, '⏰ Still to do: ${title(cd.chore)}', points ? 'Do it now for half points' : 'It was due at ${formatTime(cd.due)}'));
    }
  }
  return alerts..sort((a, b) => a.at.compareTo(b.at));
}
