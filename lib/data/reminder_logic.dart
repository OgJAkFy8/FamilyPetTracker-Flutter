// When reminders happen, and whether each one was done, missed or is coming up.
// Same rules as the Android app, so both show the same dots.

import 'models.dart';

enum ReminderStatus { done, missed, today, tomorrow, later, past }

/// How far back an undone reminder still counts as missed.
const missedWindowMs = 7 * 24 * 3600 * 1000;

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _addMonths(DateTime d, int n) {
  final m = d.month - 1 + n;
  final y = d.year + (m ~/ 12);
  final month = m % 12 + 1;
  final lastDay = DateTime(y, month + 1, 0).day;
  return DateTime(y, month, d.day > lastDay ? lastDay : d.day, d.hour, d.minute);
}

/// Calendar months from a to b, ignoring the day, so a reminder on the 31st falls on
/// the last day of shorter months.
int _monthsBetween(DateTime a, DateTime b) => (b.year - a.year) * 12 + (b.month - a.month);

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Whether the reminder falls on [date].
bool occursOn(Reminder r, DateTime date) {
  final first = dateOnly(DateTime.fromMillisecondsSinceEpoch(r.timeMillis));
  final d = dateOnly(date);
  if (d.isBefore(first)) return false;
  switch (Repeat.from(r.repeat)) {
    case Repeat.none:
      return d == first;
    case Repeat.daily:
      return true;
    case Repeat.weekly:
      return _daysBetween(first, d) % 7 == 0;
    case Repeat.monthly:
      return dateOnly(_addMonths(first, _monthsBetween(first, d))) == d;
  }
}

/// When the reminder happens on [date].
int occurrenceOn(Reminder r, DateTime date) {
  final t = DateTime.fromMillisecondsSinceEpoch(r.timeMillis);
  return DateTime(date.year, date.month, date.day, t.hour, t.minute).millisecondsSinceEpoch;
}

/// The state of the occurrence on [date], which must be a day it occurs.
ReminderStatus statusOn(Reminder r, DateTime date, {int? now}) {
  final n = now ?? nowMs();
  final at = occurrenceOn(r, date);
  final today = dateOnly(DateTime.fromMillisecondsSinceEpoch(n));
  final d = dateOnly(date);
  if (at <= r.doneThrough) return ReminderStatus.done;
  if (at < n && at >= n - missedWindowMs) return ReminderStatus.missed;
  if (at < n) return ReminderStatus.past;
  if (d == today) return ReminderStatus.today;
  if (d == DateTime(today.year, today.month, today.day + 1)) return ReminderStatus.tomorrow;
  return ReminderStatus.later;
}

/// True if the reminder has an occurrence in the last week that wasn't marked done.
bool hasMissed(Reminder r, {int? now}) {
  if (!r.active) return false;
  final n = now ?? nowMs();
  final today = dateOnly(DateTime.fromMillisecondsSinceEpoch(n));
  for (var back = 0; back <= 7; back++) {
    final d = DateTime(today.year, today.month, today.day - back);
    if (occursOn(r, d) && statusOn(r, d, now: n) == ReminderStatus.missed) return true;
  }
  return false;
}

/// The occurrences after [from] and up to [until], in order.
List<int> occurrencesBetween(Reminder r, int from, int until) {
  if (!r.active) return const [];
  final out = <int>[];
  final start = DateTime.fromMillisecondsSinceEpoch(r.timeMillis);
  final repeat = Repeat.from(r.repeat);
  if (repeat == Repeat.none) {
    if (r.timeMillis > from && r.timeMillis <= until) out.add(r.timeMillis);
    return out;
  }
  var d = dateOnly(DateTime.fromMillisecondsSinceEpoch(from));
  final end = DateTime.fromMillisecondsSinceEpoch(until);
  if (d.isBefore(dateOnly(start))) d = dateOnly(start);
  while (!d.isAfter(end)) {
    if (occursOn(r, d)) {
      final at = occurrenceOn(r, d);
      if (at > from && at <= until) out.add(at);
    }
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return out;
}

/// The next time this reminder rings after [now], or null if it never will again.
int? nextTrigger(Reminder r, {int? now}) {
  final n = now ?? nowMs();
  if (!r.active) return null;
  if (r.timeMillis > n) return r.timeMillis;
  if (Repeat.from(r.repeat) == Repeat.none) return null;
  final next = occurrencesBetween(r, n, n + 32 * 24 * 3600 * 1000);
  return next.isEmpty ? null : next.first;
}
