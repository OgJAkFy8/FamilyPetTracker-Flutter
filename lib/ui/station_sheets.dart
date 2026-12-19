// Quick bowl actions: put food down (or top off), see who came by, and pick up. They
// work the same for a pet's own bowl and a shared feeding station. Each asks when, so
// it can be logged after the fact.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/insights.dart';
import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'foods.dart';
import 'quick.dart';
import 'stations.dart';
import 'widgets.dart';

/// Bowls to offer: the pet's own bowl first, then the shared stations. Without a pet,
/// just the shared ones.
List<Station> bowlChoices(List<Pet> pets, List<Station> stations, String? petId) {
  final shared = {for (final s in stations) s.id};
  final own = petId == null ? null : bowlIdFor(petId);
  return allBowls(pets, stations).where((s) => shared.contains(s.id) || s.id == own).toList()..sort((a, b) => (a.id == own ? 0 : 1) - (b.id == own ? 0 : 1));
}

/// A pet's own bowl that nobody else eats from: who ate is always that pet.
bool isPrivateBowl(String bowlId, List<Station> stations) => petOfBowl(bowlId) != null && !stations.any((s) => s.id == bowlId);

/// Pets to offer at a bowl: its usual pets (and its owner, for a shared pet bowl),
/// then other outdoor pets.
List<Pet> _petsFor(List<Pet> pets, Station? station, String? petId) {
  final usual = {...?station?.petIdList, ?petOfBowl(station?.id ?? ''), ?petId};
  return pets.where((p) => p.outdoor || usual.contains(p.id)).toList()..sort((a, b) {
    final c = (usual.contains(a.id) ? 0 : 1) - (usual.contains(b.id) ? 0 : 1);
    return c != 0 ? c : a.createdAt.compareTo(b.createdAt);
  });
}

Widget _bowlChips(List<Station> bowls, String? selected, ValueChanged<String> onSelected) => Wrap(
  spacing: 8,
  children: [for (final s in bowls) ChoiceChip(label: Text(s.name), selected: s.id == selected, onSelected: (_) => onSelected(s.id))],
);

Widget _petChips(List<Pet> pets, Set<String> seen, void Function(void Function()) setLocal) => Wrap(
  spacing: 8,
  runSpacing: 4,
  children: [
    for (final p in pets)
      FilterChip(label: Text(p.name), selected: seen.contains(p.id), onSelected: (on) => setLocal(() => on ? seen.add(p.id) : seen.remove(p.id))),
  ],
);

void _undoNote(BuildContext context, String text, VoidCallback undo) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 6),
      content: EmojiText(text),
      action: SnackBarAction(label: 'Undo', onPressed: undo),
    ),
  );
}

String _bowlName(String bowlId, List<Station> bowls) => bowls.where((s) => s.id == bowlId).firstOrNull?.name ?? 'the bowl';

