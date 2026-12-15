// A pet's own dashboard: buttons to feed and log health, today's summary, what's
// coming up, the history, and favorite foods.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/insights.dart';
import '../data/models.dart';
import '../data/reminder_logic.dart';
import '../state.dart';
import '../util/format.dart';
import 'quick.dart';
import 'report.dart';
import 'pet_edit.dart';
import 'reminder_edit.dart';
import 'widgets.dart';

class _Entry {
  final int time;
  final String title, detail, notes;
  final String? photo, who;
  final String col;
  final Record record;
  _Entry(this.time, this.title, this.col, this.record, {this.detail = '', this.notes = '', this.photo, this.who});
}

class PetDetailScreen extends ConsumerStatefulWidget {
  const PetDetailScreen({super.key, required this.petId});
  final String petId;
  @override
  ConsumerState<PetDetailScreen> createState() => _PetDetailScreenState();
}

class _PetDetailScreenState extends ConsumerState<PetDetailScreen> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    final petId = widget.petId;
    final pet = ref.list(petsProvider).where((p) => p.id == petId).firstOrNull;
    if (pet == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
    final foods = ref.list(foodsProvider);
    final foodById = {for (final f in foods) f.id: f};
    final names = {for (final m in ref.list(membersProvider)) m.id: m.name};
    final meals = ref.list(mealsProvider).where((m) => m.petId == petId).toList();
    final health = ref.list(healthProvider).where((h) => h.petId == petId).toList();
    final presence = ref.list(presenceProvider).where((p) => p.petId == petId).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final meds = ref.list(medsProvider).where((d) => d.petId == petId).toList();
    final walks = ref.list(walksProvider).where((w) => w.petId == petId).toList();
    final stations = ref.list(stationsProvider);
    final visits = ref.list(stationVisitsProvider);
    final fills = ref.list(stationFeedingsProvider);
    final stationNames = {for (final s in stations) s.id: s.name};
    final feedings = {for (final m in meals) m.feedingId};
    // Fed at a station: shown on the meal, not again as a station visit.
    final stationMeals = stationMealsFor(petId, visits, fills, stations).where((sm) => !feedings.contains(sm.visit.feedingId)).toList();
    final fedAt = <String, List<String>>{};
    for (final v in visits.where((v) => v.petId == petId && v.feedingId != null && feedings.contains(v.feedingId))) {
      fedAt.putIfAbsent(v.feedingId!, () => []).add(stationNames[v.stationId] ?? 'a station');
    }
    final now = nowMs();
    final startOfToday = dateOnly(DateTime.now()).millisecondsSinceEpoch;

    final upcoming = [
      for (final r in ref.list(remindersProvider).where((r) => r.petId == petId))
        if (nextTrigger(r, now: now) case final at? when at < now + 7 * 24 * 3600 * 1000) (r, at),
    ]..sort((a, b) => a.$2.compareTo(b.$2));

    final timeline = <_Entry>[
      // One line per feeding ("Fed wet and dry"); the foods are the detail.
      for (final g in feedingsOf(meals))
        _Entry(
          g.first.timestamp,
          '${g.first.topOff ? '➕' : '🍽️'} ${fedLabel(g.map((m) => m.foodType), topOff: g.first.topOff)}${g.any((m) => m.liked) ? '  👍' : ''}${g.any((m) => m.hasMeds) ? '  💊' : ''}',
          Col.meals,
          g.first,
          detail: [
            for (final m in g)
              [
                [foodById[m.foodId]?.brand, foodById[m.foodId]?.description].where((s) => s != null && s.isNotEmpty).join(' · '),
                if (m.portion < 4) '${quartersLabel(m.portion)} serving',
              ].where((s) => s.isNotEmpty).join(', '),
            if (fedAt[g.first.feedingId] case final at?) 'At ${at.join(' and ')}',
          ].where((s) => s.isNotEmpty).join(' · '),
          photo: g.map((m) => m.photoPath).whereType<String>().firstOrNull,
          notes: g.first.notes,
          who: names[g.first.memberId],
        ),
      for (final m in meals.where((m) => m.pickedUpAt != null && !m.topOff))
        _Entry(
          m.pickedUpAt!,
          '🥣 Picked up ${FoodType.from(m.foodType).label.toLowerCase()}',
          Col.meals,
          m,
          detail: [
            m.quartersEaten >= 0 ? eatenLabel(m.quartersEaten).capitalized : 'Amount unknown',
            'put down ${clockTime(m.timestamp)}',
          ].join(' · '),
        ),
      for (final h in health)
        _Entry(
          h.timestamp,
          '${HealthType.from(h.type).emoji} ${HealthType.from(h.type).label}${h.count > 1 ? ' ×${h.count}' : ''}',
          Col.health,
          h,
          photo: h.photoPath,
          notes: h.notes,
          who: names[h.memberId],
        ),
      for (final d in meds) _Entry(d.timestamp, d.label, Col.meds, d, notes: d.notes, who: names[d.memberId]),
      for (final sm in stationMeals)
        _Entry(
          sm.visit.timestamp,
          '${sm.servings.isEmpty ? '👀 Seen' : '🥣 Ate'} at ${sm.stationName}${sm.visit.liked ? '  👍' : ''}',
          Col.stationVisits,
          sm.visit,
          detail: [
            sm.servings.map((f) => foodById[f.foodId]?.name).whereType<String>().toSet().join(' + '),
            if (sm.petsSharing > 1) 'shared with ${plural(sm.petsSharing - 1, 'other')}',
          ].where((s) => s.isNotEmpty).join(' · '),
        ),
      for (final w in walks) _Entry(w.timestamp, '🦮 Walk · ${walkSummary(w.minutes, w.meters)}', Col.walks, w, notes: w.notes, who: names[w.memberId]),
      for (final p in presence) _Entry(p.timestamp, p.arrived ? '🏠 Arrived' : '🌳 Left', Col.presence, p, notes: p.notes, who: names[p.memberId]),
    ]..sort((a, b) => b.time.compareTo(a.time));

    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(
        title: Text(pet.name),
        actions: [
          IconButton(tooltip: "Share ${pet.name}'s day", icon: const Icon(Icons.share), onPressed: () => showDayReport(context, ref, petId: petId)),
          IconButton(
            onPressed: () => open(PetEditScreen(petId: petId)),
            icon: const Icon(Icons.edit),
            tooltip: 'Edit pet',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              PetAvatar(pet, size: 72),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(pet.name, style: Theme.of(context).textTheme.headlineSmall),
                    Text(pet.species + (pet.outdoor ? ' · comes and goes' : ''), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    if (pet.outdoor) Text(presenceLine(presence.firstOrNull, now)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          QuickActions(pet: pet, onArrived: (t) => _askStation(pet, t)),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => open(ReminderEditScreen(initialPetId: petId)),
            icon: const Icon(Icons.notification_add),
            label: const Text('Add med or appointment reminder'),
          ),
          const SizedBox(height: 12),
          _todayCard(
            context,
            meals.where((m) => m.timestamp >= startOfToday).toList(),
            health.where((h) => h.timestamp >= startOfToday).toList(),
            meds.where((d) => d.timestamp >= startOfToday).toList(),
            names,
            now,
            walks: pet.walks ? walks.where((w) => w.timestamp >= startOfToday).toList() : null,
            atStations: pet.outdoor ? stationMeals.where((sm) => sm.visit.feedingId != null && sm.visit.timestamp >= startOfToday).toList() : const [],
          ),
          if (upcoming.isNotEmpty) ...[
            const SizedBox(height: 12),
            const SectionLabel('Coming up'),
            for (final (r, at) in upcoming)
              Card(
                child: ListTile(
                  leading: Text(ReminderKind.from(r.kind).emoji, style: const TextStyle(fontSize: 24)),
                  title: Text(r.title),
                  subtitle: Text(formatDateTime(at)),
                  onTap: () => open(ReminderEditScreen(reminderId: r.id)),
                ),
              ),
          ],
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('History')),
              ButtonSegment(value: 1, label: Text('Favorite foods')),
            ],
            selected: {tab},
            onSelectionChanged: (s) => setState(() => tab = s.first),
          ),
          const SizedBox(height: 12),
          if (tab == 0) ...[
            if (timeline.isEmpty) const EmptyState('📋', 'Nothing logged yet', 'Meals and health notes will show up here.'),
            for (final e in timeline) _entryCard(context, e),
          ] else
            ..._favorites(context, foodScores(petId, meals, stationMeals, foods)),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _todayCard(
    BuildContext context,
    List<Meal> meals,
    List<HealthEvent> health,
    List<MedDose> meds,
    Map<String, String> names,
    int now, {
    List<Walk>? walks,
    List<PetStationMeal> atStations = const [],
  }) {
    final feedings = meals.map((m) => m.feedingId ?? '${m.timestamp}').toSet().length;
    final last = meals.isEmpty ? null : meals.reduce((a, b) => a.timestamp > b.timestamp ? a : b);
    final counts = <HealthType, int>{};
    for (final h in health) {
      final t = HealthType.from(h.type);
      counts[t] = (counts[t] ?? 0) + h.count;
    }
    final sorted = counts.entries.toList()..sort((a, b) => a.key.index.compareTo(b.key.index));
    return Card(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            const SectionLabel('Today'),
            if (atStations.isNotEmpty)
              Text(
                '🍽️ At stations ${plural(atStations.length, 'time')} · last ${atStations.first.stationName} ${clockTime(atStations.first.visit.timestamp, now)}',
              ),
            if (atStations.isEmpty || meals.isNotEmpty)
            Text(
              last == null
                  ? '🍽️ Not fed yet today'
                  : '🍽️ Fed ${plural(feedings, 'time')} · last ${clockTime(last.timestamp, now)}${names[last.memberId] != null ? ' by ${names[last.memberId]}' : ''}',
            ),
            if (walks != null)
              Text(
                walks.isEmpty
                    ? '🦮 No walks yet today'
                    : '🦮 Walked ${plural(walks.length, 'time')} · ${walkSummary(walks.fold(0, (a, w) => a + w.minutes), walks.fold(0, (a, w) => a + w.meters))}',
              ),
            EmojiText(sorted.isEmpty ? 'No health notes today' : sorted.map((e) => '${e.key.emoji} ${e.key.label} ×${e.value}').join('   ')),
            for (final d in meds..sort((a, b) => a.timestamp.compareTo(b.timestamp)))
              Text('${d.label} · ${formatTime(d.timestamp)}${names[d.memberId] != null ? ' by ${names[d.memberId]}' : ''}'),
          ],
        ),
      ),
    );
  }

  Widget _entryCard(BuildContext context, _Entry e) {
    final photo = localPhoto(e.photo);
    final subtitle = [e.detail, formatDateTime(e.time) + (e.who != null ? ' · by ${e.who}' : '')].where((s) => s.isNotEmpty).join(' · ');
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: () => editEntry(context, ref, e.col, e.record),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (photo != null) ...[
                GestureDetector(
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => Dialog(child: Image.file(photo)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(photo, width: 64, height: 64, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(e.title, style: Theme.of(context).textTheme.titleSmall),
                    Text(subtitle, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    if (e.notes.isNotEmpty) Text(e.notes),
                  ],
                ),
              ),
              const Icon(Icons.edit_outlined, size: 18),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _favorites(BuildContext context, List<FoodScore> ranked) {
    if (ranked.isEmpty) {
      return const [EmptyState('⭐', 'No favorites yet', 'Log meals with a food name (scanning the barcode is easiest) and tap 👍 when they like it.')];
    }
    final plan = ranked.where((f) => f.timesServed >= 2 && f.score >= 0.6).take(3).toList();
    final avoid = ranked.where((f) => f.timesServed >= 2 && f.score < 0.3).toList();
    return [
      Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              const SectionLabel('Suggested eating plan'),
              if (plan.isEmpty)
                const Text('Keep logging. After a food has been served at least twice, the best ones show up here.')
              else ...[
                const Text('Rotate between these foods, which get the most thumbs-ups and get eaten the most:'),
                for (var i = 0; i < plan.length; i++)
                  Text(
                    '${i + 1}. ${plan[i].name}${plan[i].brand.isNotEmpty ? ' (${plan[i].brand})' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
              ],
              if (avoid.isNotEmpty) Text('Usually left uneaten: ${avoid.map((f) => f.name).join(', ')}', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      const SectionLabel('All foods, best first'),
      for (final f in ranked)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(f.name + (f.brand.isNotEmpty ? ' · ${f.brand}' : ''), style: Theme.of(context).textTheme.titleSmall),
                LinearProgressIndicator(value: f.score),
                Text(
                  '👍 ${f.timesLiked} of ${f.timesServed} meals (${(f.likedRatio * 100).round()}%) · '
                  '${f.avgQuarters != null ? 'usually eats ${quartersLabel(f.avgQuarters!.round())}' : 'bowl not checked yet'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
    ];
  }

  Future<void> _askStation(Pet pet, int time) async {
    final me = ref.read(currentMemberIdProvider);
    final store = ref.read(storeProvider);
    // If a station this pet uses has food down, ask whether they ate there.
    final fills = ref.read(stationFeedingsProvider).value ?? const [];
    final station = (ref.read(stationsProvider).value ?? const <Station>[]).where((s) {
      if (!s.petIdList.contains(pet.id)) return false;
      final last = store.lastFill(s.id, time);
      return last.isNotEmpty && last.any((f) => f.quartersEaten == notChecked) && fills.isNotEmpty;
    }).firstOrNull;
    if (station == null || !mounted) return;
    final answer = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Did ${pet.name} eat at ${station.name}?'),
        content: const Text('The bowl has food down. Record it now, or later from the station.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 0), child: const Text('No / not sure')),
          TextButton(onPressed: () => Navigator.pop(c, 1), child: const Text('Yes')),
          TextButton(onPressed: () => Navigator.pop(c, 2), child: const Text('Yes, and liked it 👍')),
        ],
      ),
    );
    if (answer == null || answer == 0) return;
    store.logStationVisits(station.id, [StationVisit(stationId: station.id, petId: pet.id, liked: answer == 2, memberId: me, timestamp: time)]);
  }
}

String presenceLine(PresenceEvent? e, int now) {
  if (e == null) return 'No arrivals logged yet';
  return e.arrived ? '🏠 Here since ${clockTime(e.timestamp, now)}' : '🌳 Away since ${clockTime(e.timestamp, now)}';
}

extension StringBits on String {
  String get capitalized => isEmpty ? this : this[0].toUpperCase() + substring(1);
  String ifEmpty(String other) => isEmpty ? other : this;
}
