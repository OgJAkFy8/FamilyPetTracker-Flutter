// Feeding stations: a bowl several animals share. Fill it now, and record who ate
// (pets, raccoons, possums, neighbor cats) later.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'feed.dart';
import 'quick.dart';
import 'widgets.dart';

/// "🐾 Felix 👍" or "🦝 Raccoon".
String visitLabel(StationVisit v, Map<String, String> petNames) {
  final kind = Visitor.from(v.visitor);
  final who = kind == Visitor.pet ? '🐾 ${petNames[v.petId] ?? 'A pet'}' : '${kind.emoji} ${kind.label}';
  return who + (v.liked ? ' 👍' : '');
}

/// "Filled 2 hours ago by Maya".
String stationStatus(List<StationFeeding> fill, Map<String, String> memberNames, int now) {
  if (fill.isEmpty) return 'Not filled yet';
  final who = memberNames[fill.first.memberId];
  if (fill.first.isCleared) return 'Empty · picked up ${relativeTime(fill.first.timestamp, now)}${who != null ? ' by $who' : ''}';
  return 'Filled ${relativeTime(fill.first.timestamp, now)}${who != null ? ' by $who' : ''}';
}

/// Fills of a station, newest first, each a list of its servings.
List<List<StationFeeding>> fillsOf(String stationId, List<StationFeeding> all) {
  final groups = <String, List<StationFeeding>>{};
  for (final f in all.where((f) => f.stationId == stationId)) {
    groups.putIfAbsent(f.feedingId, () => []).add(f);
  }
  return groups.values.toList()..sort((a, b) => b.first.timestamp.compareTo(a.first.timestamp));
}

class StationEditScreen extends ConsumerStatefulWidget {
  const StationEditScreen({super.key, this.stationId});
  final String? stationId;
  @override
  ConsumerState<StationEditScreen> createState() => _StationEditScreenState();
}

class _StationEditScreenState extends ConsumerState<StationEditScreen> {
  final name = TextEditingController();
  final notes = TextEditingController();
  Set<String> petIds = {};
  Station? existing;