/// Food put down or topped off at a bowl, and who ate.
Future<void> showPutDown(BuildContext context, WidgetRef ref, {String? stationId, String? petId}) async {
  final store = ref.read(storeProvider);
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  final bowls = stationId != null ? allBowls(pets, stations).where((s) => s.id == stationId).toList() : bowlChoices(pets, stations, petId);
  if (bowls.isEmpty) {
    showMessage(context, 'Add a pet or a feeding station in Settings first.');
    return;
  }
  final foods = {for (final f in ref.read(foodsProvider).value ?? const <Food>[]) f.id: f};
  var bowl = stationId ?? (petId != null ? store.lastBowlFor(petId) : bowls.first.id);
  if (!bowls.any((s) => s.id == bowl)) bowl = bowls.first.id;
  final seen = <String>{?petId, ?petOfBowl(bowl)};
  final left = <FoodType, int>{};
  var meds = false;
  bool? water;
  int? when;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final choice = await showModalBottomSheet<(List<FoodType>, bool, String)>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final st = bowls.where((s) => s.id == bowl).firstOrNull;
        // Food only: water has its own button.
        final down = stationBowls(ref.read(stationFeedingsProvider).value ?? const [], bowl, when ?? nowMs())..remove(FoodType.water);
        final private = isPrivateBowl(bowl, stations);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text(
                private ? 'Put down for ${pets.where((p) => p.id == petOfBowl(bowl)).firstOrNull?.name ?? ''}' : 'Put down food',
                style: Theme.of(c).textTheme.titleLarge,
              ),
              if (bowls.length > 1) _bowlChips(bowls, bowl, (id) => setLocal(() => bowl = id)),
              Align(
                alignment: Alignment.centerLeft,
                child: DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v)),
              ),
              if (!private) ...[Text('Who ate?', style: Theme.of(c).textTheme.titleSmall), _petChips(_petsFor(pets, st, petId), seen, setLocal)],
              // A fresh bowl replaces the one that's down: say how much was left of it.
              // Shared stations just record that food went down.
              if (private)
                for (final MapEntry(key: type, value: b) in down.entries)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        'Last ${type.label.toLowerCase()} (${foods[b.first.foodId]?.name ?? 'put down'} ${clockTime(b.first.timestamp)}): how much is left?',
                        style: Theme.of(c).textTheme.bodySmall,
                      ),
                      LeftChips(eaten: left[type] ?? notChecked, onChanged: (q) => setLocal(() => left[type] = q)),
                    ],
                  ),
              if (private)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: meds,
                  onChanged: (v) => setLocal(() => meds = v ?? false),
                  title: const Text('💊 Meds mixed into the dry'),
                ),
              WaterTooCheckbox(bowl: bowl, at: when, value: water, onChanged: (v) => setLocal(() => water = v)),
              FilledButton(
                onPressed: () => Navigator.pop(c, ([FoodType.wet, FoodType.dry], false, '')),
                child: Text(private ? '🥫 + 🥣  Fresh wet + dry' : '🥫 + 🥣  Put down wet & dry'),
              ),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: FilledButton.tonal(onPressed: () => Navigator.pop(c, ([FoodType.wet], false, '')), child: const Text('🥫  Fresh wet')),
                  ),
                  Expanded(
                    child: FilledButton.tonal(onPressed: () => Navigator.pop(c, ([FoodType.dry], false, '')), child: const Text('🥣  Fresh dry')),
                  ),
                ],
              ),
              if (down.isNotEmpty)
                Row(
                  spacing: 8,
                  children: [
                    if (down.containsKey(FoodType.wet))
                      Expanded(
                        child: OutlinedButton(onPressed: () => Navigator.pop(c, ([FoodType.wet], true, '')), child: const Text('➕ Top off wet')),
                      ),
                    if (down.containsKey(FoodType.dry))
                      Expanded(
                        child: OutlinedButton(onPressed: () => Navigator.pop(c, ([FoodType.dry], true, '')), child: const Text('➕ Top off dry')),
                      ),
                  ],
                ),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(c, (const <FoodType>[], false, 'scan')),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Scan a new food'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, (const <FoodType>[], false, 'more')),
                child: const Text('More options (foods, portions, meds, notes)'),
              ),
            ],
          ),
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return;
  var (types, topOff, extra) = choice;
  final eaters = isPrivateBowl(bowl, stations) ? {petOfBowl(bowl)!} : seen;
  if (extra == 'more') {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StationFillScreen(stationId: bowl, eaters: eaters, medsPetId: petId),
      ),
    );
    return;
  }
  var foodIds = const <FoodType, String>{};
  if (extra == 'scan') {
    final picked = await scanAndConfirmFood(context, ref);
    if (picked == null || !context.mounted) return;
    types = [picked.$2];
    foodIds = {picked.$2: picked.$1.id};
  }
  final (fills, visits, arrivals) = store.putDown(
    bowl,
    types,
    topOff: topOff,
    eaters: eaters,
    at: when,
    dryHasMeds: meds,
    lastEaten: topOff
        ? const {}
        : {
            for (final t in types)
              if (left[t] != null) t: left[t]!,
          },
    foodIds: foodIds,
  );
  final private = isPrivateBowl(bowl, stations);
  final who = private ? '' : pets.where((p) => eaters.contains(p.id)).map((p) => p.name).join(', ');
  final watered = (water ?? waterIsDue(ref, bowl, when)) ? store.putDown(bowl, [FoodType.water], at: fills.first.timestamp).$1 : const <StationFeeding>[];
  _undoNote(
    context,
    '🍽️ ${fedLabel(types.map((t) => t.key), topOff: topOff)}${private ? '' : ' at ${_bowlName(bowl, bowls)}'} ${formatTime(fills.first.timestamp)}'
    '${who.isEmpty ? '' : ' · $who'}'
    '${watered.isEmpty ? '' : '\n$waterEmoji Clean water'}'
    '${arrivals.isEmpty ? '' : '\n🏠 Arrived ${formatTime(arrivals.first.timestamp)}'}',
    () {
      store.undo(Col.stationFeedings, [...fills, ...watered].map((f) => f.id));
      store.undo(Col.stationVisits, visits.map((v) => v.id));
      store.undo(Col.presence, arrivals.map((a) => a.id));
    },
  );
}

