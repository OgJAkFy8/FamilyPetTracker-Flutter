// Feeding stations: a bowl several animals share. Fill it now, and record who ate
// (pets, raccoons, possums, neighbor cats) later.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/insights.dart';
import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'feed.dart';
import 'quick.dart';
import 'station_sheets.dart';
import 'widgets.dart';

/// "🐾 Felix 👍" or "🦝 Raccoon".
String visitLabel(StationVisit v, Map<String, String> petNames) {
  final kind = Visitor.from(v.visitor);
  final who = kind == Visitor.pet ? '🐾 ${petNames[v.petId] ?? 'A pet'}' : '${kind.emoji} ${kind.label}';
  return who + (v.liked ? ' 👍' : '');
}

/// What's down at a station now: "Wet since 7:05 AM · Dry since 7:05 AM, topped off
/// 3:10 PM", or when it was last picked up.
String stationStatus(String stationId, List<StationFeeding> fills, Map<String, String> memberNames, int now) {
  final bowls = stationBowls(fills, stationId, now);
  if (bowls.isEmpty) {
    final last = fillsOf(stationId, fills).firstOrNull;
    if (last == null) return 'Nothing put down yet';
    final who = memberNames[last.first.memberId];
    return last.first.isCleared ? 'Empty · picked up ${clockTime(last.first.timestamp, now)}${who != null ? ' by $who' : ''}' : 'Empty';
  }
  return bowls.entries
      .map(
        (e) =>
            '${e.key.label} since ${clockTime(e.value.first.timestamp, now)}'
            '${e.value.length > 1 ? ', topped off ${clockTime(e.value.last.timestamp, now)}' : ''}',
      )
      .join(' · ');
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
          Text(stationStatus(stationId, ref.list(stationFeedingsProvider), memberNames, nowMs())),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showPutDown(context, ref, stationId: stationId),
                  icon: const Icon(Icons.restaurant),
                  label: const Text('Put down'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showSeenSheet(context, ref, stationId: stationId),
                  icon: const Icon(Icons.visibility),
                  label: const Text('Seen'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: store.lastFill(stationId, nowMs()).isEmpty ? null : () => showPickUp(context, ref, stationIds: [stationId]),
            icon: const Icon(Icons.cleaning_services_outlined),
            label: const Text('Picked up the bowls'),
          ),
          OutlinedButton(
            onPressed: () => showWater(context, ref, stationId: stationId),
            child: const EmojiText('$waterEmoji  Water'),
          ),
          TextButton(
            onPressed: () => open(StationFillScreen(stationId: stationId)),
            child: const Text('Fill with food details'),
          ),
          const SizedBox(height: 12),
          if (fills.isEmpty) const EmptyState('🥣', 'Nothing put down yet', 'Tap "Put down" when you put food out.'),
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
                                  '${fill.first.topOff ? 'Topped off · ' : ''}${formatDateTime(fill.first.timestamp)}',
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
                        EmojiText(
                          f.isWater
                              ? '$waterEmoji Water'
                              : '${FoodType.from(f.foodType).label}: ${foodNames[f.foodId] ?? 'Food'}'
                                    '${f.quartersEaten == notChecked ? '' : ' · ${quartersLabel(f.quartersEaten)} eaten'}',
                        ),
                      if (fill.first.notes.isNotEmpty) Text(fill.first.notes, style: Theme.of(context).textTheme.bodySmall),
                      Builder(
                        builder: (_) {
                          final eaters = visits.where((v) => v.feedingId == fill.first.feedingId).toList();
                          if (eaters.isEmpty) {
                            return Text('No one seen yet', style: Theme.of(context).textTheme.bodySmall);
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SectionLabel('Seen'),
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

/// The full feeding form for any bowl: chosen foods, portions, photos, how much of the
/// last food was eaten, who ate, and meds given with the feeding.
class StationFillScreen extends ConsumerStatefulWidget {
  const StationFillScreen({super.key, required this.stationId, this.eaters = const {}, this.medsPetId});
  final String stationId;
  final Set<String> eaters;

  /// Opened from a pet: offer that pet's bowls, and meds for it.
  final String? medsPetId;
  @override
  ConsumerState<StationFillScreen> createState() => _StationFillScreenState();
}

class _StationFillScreenState extends ConsumerState<StationFillScreen> {
  int? when;
  String? memberId;
  late String bowl;
  late final Set<String> eaters;
  final notes = TextEditingController();
  final dry = ServingForm(FoodType.dry);
  final wet = ServingForm(FoodType.wet);
  final meds = <MedForm>[];
  bool dryMeds = false;
  bool? water;
  final lastResults = <String, int>{};
  bool lastExpanded = true;
  bool prefilled = false;

  @override
  void initState() {
    super.initState();
    memberId = ref.read(currentMemberIdProvider);
    bowl = widget.stationId;
    eaters = {...widget.eaters};
  }

  @override
  void dispose() {
    notes.dispose();
    dry.dispose();
    wet.dispose();
    for (final m in meds) {
      m.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pets = ref.list(petsProvider)..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final stations = ref.list(stationsProvider);
    final petId = widget.medsPetId;
    final choices = petId != null ? bowlChoices(pets, stations, petId) : allBowls(pets, stations).where((s) => s.id == widget.stationId).toList();
    final station = allBowls(pets, stations).where((s) => s.id == bowl).firstOrNull;
    final private = isPrivateBowl(bowl, stations);
    final foods = ref.list(foodsProvider)..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final foodById = {for (final f in foods) f.id: f};
    final members = ref.list(membersProvider);
    ref.watch(stationFeedingsProvider);
    final last = ref.read(storeProvider).lastFill(bowl, when ?? nowMs());
    lastResults.removeWhere((id, _) => !last.any((f) => f.id == id));

    // Start with a serving open for each kind that's down, with the same food.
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
      if (!dry.enabled && !wet.enabled) {
        dry.enabled = true;
        // At a pet's own bowl, start with its usual dry food.
        final usual = foodById[pets.where((p) => p.id == petOfBowl(bowl)).firstOrNull?.usualDryFoodId];
        if (private && usual != null) dry.select(usual);
      }
    }

    final canSave =
        (dry.enabled || wet.enabled || lastResults.isNotEmpty || meds.isNotEmpty) &&
        (!dry.enabled || dry.isValid) &&
        (!wet.enabled || wet.isValid) &&
        meds.every((m) => m.isValid);
    final ownerName = pets.where((p) => p.id == petOfBowl(bowl)).firstOrNull?.name;

    return Scaffold(
      appBar: AppBar(title: Text(private && ownerName != null ? 'Feed $ownerName' : 'Fill ${station?.name ?? ''}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (choices.length > 1) ...[
            Wrap(
              spacing: 8,
              children: [
                for (final s in choices)
                  ChoiceChip(
                    label: Text(s.name),
                    selected: s.id == bowl,
                    onSelected: (_) => setState(() {
                      bowl = s.id;
                      lastResults.clear();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Labeled('When', DateTimeField(value: when, onChanged: (v) => setState(() => when = v))),
          const SizedBox(height: 16),
          if (last.isNotEmpty) ...[
            CollapsibleCard(
              muted: true,
              title: 'Last food put down',
              subtitle: 'Put down ${formatDateTime(last.first.timestamp)}',
              expanded: lastExpanded,
              onToggle: () => setState(() => lastExpanded = !lastExpanded),
              children: [
                const Text('How much is gone?'),
                for (final f in last.where((f) => !f.topOff))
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
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Text(
                      'Put in the bowl now',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: Theme.of(context).colorScheme.onPrimaryContainer, fontWeight: FontWeight.bold),
                    ),
                  ),
                  ServingCard(form: dry, foods: foods, onChanged: () => setState(() {})),
                  if (dry.enabled)
                    CheckboxListTile(
                      dense: true,
                      value: dryMeds,
                      onChanged: (v) => setState(() => dryMeds = v ?? false),
                      title: const Text('💊 Meds mixed into the dry'),
                    ),
                  ServingCard(form: wet, foods: foods, onChanged: () => setState(() {})),
                  if (petId != null)
                    MedsSection(
                      forms: meds,
                      knownNames: knownMedNames(ref, petId),
                      inFood: true,
                      title: '💊 Meds with this feeding',
                      subtitle: 'A pill or medicine mixed into the food',
                      onChanged: () => setState(() {}),
                    ),
                ],
              ),
            ),
          ),
          if (!private) ...[
            const SizedBox(height: 16),
            Labeled(
              'Who ate?',
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final p in pets.where(
                    (p) => p.outdoor || eaters.contains(p.id) || (station?.petIdList.contains(p.id) ?? false) || p.id == petOfBowl(bowl),
                  ))
                    FilterChip(
                      label: Text(p.name),
                      selected: eaters.contains(p.id),
                      onSelected: (on) => setState(() => on ? eaters.add(p.id) : eaters.remove(p.id)),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Labeled('Who put it down?', MemberPicker(members: members, selected: memberId, onChanged: (v) => setState(() => memberId = v))),
          const SizedBox(height: 16),
          TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()),
          ),
          WaterTooCheckbox(bowl: bowl, at: when, value: water, onChanged: (v) => setState(() => water = v)),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: canSave
                ? () {
                    final time = when ?? nowMs();
                    ref
                        .read(storeProvider)
                        .fillStation(
                          stationId: bowl,
                          lastFillResults: Map.of(lastResults),
                          servings: [
                            if (dry.isValid) dry.toServing(hasMeds: dryMeds),
                            if (wet.isValid) wet.toServing(),
                          ],
                          memberId: memberId,
                          notes: notes.text.trim(),
                          timestamp: time,
                          eaters: private ? {petOfBowl(bowl)!} : eaters,
                          meds: [
                            if (petId != null)
                              for (final m in meds) m.toDose(petId, memberId, time),
                          ],
                        );
                    if (water ?? waterIsDue(ref, bowl, when)) ref.read(storeProvider).putDown(bowl, [FoodType.water], at: time);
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