  @override
  void initState() {
    super.initState();
    existing = (ref.read(stationsProvider).value ?? const <Station>[]).where((s) => s.id == widget.stationId).firstOrNull;
    final s = existing;
    if (s != null) {
      name.text = s.name;
      notes.text = s.notes;
      petIds = s.petIdList.toSet();
    }
  }

  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pets = ref.list(petsProvider);
    final s = existing;
    return Scaffold(
      appBar: AppBar(
        title: Text(s == null ? 'New feeding station' : 'Edit station'),
        actions: [
          if (s != null)
            IconButton(
              tooltip: 'Delete station',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await confirmDelete(context, '${s.name} and its history')) return;
                ref.read(storeProvider).deleteStation(s);
                if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('A bowl several animals eat from, like an outdoor feeding spot. Fill it now, and record who ate later.'),
          const SizedBox(height: 16),
          TextField(
            controller: name,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Name, e.g. Porch bowl', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Labeled(
            'Who usually eats here?',
            Wrap(
              spacing: 8,
              children: [
                for (final p in pets)
                  FilterChip(
                    label: Text(p.name),
                    selected: petIds.contains(p.id),
                    onSelected: (on) => setState(() => on ? petIds.add(p.id) : petIds.remove(p.id)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: name.text.trim().isEmpty
                ? null
                : () {
                    ref
                        .read(storeProvider)
                        .saveStation(
                          Station(id: existing?.id, name: name.text.trim(), petIds: petIds.join(','), notes: notes.text.trim(), createdAt: existing?.createdAt),
                        );
                    Navigator.pop(context);
                  },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class StationScreen extends ConsumerWidget {
  const StationScreen({super.key, required this.stationId});
  final String stationId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final station = ref.list(stationsProvider).where((s) => s.id == stationId).firstOrNull;
    if (station == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
    final pets = ref.list(petsProvider);
    final petNames = {for (final p in pets) p.id: p.name};
    final memberNames = {for (final m in ref.list(membersProvider)) m.id: m.name};
    final foodNames = {for (final f in ref.list(foodsProvider)) f.id: f.name};
    final fills = fillsOf(stationId, ref.list(stationFeedingsProvider));
    final visits = ref.list(stationVisitsProvider).where((v) => v.stationId == stationId).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final early = visits.where((v) => v.feedingId == null).toList();
    final usual = station.petIdList.map((id) => petNames[id]).whereType<String>().toList();
    final store = ref.read(storeProvider);
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(
        title: Text(station.name),
        actions: [
          IconButton(
            onPressed: () => open(StationEditScreen(stationId: stationId)),
            icon: const Icon(Icons.edit),
            tooltip: 'Edit station',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(station.name, style: Theme.of(context).textTheme.headlineSmall),
          if (usual.isNotEmpty) Text('Usually: ${usual.join(', ')}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          Text(stationStatus(fills.firstOrNull ?? const [], memberNames, nowMs())),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => open(StationFillScreen(stationId: stationId)),
                  icon: const Icon(Icons.restaurant),
                  label: const Text('Fill bowl'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showVisitDialog(context, ref, station),
                  icon: const Icon(Icons.visibility),
                  label: const Text('Who ate?'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: fills.isEmpty || fills.first.first.isCleared ? null : () => showStationPickUp(context, ref, [station]),
            icon: const Icon(Icons.cleaning_services_outlined),
            label: const Text('Picked up the bowls'),
          ),
          const SizedBox(height: 12),
          if (fills.isEmpty) const EmptyState('🥣', 'Not filled yet', 'Tap "Fill bowl" when you put food down.'),
          if (early.isNotEmpty)
            Text('Seen before any fill: ${early.map((v) => visitLabel(v, petNames)).join(', ')}', style: Theme.of(context).textTheme.bodySmall),
          for (final fill in fills)
            if (fill.first.isCleared)
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: ListTile(
                  leading: const Text('🧹', style: TextStyle(fontSize: 22)),
                  title: Text('Bowls picked up · ${formatDateTime(fill.first.timestamp)}'),
                  onTap: () => editEntry(context, ref, Col.stationFeedings, fill.first),
                  subtitle: memberNames[fill.first.memberId] == null ? null : Text('By ${memberNames[fill.first.memberId]}'),
                  trailing: IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: () => store.deleteStationFeeding(fill.first)),
                ),
              )
            else
              Card(
                color: identical(fill, fills.first) ? Theme.of(context).colorScheme.secondaryContainer : Theme.of(context).colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${identical(fill, fills.first) ? 'In the bowl now · ' : ''}${formatDateTime(fill.first.timestamp)}',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                if (memberNames[fill.first.memberId] != null)
                                  Text('Filled by ${memberNames[fill.first.memberId]}', style: Theme.of(context).textTheme.bodySmall),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Change time or notes',
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => editEntry(context, ref, Col.stationFeedings, fill.first),
                          ),
                          IconButton(
                            tooltip: 'Delete fill',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              if (!await confirmDelete(context, 'this fill')) return;
                              for (final f in fill) {
                                store.deleteStationFeeding(f);
                              }
                            },
                          ),
                        ],
                      ),
                      for (final f in fill)
                        Text(
                          '${FoodType.from(f.foodType).label}: ${foodNames[f.foodId] ?? 'Food'}'
                          '${f.quartersEaten == notChecked ? '' : ' · ${quartersLabel(f.quartersEaten)} eaten'}',
                        ),
                      if (fill.first.notes.isNotEmpty) Text(fill.first.notes, style: Theme.of(context).textTheme.bodySmall),
                      Builder(
                        builder: (_) {
                          final eaters = visits.where((v) => v.feedingId == fill.first.feedingId).toList();
                          if (eaters.isEmpty) {
                            return Text('No one recorded eating yet', style: Theme.of(context).textTheme.bodySmall);
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SectionLabel('Who ate'),
                              for (final v in eaters)
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${visitLabel(v, petNames)} · ${formatDateTime(v.timestamp)}'
                                        '${memberNames[v.memberId] != null ? ' · seen by ${memberNames[v.memberId]}' : ''}',
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Change time',
                                      icon: const Icon(Icons.edit_outlined, size: 20),
                                      onPressed: () => editEntry(context, ref, Col.stationVisits, v),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete visit',
                                      icon: const Icon(Icons.delete_outline, size: 20),
                                      onPressed: () async {
                                        if (await confirmDelete(context, 'this visit')) store.deleteStationVisit(v);
                                      },
                                    ),
                                  ],
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Picking up the bowls at one or more stations: when, and how much was left in each.
Future<void> showStationPickUp(BuildContext context, WidgetRef ref, List<Station> stations) async {
  final store = ref.read(storeProvider);
  final foods = {for (final f in ref.read(foodsProvider).value ?? const <Food>[]) f.id: f};
  int? when;
  final eaten = <String, int>{};
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final at = when ?? nowMs();
        final down = [for (final st in stations) (st, store.lastFill(st.id, at))].where((e) => e.$2.isNotEmpty).toList();
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(stations.length == 1 ? 'Picked up at ${stations.first.name}' : 'Picked up all the bowls', style: Theme.of(c).textTheme.titleLarge),
              Labeled('When', DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v))),
              if (down.isEmpty) const Text('No food was down at that time.'),
              for (final (st, fill) in down) ...[
                if (stations.length > 1) Text(st.name, style: Theme.of(c).textTheme.titleMedium),
                Text('Put down ${formatDateTime(fill.first.timestamp)}', style: Theme.of(c).textTheme.bodySmall),
                for (final f in fill)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text('${FoodType.from(f.foodType).label} · ${foods[f.foodId]?.description ?? 'Food'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      LeftChips(eaten: eaten[f.id] ?? f.quartersEaten, onChanged: (q) => setLocal(() => eaten[f.id] = q)),
                    ],
                  ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                  FilledButton(onPressed: down.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Save')),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
  if (saved != true || !context.mounted) return;
  final at = when ?? nowMs();
  final ids = stations.where((st) => store.lastFill(st.id, at).isNotEmpty).map((st) => st.id);
  store.clearStations(ids, time: at, eaten: eaten);
  showMessage(context, '🧹 Picked up at ${formatTime(at)}. Tap it on the station to change.');
}

/// Tap the pets and other animals seen eating, with a 👍 for pets who went for it.
Future<void> showVisitDialog(BuildContext context, WidgetRef ref, Station station) async {
  final pets = [...ref.read(petsProvider).value ?? const <Pet>[]]
    ..sort((a, b) => (station.petIdList.contains(a.id) ? 0 : 1).compareTo(station.petIdList.contains(b.id) ? 0 : 1));
  final chosen = <String, bool>{}; // pet id to liked
  final others = <Visitor>{};
  int? when;
  final saved = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => AlertDialog(
        title: Text('Who ate at ${station.name}?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final p in pets)
                Row(
                  children: [
                    Expanded(
                      child: FilterChip(
                        label: Text(p.name),
                        selected: chosen.containsKey(p.id),
                        onSelected: (on) => setLocal(() => on ? chosen[p.id] = false : chosen.remove(p.id)),
                      ),
                    ),
                    if (chosen.containsKey(p.id))
                      IconButton(
                        tooltip: '${p.name} liked it',
                        onPressed: () => setLocal(() => chosen[p.id] = !chosen[p.id]!),
                        icon: Icon(chosen[p.id]! ? Icons.thumb_up : Icons.thumb_up_outlined),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              Text('Other visitors', style: Theme.of(c).textTheme.titleSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (final v in Visitor.values.where((v) => v != Visitor.pet))
                    FilterChip(
                      label: Text('${v.emoji} ${v.label}'),
                      selected: others.contains(v),
                      onSelected: (on) => setLocal(() => on ? others.add(v) : others.remove(v)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: chosen.isEmpty && others.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    ),
  );
  if (saved != true) return;
  final time = when ?? nowMs();
  final me = ref.read(currentMemberIdProvider);
  ref.read(storeProvider).logStationVisits(station.id, [
    for (final e in chosen.entries) StationVisit(stationId: station.id, petId: e.key, liked: e.value, memberId: me, timestamp: time),
    for (final v in others) StationVisit(stationId: station.id, visitor: v.key, memberId: me, timestamp: time),
  ]);
}

class StationFillScreen extends ConsumerStatefulWidget {
  const StationFillScreen({super.key, required this.stationId});
  final String stationId;
  @override
  ConsumerState<StationFillScreen> createState() => _StationFillScreenState();
}

class _StationFillScreenState extends ConsumerState<StationFillScreen> {
  int? when;
  String? memberId;
  final notes = TextEditingController();
  final dry = ServingForm(FoodType.dry);
  final wet = ServingForm(FoodType.wet);
  final lastResults = <String, int>{};
  bool lastExpanded = true;
  bool prefilled = false;

  @override
  void initState() {
    super.initState();
    memberId = ref.read(currentMemberIdProvider);
  }

  @override
  void dispose() {
    notes.dispose();
    dry.dispose();
    wet.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final station = ref.list(stationsProvider).where((s) => s.id == widget.stationId).firstOrNull;
    final foods = ref.list(foodsProvider)..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final foodById = {for (final f in foods) f.id: f};
    final members = ref.list(membersProvider);
    ref.watch(stationFeedingsProvider);
    final last = ref.read(storeProvider).lastFill(widget.stationId, when ?? nowMs());
    lastResults.removeWhere((id, _) => !last.any((f) => f.id == id));

    if (!prefilled && ref.watch(stationFeedingsProvider).hasValue) {
      prefilled = true;
      for (final f in last) {
        final form = FoodType.from(f.foodType) == FoodType.wet ? wet : dry;
        final food = foodById[f.foodId];
        if (!form.enabled && food != null) {
          form.enabled = true;
          form.select(food);
        }
      }
      if (!dry.enabled && !wet.enabled) dry.enabled = true;
    }

    final canSave = (dry.enabled || wet.enabled || lastResults.isNotEmpty) && (!dry.enabled || dry.isValid) && (!wet.enabled || wet.isValid);

    return Scaffold(
      appBar: AppBar(title: Text('Fill ${station?.name ?? ''}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Labeled('When', DateTimeField(value: when, onChanged: (v) => setState(() => when = v))),
          const SizedBox(height: 16),
          if (last.isNotEmpty) ...[
            CollapsibleCard(
              title: 'Last fill',
              subtitle: 'Put down ${formatDateTime(last.first.timestamp)}',
              expanded: lastExpanded,
              onToggle: () => setState(() => lastExpanded = !lastExpanded),
              children: [
                const Text('How much is gone?'),
                for (final f in last)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${FoodType.from(f.foodType).label} · ${foodById[f.foodId]?.description ?? 'Food'}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      AmountAndLike(quarters: lastResults[f.id] ?? f.quartersEaten, liked: false, onQuarters: (q) => setState(() => lastResults[f.id] = q)),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Text('Put in the bowl now', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          ServingCard(form: dry, foods: foods, showTopOff: false, onChanged: () => setState(() {})),
          ServingCard(form: wet, foods: foods, showTopOff: false, onChanged: () => setState(() {})),
          const SizedBox(height: 16),
          Labeled('Who filled it?', MemberPicker(members: members, selected: memberId, onChanged: (v) => setState(() => memberId = v))),
          const SizedBox(height: 16),
          TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: canSave
                ? () {
                    ref
                        .read(storeProvider)
                        .fillStation(
                          stationId: widget.stationId,
                          lastFillResults: Map.of(lastResults),
                          servings: [dry, wet].where((f) => f.isValid).map((f) => f.toServing()).toList(),
                          memberId: memberId,
                          notes: notes.text.trim(),
                          timestamp: when ?? nowMs(),
                        );
                    Navigator.pop(context);
                  }
                : null,
            child: const Text('Save'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