/// Pets and other animals seen at a bowl between feedings.
Future<void> showSeenSheet(BuildContext context, WidgetRef ref, {String? stationId, String? petId}) async {
  final store = ref.read(storeProvider);
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  final bowls = stationId != null ? allBowls(pets, stations).where((s) => s.id == stationId).toList() : bowlChoices(pets, stations, null);
  if (bowls.isEmpty) {
    showMessage(context, 'Add a feeding station in Settings first.');
    return;
  }
  var bowl = stationId ?? (petId != null ? store.lastBowlFor(petId) : bowls.first.id);
  if (!bowls.any((s) => s.id == bowl)) bowl = bowls.first.id;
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
        final st = bowls.where((s) => s.id == bowl).firstOrNull;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Text(bowls.length == 1 ? 'Seen at ${bowls.first.name}' : 'Seen at a station', style: Theme.of(c).textTheme.titleLarge),
              if (bowls.length > 1) _bowlChips(bowls, bowl, (id) => setLocal(() => bowl = id)),
              DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v)),
              _petChips(_petsFor(pets, st, petId), seen, setLocal),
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
  final visits = store.stationSeen(bowl, petIds: seen, others: others, at: when);
  _undoNote(context, 'Seen at ${_bowlName(bowl, bowls)}: ${visits.map((v) => visitLabel(v, {for (final p in pets) p.id: p.name})).join(', ')}', () {
    store.undo(Col.stationVisits, visits.map((v) => v.id));
  });
}

