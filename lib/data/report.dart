// A plain-text summary of one day, short enough to send as a text message.

import 'package:intl/intl.dart';

import '../util/format.dart';
import 'insights.dart';
import 'models.dart';

class ReportData {
  ReportData({
    required this.pets,
    required this.foods,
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
  final List<HealthEvent> health;
  final List<MedDose> meds;
  final List<PresenceEvent> presence;
  final List<Walk> walks;
  final List<Station> stations;
  final List<StationFeeding> fills;
  final List<StationVisit> visits;
  final List<Member> members;
}

/// The day [day] for one pet ([petId]), or for every pet. The summary is a few lines
/// per pet: fed, water, the litter box and sickness, walks and notes. [full] lists
/// every entry, grouped by pet and then the stations, or with [inOrder] as one list
/// in time order.
String dayReport(ReportData d, DateTime day, {String? petId, bool full = false, bool inOrder = false}) {
  final start = DateTime(day.year, day.month, day.day).millisecondsSinceEpoch;
  final end = DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch;
  bool inDay(int t) => t >= start && t < end;
  final dateLabel = DateFormat('EEE, MMM d').format(day);
  final foods = {for (final f in d.foods) f.id: f};
  final bowls = allBowls(d.pets, d.stations);
  final stationNames = {for (final s in bowls) s.id: s.name};
  final allFeedings = feedingsOf(d.fills, d.visits);
  final pets = petId == null ? ([...d.pets]..sort((a, b) => a.createdAt.compareTo(b.createdAt))) : d.pets.where((p) => p.id == petId).toList();

  // The food is a detail after the headline: "Fed wet and dry (Tuna, Chicken + Kibble)".
  String foodsOf(List<StationFeeding> g) {
    final names = [
      for (final m in g)
        if (isGenericFood(m.foodId))
          'brand not recorded'
        else if (foods[m.foodId] case final f?)
          '${f.name}${f.flavor.isNotEmpty ? ', ${f.flavor}' : ''}',
    ];
    if (names.isNotEmpty && names.every((n) => n == 'brand not recorded')) return ', brand not recorded';
    return names.isEmpty ? '' : ' (${names.join(' + ')})';
  }

  String note(String n) => n.trim().isEmpty ? '' : ' – ${n.trim()}';

  final out = <String>[];
  out.add(petId == null ? '🐾 Pet report · $dateLabel' : '🐾 ${pets.firstOrNull?.name ?? 'Pet'} · $dateLabel');

  if (!full) {
    // Each pet's day in a few lines: every feeding, what was picked up and how much
    // was left, the litter box and health counts, and any notes. A pet with nothing
    // logged that day is left out. Clock times, since the message is read later.
    String when(int t) => formatTime(t);
    var any = false;
    for (final pet in pets) {
      final own = bowlIdFor(pet.id);
      // "Fed wet 6:30 AM, topped off dry 2:10 PM"; at a station, "Put down wet and dry at Porch 7:05 AM".
      // "Clean water 7:00 AM, refilled 3:00 PM" at the pet's own bowl.
      final water = [
        for (final w in d.fills.where((f) => f.stationId == own && f.isWater && !f.isCleared && inDay(f.timestamp)).toList()
          ..sort((a, b) => a.timestamp.compareTo(b.timestamp)))
          '${w.topOff ? 'refilled' : 'clean water'} ${when(w.timestamp)}',
      ].join(', ').capitalizedFirst;
      final fed = [
        for (final f in feedingsFor(pet.id, allFeedings).where((f) => inDay(f.time)).toList().reversed)
          f.stationId == own
              ? '${f.label} ${when(f.time)}'
              : '${f.topOff ? f.label : f.label.replaceFirst('Fed', 'Put down')} at ${stationNames[f.stationId] ?? 'a station'} ${when(f.time)}',
      ].indexed.map((e) => e.$1 == 0 ? e.$2 : e.$2.replaceRange(0, 1, e.$2[0].toLowerCase())).join(', ');
      // Picked up on its own, or when fresh food replaced it.
      final taken = [
        for (final m in d.fills.where((f) => f.isCleared && f.stationId == own && inDay(f.timestamp))) (m.timestamp, pickupLabel(d.fills, m)),
        ...replacedLines(d.fills, own).where((e) => inDay(e.$1)),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      final pickups = [for (final (t, l) in taken) l.contains(':') ? l.replaceFirst(':', ' ${when(t)}:') : '$l ${when(t)}'];
      final events = d.health.where((h) => h.petId == pet.id && inDay(h.timestamp)).toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final counts = <HealthType, int>{};
      for (final h in events) {
        final t = HealthType.from(h.type);
        counts[t] = (counts[t] ?? 0) + h.count;
      }
      final sorted = counts.entries.toList()..sort((a, b) => a.key.index.compareTo(b.key.index));
      final notes = events.map((h) => h.notes.trim()).where((n) => n.isNotEmpty).toList();
      final meds = d.meds.where((m) => m.petId == pet.id && inDay(m.timestamp)).toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final walks = d.walks.where((w) => w.petId == pet.id && inDay(w.timestamp)).toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      // Notes from anything logged that day.
      final allNotes = [
        ...feedingsFor(pet.id, allFeedings).where((f) => inDay(f.time)).map((f) => f.first.notes),
        ...notes,
        ...walks.map((w) => w.notes),
      ].map((n) => n.trim()).where((n) => n.isNotEmpty).toList();
      // Fed, water, the litter box and sickness, walks, notes.
      final lines = [
        if (fed.isNotEmpty) '🍽️ $fed',
        for (final p in pickups) '🧹 $p',
        if (water.isNotEmpty) '$waterEmoji $water',
        if (sorted.isNotEmpty)
          ([...sorted]..sort((a, b) => _reportOrder(a.key).compareTo(_reportOrder(b.key)))).map((e) => '${e.key.emoji} ${e.key.label} ×${e.value}').join(', '),
        if (walks.isNotEmpty) '🦮 ${[for (final w in walks) ['Walk', walkSummary(w.minutes, w.meters), when(w.timestamp)].where((s) => s.isNotEmpty).join(' ')].join(', ')}',
        if (allNotes.isNotEmpty) '📝 ${allNotes.join(', ')}',
        for (final m in meds) '${m.label} ${when(m.timestamp)}',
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
            '${g.first.isWater ? waterEmoji : (g.first.topOff ? '➕' : '🍽️')} ${fedLabel(g.map((f) => f.foodType), topOff: g.first.topOff)} ${when(g.first.timestamp)}',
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

  final byTime = inOrder && petId == null;
  final merged = <(int, String)>[];
  for (final pet in pets) {
    final lines = <(int, String)>[];
    final feedings = feedingsFor(pet.id, allFeedings).where((f) => inDay(f.time)).toList();
    for (final f in feedings) {
      final at = f.stationId == bowlIdFor(pet.id) ? '' : ' at ${stationNames[f.stationId] ?? 'a station'}';
      final eaten = f.eaten;
      lines.add((f.time, '${f.topOff ? '➕' : '🍽️'} ${f.label}${foodsOf(f.servings)}$at${eaten.isEmpty ? '' : ', $eaten'}${note(f.first.notes)}'));
    }
    for (final m in d.fills.where((f) => f.isCleared && f.stationId == bowlIdFor(pet.id) && inDay(f.timestamp))) {
      lines.add((m.timestamp, '🧹 ${pickupLabel(d.fills, m)}'));
    }
    for (final (t, l) in replacedLines(d.fills, bowlIdFor(pet.id)).where((e) => inDay(e.$1))) {
      lines.add((t, '🧹 $l'));
    }
    for (final w in d.fills.where((f) => f.stationId == bowlIdFor(pet.id) && f.isWater && !f.isCleared && inDay(f.timestamp))) {
      lines.add((w.timestamp, '$waterEmoji ${fedLabel([w.foodType], topOff: w.topOff)}'));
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
      lines.add((w.timestamp, '🦮 Walk${walkSummary(w.minutes, w.meters).isEmpty ? '' : ', ${walkSummary(w.minutes, w.meters)}'}${note(w.notes)}'));
    }
    final fedVisits = {
      for (final f in feedings)
        for (final v in f.eaters) v.id,
    };
    for (final v in d.visits.where((v) => v.petId == pet.id && inDay(v.timestamp) && !fedVisits.contains(v.id))) {
      lines.add((v.timestamp, '👀 Seen at ${stationNames[v.stationId] ?? 'a station'}${v.liked ? ' 👍' : ''}'));
    }
    lines.sort((a, b) => a.$1.compareTo(b.$1));
    if (byTime) {
      merged.addAll([for (final (t, text) in lines) (t, '${pet.name}: $text')]);
      continue;
    }

    out.add('');
    if (petId == null) out.add(pet.name.toUpperCase());
    final sorted = counts.entries.toList()..sort((a, b) => a.key.index.compareTo(b.key.index));
    final summary = [if (feedings.isNotEmpty) 'Fed ${feedings.length}×', for (final e in sorted) '${e.key.emoji}${e.value}'];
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
    // Shared bowls only; a pet's own bowl is on the pet's lines.
    final shared = {for (final s in d.stations) s.id};
    for (final f in d.fills.where((f) => inDay(f.timestamp) && shared.contains(f.stationId))) {
      groups.putIfAbsent('${f.stationId}|${f.feedingId}', () => []).add(f);
    }
    for (final g in groups.values) {
      final name = stationNames[g.first.stationId] ?? 'A station';
      if (g.first.isCleared) {
        lines.add((g.first.timestamp, '🧹 $name: picked up'));
      } else {
        lines.add((
          g.first.timestamp,
          g.first.isWater
              ? '$waterEmoji $name: ${fedLabel([g.first.foodType], topOff: g.first.topOff).toLowerCase()}'
              : '🥣 $name: filled ${g.map((f) => '${FoodType.from(f.foodType).label.toLowerCase()}${f.quartersEaten >= 0 ? ' (${eatenLabel(f.quartersEaten)})' : ''}').join(' + ')}',
        ));
      }
    }
    for (final v in d.visits.where((v) => inDay(v.timestamp) && v.petId == null)) {
      final kind = Visitor.from(v.visitor);
      lines.add((v.timestamp, '${kind.emoji} ${kind.label} at ${stationNames[v.stationId] ?? 'a station'}'));
    }
    if (byTime) {
      merged.addAll(lines);
    } else if (lines.isNotEmpty) {
      lines.sort((a, b) => a.$1.compareTo(b.$1));
      out
        ..add('')
        ..add('STATIONS');
      for (final (t, text) in lines) {
        out.add('${formatTime(t)} $text');
      }
    }
  }
  if (byTime) {
    merged.sort((a, b) => a.$1.compareTo(b.$1));
    out.add('');
    if (merged.isEmpty) out.add('Nothing logged.');
    for (final (t, text) in merged) {
      out.add('${formatTime(t)} $text');
    }
  }
  return _plain(out.join('\n'));
}

/// Times come with a narrow no-break space before AM/PM; some phones show it as a box.
String _plain(String s) => s.replaceAll('\u202F', ' ');

int _reportOrder(HealthType t) => switch (t) {
  HealthType.poop => 0,
  HealthType.diarrhea => 1,
  HealthType.pee => 2,
  _ => 3 + t.index,
};

extension on String {
  String get capitalizedFirst => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
