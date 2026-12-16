// A plain-text summary of one day, short enough to send as a text message.

import 'package:intl/intl.dart';

import '../util/format.dart';
import 'insights.dart';
import 'models.dart';

class ReportData {
  ReportData({
    required this.pets,
    required this.foods,
    required this.meals,
    required this.health,
    required this.meds,
    required this.presence,
    required this.walks,
    required this.stations,
    required this.fills,
    required this.visits,
    this.members = const [],
  });
  final List<Pet> pets;
  final List<Food> foods;
  final List<Meal> meals;
  final List<HealthEvent> health;
  final List<MedDose> meds;
  final List<PresenceEvent> presence;
  final List<Walk> walks;
  final List<Station> stations;
  final List<StationFeeding> fills;
  final List<StationVisit> visits;
  final List<Member> members;
}

/// The day [day] for one pet ([petId]), or for every pet. The summary is what the
/// pet's Today card shows; [full] lists every entry, and the stations.
String dayReport(ReportData d, DateTime day, {String? petId, bool full = false}) {
  final start = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch;
  final end = DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch;
  bool inDay(int t) => t >= start && t < end;
  final dateLabel = DateFormat('EEE, MMM d').format(day);
  final foods = {for (final f in d.foods) f.id: f};
  final stationNames = {for (final s in d.stations) s.id: s.name};
  final pets = petId == null ? ([...d.pets]..sort((a, b) => a.createdAt.compareTo(b.createdAt))) : d.pets.where((p) => p.id == petId).toList();

  // The food is a detail after the headline: "Fed wet and dry (Tuna, Chicken + Kibble)".
  String foodsOf(List<Meal> g) {
    final names = [
      for (final m in g)
        if (foods[m.foodId] case final f?) '${f.name}${f.flavor.isNotEmpty ? ', ${f.flavor}' : ''}',
    ];
    return names.isEmpty ? '' : ' (${names.join(' + ')})';
  }

  String note(String n) => n.trim().isEmpty ? '' : ' – ${n.trim()}';

  final out = <String>[];
  out.add(petId == null ? '🐾 Pet report · $dateLabel' : '🐾 ${pets.firstOrNull?.name ?? 'Pet'} · $dateLabel');

  final memberNames = {for (final m in d.members) m.id: m.name};
  if (!full) {
    // What each pet's home tile shows, but only what happened that day: a pet with
    // nothing logged that day is left out. Clock times, since the message is read later.
    final asOf = end < nowMs() ? end - 1 : nowMs();
    String when(int t) => formatTime(t);
    T? newest<T>(Iterable<T> xs, int Function(T) t) => xs.isEmpty ? null : xs.reduce((a, b) => t(a) >= t(b) ? a : b);
    var any = false;
    for (final pet in pets) {
      final presence = newest(d.presence.where((p) => p.petId == pet.id && inDay(p.timestamp)), (p) => p.timestamp);
      final walk = newest(d.walks.where((w) => w.petId == pet.id && inDay(w.timestamp)), (w) => w.timestamp);
      final ate = lastAte(pet, d.meals, d.visits, d.stations, before: asOf);
      final counts = <HealthType, int>{};
      for (final h in d.health.where((h) => h.petId == pet.id && inDay(h.timestamp))) {
        final t = HealthType.from(h.type);
        counts[t] = (counts[t] ?? 0) + h.count;
      }
      final sorted = counts.entries.toList()..sort((a, b) => a.key.index.compareTo(b.key.index));
      final lines = [
        if (ate != null && inDay(ate.time)) lastAteLine(ate, memberNames, when),
        if (presence != null) presence.arrived ? '🏠 Arrived ${when(presence.timestamp)}' : '🌳 Left ${when(presence.timestamp)}',
        if (walk != null) '🦮 Walked ${when(walk.timestamp + walk.minutes * 60000)}',
        if (sorted.isNotEmpty) 'Today: ${sorted.map((e) => '${e.key.emoji}×${e.value}').join('  ')}',
      ];
      if (lines.isEmpty) continue;
      any = true;
      out.add('');
      if (petId == null) out.add(pet.name.toUpperCase());
      out.addAll(lines);
    }
    // Stations, on the household report: what was put down, picked up and seen that day.
    if (petId == null) {
      final petNames = {for (final p in d.pets) p.id: p.name};
      for (final st in d.stations) {
        final groups = <String, List<StationFeeding>>{};
        for (final f in d.fills.where((f) => f.stationId == st.id && inDay(f.timestamp))) {
          groups.putIfAbsent(f.feedingId, () => []).add(f);
        }
        final sortedGroups = groups.values.toList()..sort((a, b) => a.first.timestamp.compareTo(b.first.timestamp));
        final food = [
          for (final g in sortedGroups.where((g) => !g.first.isCleared))
            '${g.first.topOff ? '➕' : '🍽️'} ${fedLabel(g.map((f) => f.foodType), topOff: g.first.topOff)} ${when(g.first.timestamp)}',
        ];
        final pickups = [for (final g in sortedGroups.where((g) => g.first.isCleared)) when(g.first.timestamp)];
        final seen = <String>[];
        for (final v in d.visits.where((v) => v.stationId == st.id && inDay(v.timestamp)).toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp))) {
          final kind = Visitor.from(v.visitor);
          final who = kind == Visitor.pet ? (petNames[v.petId] ?? 'a pet') : '${kind.emoji} ${kind.label}';
          if (!seen.contains(who)) seen.add(who);
        }
        if (food.isEmpty && pickups.isEmpty && seen.isEmpty) continue;
        any = true;
        out
          ..add('')
          ..add(st.name.toUpperCase());
        if (food.isNotEmpty) out.add(food.join(' · '));
        if (pickups.isNotEmpty) out.add('🧹 Picked up ${pickups.join(', ')}');
        if (seen.isNotEmpty) out.add('👀 Seen: ${seen.join(', ')}');
      }
    }
    if (!any) out.addAll(['', 'Nothing logged.']);
    return _plain(out.join('\n'));
  }

  for (final pet in pets) {
    final lines = <(int, String)>[];
    final meals = d.meals.where((m) => m.petId == pet.id).toList();
    final fedAt = <String, Set<String>>{};
    for (final v in d.visits.where((v) => v.petId == pet.id && v.feedingId != null)) {
      fedAt.putIfAbsent(v.feedingId!, () => {}).add(stationNames[v.stationId] ?? 'a station');
    }
    final feedings = <String, List<Meal>>{};
    for (final m in meals.where((m) => inDay(m.timestamp))) {
      feedings.putIfAbsent(m.feedingId ?? m.id, () => []).add(m);
    }
    for (final g in feedings.values) {
      final at = fedAt[g.first.feedingId];
      lines.add((
        g.first.timestamp,
        '${g.first.topOff ? '➕' : '🍽️'} ${fedLabel(g.map((m) => m.foodType), topOff: g.first.topOff)}${foodsOf(g)}${at == null ? '' : ' at ${at.join(' and ')}'}${note(g.first.notes)}',
      ));
    }
    for (final m in meals.where((m) => m.pickedUpAt != null && !m.topOff && inDay(m.pickedUpAt!))) {
      lines.add((
        m.pickedUpAt!,
        '🥣 Picked up ${FoodType.from(m.foodType).label.toLowerCase()}${m.quartersEaten >= 0 ? ': ${eatenLabel(m.quartersEaten)}' : ''}',
      ));
    }
    final counts = <HealthType, int>{};
    for (final h in d.health.where((h) => h.petId == pet.id && inDay(h.timestamp))) {
      final t = HealthType.from(h.type);
      counts[t] = (counts[t] ?? 0) + h.count;
      lines.add((h.timestamp, '${t.emoji} ${t.label}${h.count > 1 ? ' ×${h.count}' : ''}${note(h.notes)}'));
    }
    for (final m in d.meds.where((m) => m.petId == pet.id && inDay(m.timestamp))) {
      lines.add((m.timestamp, '${m.label}${note(m.notes)}'));
    }
    for (final p in d.presence.where((p) => p.petId == pet.id && inDay(p.timestamp))) {
      lines.add((p.timestamp, '${p.arrived ? '🏠 Arrived' : '🌳 Left'}${note(p.notes)}'));
    }
    for (final w in d.walks.where((w) => w.petId == pet.id && inDay(w.timestamp))) {
      lines.add((w.timestamp, '🦮 Walk, ${walkSummary(w.minutes, w.meters)}${note(w.notes)}'));
    }
    final mealFeedings = {for (final m in meals) m.feedingId};
    for (final v in d.visits.where((v) => v.petId == pet.id && inDay(v.timestamp) && !mealFeedings.contains(v.feedingId))) {
      lines.add((v.timestamp, '🥣 Ate at ${stationNames[v.stationId] ?? 'a station'}${v.liked ? ' 👍' : ''}'));
    }
    lines.sort((a, b) => a.$1.compareTo(b.$1));

    out.add('');
    if (petId == null) out.add(pet.name.toUpperCase());
    final sorted = counts.entries.toList()..sort((a, b) => a.key.index.compareTo(b.key.index));
    final summary = [
      if (feedings.isNotEmpty) 'Fed ${feedings.length}×',
      for (final e in sorted) '${e.key.emoji}${e.value}',
    ];
    if (summary.isNotEmpty) out.add(summary.join('  '));
    if (lines.isEmpty) out.add('Nothing logged.');
    for (final (t, text) in lines) {
      out.add('${formatTime(t)} $text');
    }
  }

  // Stations, on the household report only.
  if (petId == null && d.stations.isNotEmpty) {
    final lines = <(int, String)>[];
    final groups = <String, List<StationFeeding>>{};
    for (final f in d.fills.where((f) => inDay(f.timestamp))) {
      groups.putIfAbsent('${f.stationId}|${f.feedingId}', () => []).add(f);
    }
    for (final g in groups.values) {
      final name = stationNames[g.first.stationId] ?? 'A station';
      if (g.first.isCleared) {
        lines.add((g.first.timestamp, '🧹 $name: picked up'));
      } else {
        lines.add((
          g.first.timestamp,
          '🥣 $name: filled ${g.map((f) => '${FoodType.from(f.foodType).label.toLowerCase()}${f.quartersEaten >= 0 ? ' (${eatenLabel(f.quartersEaten)})' : ''}').join(' + ')}',
        ));
      }
    }
    for (final v in d.visits.where((v) => inDay(v.timestamp) && v.petId == null)) {
      final kind = Visitor.from(v.visitor);
      lines.add((v.timestamp, '${kind.emoji} ${kind.label} at ${stationNames[v.stationId] ?? 'a station'}'));
    }
    if (lines.isNotEmpty) {
      lines.sort((a, b) => a.$1.compareTo(b.$1));
      out
        ..add('')
        ..add('STATIONS');
      for (final (t, text) in lines) {
        out.add('${formatTime(t)} $text');
      }
    }
  }
  return _plain(out.join('\n'));
}

/// Times come with a narrow no-break space before AM/PM; some phones show it as a box.
String _plain(String s) => s.replaceAll('\u202F', ' ');
