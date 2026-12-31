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
import 'station_sheets.dart';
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
    final health = ref.list(healthProvider);
    final presence = ref.list(presenceProvider);
    final visits = ref.list(stationVisitsProvider);
    final meds = ref.list(medsProvider);
    final walks = ref.list(walksProvider);
    final stations = ref.list(stationsProvider);
    final fills = ref.list(stationFeedingsProvider);
    final store = ref.read(storeProvider);
    // A pet's shared bowl shows on the pet's tile.
    final sharedStations = stations.where((s) => petOfBowl(s.id) == null).toList();
    final hours = ref.watch(fedWindowHoursProvider);
    final now = nowMs();
    final fedSince = now - hours * 3600 * 1000;
    final startOfToday = dateOnly(DateTime.now()).millisecondsSinceEpoch;
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    T? newest<T>(Iterable<T> xs, int Function(T) t) => xs.isEmpty ? null : xs.reduce((a, b) => t(a) >= t(b) ? a : b);

    // Today's activity, newest first.
    final activity = <(int, String, String?)>[];
    final bowls = allBowls(pets, stations);
    final bowlNames = {for (final b in bowls) b.id: b.name};
    String where(String bowlId) =>
        petOfBowl(bowlId) != null && !stations.any((s) => s.id == bowlId) ? (petNames[petOfBowl(bowlId)] ?? '?') : (bowlNames[bowlId] ?? 'A station');
    final feedings = feedingsOf(fills, visits);
    final eaterIds = <String>{};
    for (final f in feedings.where((f) => f.time >= startOfToday)) {
      eaterIds.addAll(f.eaters.map((v) => v.id));
      final who = petOfBowl(f.stationId) != null && !stations.any((s) => s.id == f.stationId) ? '' : f.eaters.map((v) => visitLabel(v, petNames)).join(', ');
      activity.add((f.time, '${where(f.stationId)}: ${f.label.toLowerCase()}${who.isEmpty ? '' : ' · $who'}', names[f.first.memberId]));
    }
    for (final m in fills.where((f) => f.isCleared && f.timestamp >= startOfToday)) {
      activity.add((m.timestamp, '${where(m.stationId)}: 🧹 ${pickupLabel(fills, m).toLowerCase()}', names[m.memberId]));
    }
    for (final w in fills.where((f) => f.isWater && !f.isCleared && f.timestamp >= startOfToday)) {
      activity.add((w.timestamp, '${where(w.stationId)}: $waterEmoji ${fedLabel([w.foodType], topOff: w.topOff).toLowerCase()}', names[w.memberId]));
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
      activity.add((w.timestamp, '${petNames[w.petId] ?? '?'}: ${['🦮 walk', walkSummary(w.minutes, w.meters)].where((s) => s.isNotEmpty).join(', ')}', names[w.memberId]));
    }
    for (final v in visits.where((v) => v.timestamp >= startOfToday && !eaterIds.contains(v.id))) {
      activity.add((v.timestamp, '${where(v.stationId)}: 👀 ${visitLabel(v, petNames)} seen', names[v.memberId]));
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
                    ate: lastAte(pet, fills, visits, bowls),
                    lastWater: newest(fills.where((f) => f.stationId == bowlIdFor(pet.id) && f.isWater && !f.isCleared), (f) => f.timestamp),
                    lastPresence: newest(presence.where((p) => p.petId == pet.id), (p) => p.timestamp),
                    healthToday: health.where((h) => h.petId == pet.id && h.timestamp >= startOfToday).toList(),
                    walksToday: walks.where((w) => w.petId == pet.id && w.timestamp >= startOfToday).length,
                    // Anything noted today, on one line.
                    notesToday: [
                      for (final h in health.where((h) => h.petId == pet.id && h.timestamp >= startOfToday)) h.notes,
                      for (final w in walks.where((w) => w.petId == pet.id && w.timestamp >= startOfToday)) w.notes,
                      for (final d in meds.where((d) => d.petId == pet.id && d.timestamp >= startOfToday)) d.notes,
                      for (final f in feedings.where((f) => f.time >= startOfToday && f.eaters.any((v) => v.petId == pet.id))) f.first.notes,
                    ].map((n) => n.trim()).where((n) => n.isNotEmpty).join(' · '),
                    // Fed recently: ate at its bowl or a station, or was seen at one.
                    recentlyFed: visits.any((v) => v.petId == pet.id && v.timestamp >= fedSince),
                    names: names,
                    now: now,
                    onTap: () => open(PetDetailScreen(petId: pet.id)),
                  ),
                if (sharedStations.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Expanded(child: SectionLabel('Feeding stations')),
                      TextButton.icon(
                        onPressed: () => showPickUp(context, ref),
                        icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                        label: const Text('Picked up all'),
                      ),
                    ],
                  ),
                  for (final st in sharedStations)
                    Builder(
                      builder: (_) {
                        // Who has come by since the food went down.
                        final down = store.lastFill(st.id, now);
                        final since = down.isEmpty ? null : down.first.timestamp;
                        final seenIds = <String>{};
                        final eaters = since == null
                            ? const <StationVisit>[]
                            : (visits.where((v) => v.stationId == st.id && v.timestamp >= since).toList()..sort((a, b) => a.timestamp.compareTo(b.timestamp)))
                                  .where((v) => seenIds.add(v.petId ?? v.visitor))
                                  .toList();
                        return _tile(
                          context,
                          avatar: CircleAvatar(radius: 24, child: const Text('🥣', style: TextStyle(fontSize: 24))),
                          title: st.name,
                          lines: [
                            stationStatus(st.id, fills, names, now),
                            if (eaters.isNotEmpty) 'Seen: ${eaters.map((v) => visitLabel(v, petNames)).join(', ')}',
                          ],
                          highlighted: fills.any((f) => f.stationId == st.id && !f.isCleared && f.timestamp >= fedSince),
                          onTap: () => open(StationScreen(stationId: st.id)),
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
                        Expanded(child: EmojiText(a.$2 + (a.$3 != null ? ' · ${a.$3}' : ''))),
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
    LastAte? ate,
    StationFeeding? lastWater,
    PresenceEvent? lastPresence,
    required List<HealthEvent> healthToday,
    required int walksToday,
    required String notesToday,
    required bool recentlyFed,
    required Map<String, String> names,
    required int now,
    required VoidCallback onTap,
  }) {
    final counts = <HealthType, int>{};
    for (final h in healthToday) {
      final t = HealthType.from(h.type);
      counts[t] = (counts[t] ?? 0) + h.count;
    }
    // Litter box first, then sickness, as in the report.
    int order(HealthType t) => switch (t) {
      HealthType.poop => 0,
      HealthType.diarrhea => 1,
      HealthType.pee => 2,
      _ => 3 + t.index,
    };
    final sorted = counts.entries.toList()..sort((a, b) => order(a.key).compareTo(order(b.key)));
    final today = [for (final e in sorted) '${e.key.emoji}×${e.value}', if (walksToday > 0) '🦮×$walksToday'];
    // What was done, not the cleanup: fed, watered, today's health, and notes.
    return _tile(
      context,
      avatar: PetAvatar(pet),
      title: pet.name,
      lines: [
        lastAteLine(ate, names, (t) => clockTime(t, now)),
        if (lastWater != null)
          '$waterEmoji ${lastWater.topOff ? 'Refilled water' : 'Watered'} ${clockTime(lastWater.timestamp, now)}'
              '${names[lastWater.memberId] != null ? ' by ${names[lastWater.memberId]}' : ''}',
        if (pet.outdoor) presenceLine(lastPresence, now),
        if (today.isNotEmpty) 'Today: ${today.join('  ')}',
        if (notesToday.isNotEmpty) '📝 $notesToday',
      ],
      highlighted: recentlyFed,
      onTap: onTap,
    );
  }

  /// Every tile on the front page looks the same, for a pet or a feeding station:
  /// shaded when fed recently.
  Widget _tile(
    BuildContext context, {
    required Widget avatar,
    required String title,
    required List<String> lines,
    required bool highlighted,
    required VoidCallback onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: highlighted ? scheme.primaryContainer : scheme.surfaceContainerHighest,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    for (final l in lines) EmojiText(l, maxLines: 1),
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