/// Picking up bowls: when, which, and how much was left of each food. With [stationIds],
/// just those bowls; for a pet, its own bowl and the stations; otherwise every bowl.
/// The pet's own bowl is ticked; for an outdoor pet or no pet, every bowl is.
Future<void> showPickUp(BuildContext context, WidgetRef ref, {String? petId, List<String>? stationIds}) async {
  final store = ref.read(storeProvider);
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  final pet = pets.where((p) => p.id == petId).firstOrNull;
  final all = allBowls(pets, stations);
  final bowls = stationIds != null ? all.where((s) => stationIds.contains(s.id)).toList() : (petId != null ? bowlChoices(pets, stations, petId) : all);
  final foods = {for (final f in ref.read(foodsProvider).value ?? const <Food>[]) f.id: f};
  bool tickedByDefault(String bowlId) => pet == null || pet.outdoor || bowlId == bowlIdFor(pet.id) || stationIds != null;
  int? when;
  final eaten = <String, Map<FoodType, int>>{};
  final unticked = <String>{};
  final ticked = <String>{};
  bool isTicked(String bowlId, FoodType t) => ticked.contains('$bowlId|${t.key}') || (tickedByDefault(bowlId) && !unticked.contains('$bowlId|${t.key}'));
  if (bowls.every((b) => store.lastFill(b.id, nowMs()).isEmpty)) {
    showMessage(context, 'No food is down. Use Put down first; you can set an earlier time there.');
    return;
  }
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final at = when ?? nowMs();
        final fills = ref.read(stationFeedingsProvider).value ?? const <StationFeeding>[];
        // Food only: water is picked up from its own button.
        final down = [for (final st in bowls) (st, stationBowls(fills, st.id, at)..remove(FoodType.water))].where((e) => e.$2.isNotEmpty).toList();
        final any = down.any((e) => e.$2.keys.any((t) => isTicked(e.$1.id, t)));
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Text(down.length == 1 ? 'Picked up ${down.first.$1.name}' : 'Picked up', style: Theme.of(c).textTheme.titleLarge),
              Labeled('When', DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v))),
              if (down.isEmpty) const Text('No food was down at that time.'),
              for (final (st, b) in down)
                if (!isPrivateBowl(st.id, stations))
                  // Shared stations: just that it was picked up. Amounts can be added later.
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: b.keys.any((t) => isTicked(st.id, t)),
                    onChanged: (on) => setLocal(() {
                      for (final t in b.keys) {
                        final k = '${st.id}|${t.key}';
                        if (on ?? false) {
                          ticked.add(k);
                          unticked.remove(k);
                        } else {
                          unticked.add(k);
                          ticked.remove(k);
                        }
                      }
                    }),
                    title: Text(st.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${fedLabel(b.keys.map((t) => t.key)).replaceFirst('Fed ', '').capitalizedFirst} since ${formatTime(b.values.map((x) => x.first.timestamp).reduce((x, y) => x < y ? x : y))}',
                    ),
                  )
                else ...[
                  if (down.length > 1) Text(st.name, style: Theme.of(c).textTheme.titleMedium),
                  for (final MapEntry(key: type, value: bowl) in b.entries)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: isTicked(st.id, type),
                          onChanged: (on) => setLocal(() {
                            final k = '${st.id}|${type.key}';
                            if (on ?? false) {
                              ticked.add(k);
                              unticked.remove(k);
                            } else {
                              unticked.add(k);
                              ticked.remove(k);
                            }
                          }),
                          title: Text(
                            '${type == FoodType.wet ? '🥫' : '🥣'} ${type.label} · ${foods[bowl.first.foodId]?.description ?? 'Food'}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            'Put down ${formatTime(bowl.first.timestamp)}${bowl.length > 1 ? ', topped off ${plural(bowl.length - 1, 'time')}' : ''}',
                          ),
                        ),
                        if (isTicked(st.id, type))
                          LeftChips(eaten: eaten[st.id]?[type] ?? notChecked, onChanged: (q) => setLocal(() => eaten.putIfAbsent(st.id, () => {})[type] = q)),
                      ],
                    ),
                ],
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 8,
                children: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                  FilledButton(onPressed: any ? () => Navigator.pop(c, true) : null, child: const Text('Save')),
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
  final fills = ref.read(stationFeedingsProvider).value ?? const <StationFeeding>[];
  final markers = <StationFeeding>[];
  for (final st in bowls) {
    final types = stationBowls(fills, st.id, at).keys.where((t) => t != FoodType.water && isTicked(st.id, t)).toSet();
    if (types.isNotEmpty) markers.addAll(store.pickUp(st.id, time: at, eaten: eaten[st.id] ?? const {}, only: types));
  }
  if (markers.isEmpty) return;
  showLogged(context, ref, '🧹 Picked up', Col.stationFeedings, markers);
}

