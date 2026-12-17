import 'package:intl/intl.dart';

import '../data/models.dart';

String quartersLabel(int q) => switch (q) {
  -1 => '?',
  0 => 'None',
  1 => '¼',
  2 => '½',
  3 => '¾',
  _ => 'All',
};

String eatenLabel(int q) => switch (q) {
  -1 => 'bowl not checked yet',
  0 => "didn't eat",
  4 => 'ate it all',
  _ => 'ate ${quartersLabel(q)}',
};

/// How much was left in a bowl, from how much was eaten: "¼ not eaten".
String leftLabel(int q) => switch (q) {
  -1 => 'amount unknown',
  0 => 'none eaten',
  4 => 'all eaten',
  _ => '${quartersLabel(4 - q)} not eaten',
};

DateTime _d(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

String formatTime(int ms) => DateFormat.jm().format(_d(ms));
String formatDate(DateTime d) => DateFormat.yMMMd().format(d);
String formatFullDate(DateTime d) => DateFormat.yMMMMEEEEd().format(d);
String formatDateTime(int ms) => DateFormat.yMMMd().add_jm().format(_d(ms));

/// "5 minutes ago", "in 2 hours", "yesterday".
String relativeTime(int ms, [int? now]) {
  final n = now ?? nowMs();
  final diff = n - ms;
  final future = diff < 0;
  final mins = (diff.abs() / 60000).round();
  String s;
  if (mins < 1) return 'just now';
  if (mins < 60) {
    s = '$mins minute${mins == 1 ? '' : 's'}';
  } else if (mins < 60 * 24) {
    final h = (mins / 60).round();
    s = '$h hour${h == 1 ? '' : 's'}';
  } else {
    final d = (mins / (60 * 24)).round();
    if (d == 1) return future ? 'tomorrow' : 'yesterday';
    if (d > 6) return DateFormat.MMMd().format(_d(ms));
    s = '$d days';
  }
  return future ? 'in $s' : '$s ago';
}

String plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

/// A clock time that stays right when read later: "8:31 AM" today,
/// "yesterday 6:02 PM", or "Dec 10, 6:02 PM".
String clockTime(int ms, [int? now]) {
  final d = _d(ms);
  final today = _d(now ?? DateTime.now().millisecondsSinceEpoch);
  final day = DateTime(d.year, d.month, d.day);
  final t = DateTime(today.year, today.month, today.day);
  if (day == t) return formatTime(ms);
  if (day == t.subtract(const Duration(days: 1))) return 'yesterday ${formatTime(ms)}';
  return '${DateFormat.MMMd().format(d)}, ${formatTime(ms)}';
}
