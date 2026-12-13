// Quick station actions: put food down (or top off), see who came by, and pick up.
// Each asks when, so it can be logged after the fact.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/insights.dart';
import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'stations.dart';
import 'widgets.dart';

/// The station a pet was last seen at, to choose it again by default.
String? _lastStationFor(WidgetRef ref, String? petId, List<Station> stations) {
  if (petId == null) return null;
  final ids = {for (final s in stations) s.id};
  final visits = (ref.read(stationVisitsProvider).value ?? const <StationVisit>[]).where((v) => v.petId == petId && ids.contains(v.stationId)).toList()
    ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return visits.firstOrNull?.stationId;
}

/// Pets to offer at a station: its usual pets, then other outdoor pets.
List<Pet> _petsFor(List<Pet> pets, Station? station) {
  final usual = station?.petIdList.toSet() ?? const <String>{};
  return pets.where((p) => p.outdoor || usual.contains(p.id)).toList()
    ..sort((a, b) {
      final c = (usual.contains(a.id) ? 0 : 1) - (usual.contains(b.id) ? 0 : 1);
      return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
    });
}

Widget _stationChips(List<Station> stations, String? selected, ValueChanged<String> onSelected) => Wrap(
  spacing: 8,
  children: [for (final s in stations) ChoiceChip(label: Text(s.name), selected: s.id == selected, onSelected: (_) => onSelected(s.id))],
);

Widget _petChips(List<Pet> pets, Set<String> seen, void Function(void Function()) setLocal) => Wrap(
  spacing: 8,
  runSpacing: 4,
  children: [
    for (final p in pets)
      FilterChip(
        label: Text(p.name),
        selected: seen.contains(p.id),
        onSelected: (on) => setLocal(() => on ? seen.add(p.id) : seen.remove(p.id)),
      ),
  ],
);

void _undoNote(BuildContext context, String text, VoidCallback undo) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(duration: const Duration(seconds: 6), content: Text(text), action: SnackBarAction(label: 'Undo', onPressed: undo)));
}

/// Food put down or topped off at a station, and who was seen there.
Future<void> showStationPutDown(BuildContext context, WidgetRef ref, {String? stationId, String? petId}) async {
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  if (stations.isEmpty) {
    showMessage(context, 'Add a feeding station in Settings first.');
    return;
  }
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  var station = stationId ?? _lastStationFor(ref, petId, stations) ?? stations.first.id;
  final seen = <String>{?petId};
  int? when;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final choice = await showModalBottomSheet<(List<FoodType>, bool)>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final st = stations.where((s) => s.id == station).firstOrNull;
        final down = stationBowls(ref.read(stationFeedingsProvider).value ?? const [], station, when ?? nowMs());
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text('Put down food', style: Theme.of(c).textTheme.titleLarge),
              if (stations.length > 1) _stationChips(stations, station, (id) => setLocal(() => station = id)),
              Align(alignment: Alignment.centerLeft, child: DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v))),
              Text('Who was seen?', style: Theme.of(c).textTheme.titleSmall),
              _petChips(_petsFor(pets, st), seen, setLocal),
              const SizedBox(height: 4),
              FilledButton(onPressed: () => Navigator.pop(c, ([FoodType.wet, FoodType.dry], false)), child: const Text('🥫 + 🥣  Fresh wet + dry')),
              FilledButton.tonal(onPressed: () => Navigator.pop(c, ([FoodType.wet], false)), child: const Text('🥫  Fresh wet')),
              FilledButton.tonal(onPressed: () => Navigator.pop(c, ([FoodType.dry], false)), child: const Text('🥣  Fresh dry')),
              if (down.isNotEmpty)
                Row(
                  spacing: 8,
                  children: [
                    if (down.containsKey(FoodType.wet))
                      Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(c, ([FoodType.wet], true)), child: const Text('➕ Top off wet'))),
                    if (down.containsKey(FoodType.dry))
                      Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(c, ([FoodType.dry], true)), child: const Text('➕ Top off dry'))),
                  ],
                ),
              TextButton(
                onPressed: () => Navigator.pop(c, (const <FoodType>[], false)),
                child: const Text('More options (choose foods, how much is gone)'),
              ),
            ],
          ),
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return;
  final (types, topOff) = choice;
  if (types.isEmpty) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => StationFillScreen(stationId: station)));
    return;
  }
  final store = ref.read(storeProvider);
  final (fills, visits, arrivals) = store.stationPutDown(station, types, topOff: topOff, seenPetIds: seen, at: when);
  final name = stations.firstWhere((s) => s.id == station).name;
  final who = pets.where((p) => seen.contains(p.id)).map((p) => p.name).join(', ');
  _undoNote(
    context,
    '${topOff ? 'Topped off' : 'Put down'} ${types.map((t) => t.label.toLowerCase()).join(' + ')} at $name'
    '${who.isEmpty ? '' : ' · seen: $who'}',
    () {
      store.undo(Col.stationFeedings, fills.map((f) => f.id));
      store.undo(Col.stationVisits, visits.map((v) => v.id));
      store.undo(Col.presence, arrivals.map((a) => a.id));
    },
  );
}