/// Water bowls work like food: clean water, refilled, or picked up, at a pet's own
/// bowl or a station. There's a reminder to clean it after a while (Settings). In the
/// simple view the Water button just records clean water.
Future<void> showWater(BuildContext context, WidgetRef ref, {String? stationId, String? petId}) async {
  final store = ref.read(storeProvider);
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  final bowls = stationId != null ? allBowls(pets, stations).where((s) => s.id == stationId).toList() : bowlChoices(pets, stations, petId);
  if (bowls.isEmpty) {
    showMessage(context, 'Add a pet or a feeding station in Settings first.');
    return;
  }
  final fills = ref.read(stationFeedingsProvider).value ?? const <StationFeeding>[];
  // Default: wherever water was last put down for this pet, else its own bowl.
  final ids = {for (final b in bowls) b.id};
  final watered = fills.where((f) => f.isWater && !f.isCleared && ids.contains(f.stationId)).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  final lastWater = watered.firstOrNull?.stationId;
  var bowl = stationId ?? lastWater ?? bowls.first.id;
  int? when;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  if (!ref.read(advancedModeProvider)) {
    _saveWater(context, ref, bowl, bowls, topOff: false);
    return;
  }
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final water = stationBowls(ref.read(stationFeedingsProvider).value ?? const [], bowl, when ?? nowMs())[FoodType.water];
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              EmojiText('$waterEmoji Water', style: Theme.of(c).textTheme.titleLarge),
              if (bowls.length > 1) _bowlChips(bowls, bowl, (id) => setLocal(() => bowl = id)),
              Align(
                alignment: Alignment.centerLeft,
                child: DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v)),
              ),
              Text(
                water == null
                    ? 'No water is down here.'
                    : 'Down since ${formatDateTime(water.first.timestamp)}${water.length > 1 ? ', refilled ${formatTime(water.last.timestamp)}' : ''}',
                style: Theme.of(c).textTheme.bodySmall,
              ),
              FilledButton(onPressed: () => Navigator.pop(c, 'fresh'), child: const EmojiText('$waterEmoji  Clean water')),
              if (water != null) ...[
                OutlinedButton(onPressed: () => Navigator.pop(c, 'top'), child: const Text('➕  Refilled')),
                OutlinedButton(onPressed: () => Navigator.pop(c, 'up'), child: const Text('🧹  Picked up')),
              ],
            ],
          ),
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return;
  final name = isPrivateBowl(bowl, stations) ? '' : ' at ${_bowlName(bowl, bowls)}';
  if (choice == 'up') {
    final markers = store.pickUp(bowl, time: when, only: {FoodType.water});
    if (markers.isEmpty) return;
    _undoNote(context, '🧹 Picked up water$name ${formatTime(markers.first.timestamp)}', () => store.undo(Col.stationFeedings, markers.map((m) => m.id)));
    return;
  }
  _saveWater(context, ref, bowl, bowls, topOff: choice == 'top', at: when);
}

void _saveWater(BuildContext context, WidgetRef ref, String bowl, List<Station> bowls, {required bool topOff, int? at}) {
  final store = ref.read(storeProvider);
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  final name = isPrivateBowl(bowl, stations) ? '' : ' at ${_bowlName(bowl, bowls)}';
  final (saved, _, _) = store.putDown(bowl, [FoodType.water], topOff: topOff, at: at);
  _undoNote(
    context,
    '$waterEmoji ${fedLabel([FoodType.water.key], topOff: topOff)}$name ${formatTime(saved.first.timestamp)}',
    () => store.undo(Col.stationFeedings, saved.map((f) => f.id)),
  );
}

/// The water at a bowl has been down longer than the reminder allows.
bool waterIsDue(WidgetRef ref, String bowl, int? at) {
  final now = at ?? nowMs();
  final due = waterDueAt(bowl, ref.read(stationFeedingsProvider).value ?? const [], now, ref.read(waterHoursProvider));
  return due != null && due <= now;
}

/// "Clean water too", ticked when the water at the bowl is due. Shown when food goes down.
class WaterTooCheckbox extends ConsumerWidget {
  const WaterTooCheckbox({super.key, required this.bowl, required this.at, required this.value, required this.onChanged});
  final String bowl;
  final int? at;
  final bool? value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = at ?? nowMs();
    final water = stationBowls(ref.watch(stationFeedingsProvider).value ?? const [], bowl, now)[FoodType.water];
    final due = waterIsDue(ref, bowl, at);
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      value: value ?? due,
      onChanged: (v) => onChanged(v ?? false),
      title: const EmojiText('$waterEmoji Clean water too'),
      subtitle: Text(water == null ? 'No water logged here' : 'Water down since ${clockTime(water.first.timestamp, now)}${due ? ', time to clean it' : ''}'),
    );
  }
}

extension on String {
  String get capitalizedFirst => isEmpty ? this : this[0].toUpperCase() + substring(1);
}
