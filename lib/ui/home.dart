// The main dashboard: each pet's tile (shaded if fed recently), feeding stations, and
// today's activity.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/insights.dart';
import '../data/models.dart';
import '../data/reminder_logic.dart';
import '../state.dart';
import '../util/format.dart';
import 'pet_detail.dart';
import 'report.dart';
import 'stations.dart';
import 'widgets.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, required this.onOpenSettings});
  final VoidCallback onOpenSettings;
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Refresh times and the fed-recently shading once a minute.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pets = ref.list(petsProvider)..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final members = ref.list(membersProvider);
    final names = {for (final m in members) m.id: m.name};
    final petNames = {for (final p in pets) p.id: p.name};
    final current = members.where((m) => m.id == ref.watch(currentMemberIdProvider)).firstOrNull;
    final meals = ref.list(mealsProvider);
    final health = ref.list(healthProvider);
    final presence = ref.list(presenceProvider);
    final visits = ref.list(stationVisitsProvider);
    final meds = ref.list(medsProvider);
    final walks = ref.list(walksProvider);
    final stations = ref.list(stationsProvider);
    final fills = ref.list(stationFeedingsProvider);
    final foodNames = {for (final f in ref.list(foodsProvider)) f.id: f.name};
    final hours = ref.watch(fedWindowHoursProvider);
    final now = nowMs();
    final fedSince = now - hours * 3600 * 1000;
    final startOfToday = dateOnly(DateTime.now()).millisecondsSinceEpoch;
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    T? newest<T>(Iterable<T> xs, int Function(T) t) => xs.isEmpty ? null : xs.reduce((a, b) => t(a) >= t(b) ? a : b);

    // Today's activity, newest first.
    final activity = <(int, String, String?)>[];
    final todaysMeals = <String, List<Meal>>{};
    for (final m in meals.where((m) => m.timestamp >= startOfToday)) {
      todaysMeals.putIfAbsent('${m.petId}|${m.feedingId ?? m.timestamp}', () => []).add(m);
    }
    final stationNames = {for (final s in stations) s.id: s.name};
    // Where each feeding happened, for pets fed at a station.
    final fedAt = <String, List<String>>{};
    for (final v in visits) {
      if (v.feedingId != null) fedAt.putIfAbsent('${v.petId}|${v.feedingId}', () => []).add(stationNames[v.stationId] ?? 'a station');
    }
    for (final g in todaysMeals.values) {
      final where = fedAt['${g.first.petId}|${g.first.feedingId}'];
      activity.add((
        g.first.timestamp,
        '${petNames[g.first.petId] ?? '?'}: ${g.first.topOff ? 'topped off' : 'fed'} ${g.map((m) => foodNames[m.foodId] ?? FoodType.from(m.foodType).label.toLowerCase()).join(' + ')}'
            '${where == null ? '' : ' at ${where.join(' and ')}'}',
        names[g.first.memberId],
      ));
    }
    for (final h in health.where((h) => h.timestamp >= startOfToday)) {
      final t = HealthType.from(h.type);
      activity.add((h.timestamp, '${petNames[h.petId] ?? '?'}: ${t.emoji} ${t.label.toLowerCase()}${h.count > 1 ? ' ×${h.count}' : ''}', names[h.memberId]));
    }
    for (final p in presence.where((p) => p.timestamp >= startOfToday)) {
      activity.add((p.timestamp, '${petNames[p.petId] ?? '?'}: ${p.arrived ? '🏠 arrived' : '🌳 left'}', names[p.memberId]));
    }
    for (final d in meds.where((d) => d.timestamp >= startOfToday)) {
      activity.add((d.timestamp, '${petNames[d.petId] ?? '?'}: ${d.label}', names[d.memberId]));
    }
    for (final w in walks.where((w) => w.timestamp >= startOfToday)) {
      activity.add((w.timestamp, '${petNames[w.petId] ?? '?'}: 🦮 walk, ${walkSummary(w.minutes, w.meters)}', names[w.memberId]));
    }
    final mealFeedings = {for (final m in meals) '${m.petId}|${m.feedingId}'};
    for (final v in visits.where((v) => v.timestamp >= startOfToday && !mealFeedings.contains('${v.petId}|${v.feedingId}'))) {
      activity.add((v.timestamp, '${stationNames[v.stationId] ?? 'A station'}: ${visitLabel(v, petNames)} ate', names[v.memberId]));
    }
    activity.sort((a, b) => b.$1.compareTo(a.$1));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pet Tracker'),
        actions: [
          IconButton(tooltip: "Share today's report", icon: const Icon(Icons.share), onPressed: () => showDayReport(context, ref)),
          TextButton.icon(onPressed: widget.onOpenSettings, icon: const Icon(Icons.person), label: Text(current?.name ?? 'Who are you?')),
        ],
      ),
      body: pets.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const EmptyState('🐾', 'No pets yet', 'Add your cats, dogs, and other animals in Settings.'),
                  TextButton(onPressed: widget.onOpenSettings, child: const Text('Open Settings')),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(formatFullDate(DateTime.now()), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 12),
                const SectionLabel('Pets'),
                for (final pet in pets)
                  _petTile(
                    context,
                    pet,
                    lastMeal: newest(meals.where((m) => m.petId == pet.id), (m) => m.timestamp),
                    lastPresence: newest(presence.where((p) => p.petId == pet.id), (p) => p.timestamp),
                    lastWalk: newest(walks.where((w) => w.petId == pet.id), (w) => w.timestamp),
                    bowlSince: bowlsDown(meals.where((m) => m.petId == pet.id), now).values.map((b) => b.first.timestamp).fold<int?>(
                      null,
                      (a, t) => a == null || t < a ? t : a,
                    ),
                    healthToday: health.where((h) => h.petId == pet.id && h.timestamp >= startOfToday).toList(),
                    // Fed recently: a meal, or seen eating at a feeding station.
                    recentlyFed:
                        meals.any((m) => m.petId == pet.id && m.timestamp >= fedSince) || visits.any((v) => v.petId == pet.id && v.timestamp >= fedSince),
                    names: names,
                    now: now,
                    onTap: () => open(PetDetailScreen(petId: pet.id)),
                  ),
                if (stations.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(child: SectionLabel('Feeding stations')),
                      if (stations.length > 1)
                        TextButton.icon(
                          onPressed: () => showStationPickUp(context, ref, stations),
                          icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                          label: const Text('Picked up all'),
                        ),
                    ],
                  ),
                  for (final st in stations)
                    Builder(
                      builder: (_) {
                        final fill = fillsOf(st.id, fills).firstOrNull ?? const <StationFeeding>[];
                        final eaters = fill.isEmpty
                            ? const <StationVisit>[]
                            : visits.where((v) => v.stationId == st.id && v.feedingId == fill.first.feedingId).toList();
                        return Card(
                          child: ListTile(
                            title: Text('🥣 ${st.name}', style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              [
                                stationStatus(fill, names, now),
                                if (eaters.isNotEmpty) 'Ate: ${eaters.map((v) => visitLabel(v, petNames)).join(', ')}',
                              ].join('\n'),
                            ),
                            onTap: () => open(StationScreen(stationId: st.id)),
                          ),
                        );
                      },
                    ),
                ],
                const SizedBox(height: 12),
                const SectionLabel("Today's activity"),
                const SizedBox(height: 4),
                if (activity.isEmpty) Text('Nothing logged yet today.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                for (final a in activity.take(12))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: 76, child: Text(formatTime(a.$1), style: Theme.of(context).textTheme.bodySmall)),
                        Expanded(child: Text(a.$2 + (a.$3 != null ? ' · ${a.$3}' : ''))),
                      ],
                    ),
                  ),
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  Widget _petTile(
    BuildContext context,
    Pet pet, {
    Meal? lastMeal,
    PresenceEvent? lastPresence,
    Walk? lastWalk,
    int? bowlSince,
    required List<HealthEvent> healthToday,
    required bool recentlyFed,
    required Map<String, String> names,
    required int now,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final counts = <HealthType, int>{};
    for (final h in healthToday) {
      final t = HealthType.from(h.type);
      counts[t] = (counts[t] ?? 0) + h.count;
    }
    final sorted = counts.entries.toList()..sort((a, b) => a.key.index.compareTo(b.key.index));
    return Card(
      color: recentlyFed ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              PetAvatar(pet),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(pet.name, style: Theme.of(context).textTheme.titleLarge),
                    Text(
                      lastMeal == null
                          ? '🍽️ No meals logged yet'
                          : '🍽️ Fed ${relativeTime(lastMeal.timestamp, now)}'
                                '${names[lastMeal.memberId] != null ? ' by ${names[lastMeal.memberId]}' : ''}'
                                '${lastMeal.quartersEaten >= 0 ? ' · ${eatenLabel(lastMeal.quartersEaten)}' : ''}',
                    ),
                    if (bowlSince != null) Text('🥣 Bowl down since ${formatTime(bowlSince)}'),
                    if (pet.outdoor) Text(presenceLine(lastPresence, now)),
                    if (pet.walks)
                      Text(lastWalk == null ? '🦮 No walks logged yet' : '🦮 Walked ${relativeTime(lastWalk.timestamp + lastWalk.minutes * 60000, now)}'),
                    if (sorted.isNotEmpty) Text('Today: ${sorted.map((e) => '${e.key.emoji}×${e.value}').join('  ')}'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