/// Pets and other animals seen at a station between feedings.
Future<void> showSeenSheet(BuildContext context, WidgetRef ref, {String? stationId, String? petId}) async {
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  if (stations.isEmpty) {
    showMessage(context, 'Add a feeding station in Settings first.');
    return;
  }
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  var station = stationId ?? _lastStationFor(ref, petId, stations) ?? stations.first.id;
  final seen = <String>{?petId};
  final others = <Visitor>{};
  int? when;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final st = stations.where((s) => s.id == station).firstOrNull;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text('Seen at a station', style: Theme.of(c).textTheme.titleLarge),
              if (stations.length > 1) _stationChips(stations, station, (id) => setLocal(() => station = id)),
              DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v)),
              _petChips(_petsFor(pets, st), seen, setLocal),
              Text('Other visitors', style: Theme.of(c).textTheme.titleSmall),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final v in Visitor.values.where((v) => v != Visitor.pet))
                    FilterChip(
                      label: Text('${v.emoji} ${v.label}'),
                      selected: others.contains(v),
                      onSelected: (on) => setLocal(() => on ? others.add(v) : others.remove(v)),
                    ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                  FilledButton(onPressed: seen.isEmpty && others.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Save')),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
  if (saved != true || !context.mounted) return;
  final store = ref.read(storeProvider);
  final visits = store.stationSeen(station, petIds: seen, others: others, at: when);
  final name = stations.firstWhere((s) => s.id == station).name;
  _undoNote(context, 'Seen at $name: ${visits.map((v) => visitLabel(v, {for (final p in pets) p.id: p.name})).join(', ')}', () {
    store.undo(Col.stationVisits, visits.map((v) => v.id));
  });
}

/// Picking up the bowls at one or more stations: when, and how much was left of each food.
Future<void> showStationPickUp(BuildContext context, WidgetRef ref, List<Station> stations) async {
  final store = ref.read(storeProvider);
  final foods = {for (final f in ref.read(foodsProvider).value ?? const <Food>[]) f.id: f};
  int? when;
  final eaten = <String, Map<FoodType, int>>{};
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final at = when ?? nowMs();
        final fills = ref.read(stationFeedingsProvider).value ?? const <StationFeeding>[];
        final down = [for (final st in stations) (st, stationBowls(fills, st.id, at))].where((e) => e.$2.isNotEmpty).toList();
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
              for (final (st, bowls) in down) ...[
                if (stations.length > 1) Text(st.name, style: Theme.of(c).textTheme.titleMedium),
                for (final MapEntry(key: type, value: bowl) in bowls.entries)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text('${type.label} · ${foods[bowl.first.foodId]?.description ?? 'Food'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(
                        'Put down ${formatTime(bowl.first.timestamp)}${bowl.length > 1 ? ', topped off ${plural(bowl.length - 1, 'time')}' : ''}',
                        style: Theme.of(c).textTheme.bodySmall,
                      ),
                      LeftChips(
                        eaten: eaten[st.id]?[type] ?? notChecked,
                        onChanged: (q) => setLocal(() => eaten.putIfAbsent(st.id, () => {})[type] = q),
                      ),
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
  for (final st in stations.where((st) => store.lastFill(st.id, at).isNotEmpty)) {
    store.clearStations([st.id], time: at, eaten: eaten[st.id] ?? const {});
  }
  showMessage(context, '🧹 Picked up at ${formatTime(at)}. Tap it on the station to change.');
}
