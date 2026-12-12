// One-tap buttons on a pet's page, like a traffic app's "report" buttons: each tap
// logs right away with the current time, and the note that pops up offers Undo and
// Change time.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'feed.dart';
import 'foods.dart';
import 'health.dart';
import 'walk.dart';
import 'widgets.dart';

class QuickActions extends ConsumerWidget {
  const QuickActions({super.key, required this.pet, required this.onArrived});
  final Pet pet;

  /// Called after an arrival is logged, to ask about feeding stations.
  final void Function(int time) onArrived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final advanced = ref.watch(advancedModeProvider);
    final store = ref.read(storeProvider);
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    void health(HealthType t) {
      final e = HealthEvent(petId: pet.id, type: t.key, memberId: ref.read(currentMemberIdProvider));
      store.logHealth([e], const []);
      showLogged(context, ref, '${t.emoji} ${t.label}', Col.health, [e]);
    }

    void presence(bool arrived) {
      final e = PresenceEvent(petId: pet.id, arrived: arrived, memberId: ref.read(currentMemberIdProvider));
      store.logPresence(e);
      showLogged(context, ref, arrived ? '🏠 Arrived' : '🌳 Left', Col.presence, [e]);
      if (arrived) onArrived(e.timestamp);
    }

    final feed = (
      '🍽️',
      'Feed',
      advanced ? () => open(FeedScreen(petId: pet.id)) : () => showFeedSheet(context, ref, pet),
      () => open(FeedScreen(petId: pet.id)),
    );
    _Button b(String emoji, String label, VoidCallback onTap) => (emoji, label, onTap, null);
    final pee = b('💧', 'Pee', () => health(HealthType.pee));
    final poop = b('💩', 'Poop', () => health(HealthType.poop));
    final vomit = b('🤢', 'Vomit', () => health(HealthType.vomit));
    final hairball = b('🧶', 'Hairball', () => health(HealthType.hairball));
    final meds = b('💊', 'Meds', () => showMedSheet(context, ref, pet));
    final walk = b('🦮', 'Walk', () => open(WalkScreen(petId: pet.id)));
    final arrived = b('🏠', 'Arrived', () => presence(true));
    final left = b('🌳', 'Left', () => presence(false));

    // Outdoor pets: feeding and coming and going. Indoor pets: feeding and the litter box.
    // Everything else is under More.
    final (main, more) = pet.outdoor
        ? ([feed, arrived, left], [pee, poop, vomit, hairball, meds, if (pet.walks) walk])
        : ([feed, pee, poop, vomit, if (pet.walks) walk], [hairball, meds]);
    final buttons = <_Button>[...main, b('📝', 'More', () => _showMore(context, pet, more, () => open(HealthScreen(petId: pet.id))))];

    return _grid(context, buttons, columns: buttons.length <= 4 ? 4 : 3);
  }
}

typedef _Button = (String emoji, String label, VoidCallback onTap, VoidCallback? onLong);

Widget _grid(BuildContext context, List<_Button> buttons, {int columns = 4}) => GridView.count(
  crossAxisCount: columns,
  shrinkWrap: true,
  physics: const NeverScrollableScrollPhysics(),
  mainAxisSpacing: 8,
  crossAxisSpacing: 8,
  childAspectRatio: columns == 4 ? 0.95 : 1.3,
  children: [
    for (final (emoji, label, onTap, onLong) in buttons)
      Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          onLongPress: onLong,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(emoji, style: const TextStyle(fontSize: 30)),
              const SizedBox(height: 4),
              Text(label, style: Theme.of(context).textTheme.labelLarge),
            ],
          ),
        ),
      ),
  ],
);

/// The buttons that aren't on the pet's page, plus the full health form.
Future<void> _showMore(BuildContext context, Pet pet, List<_Button> buttons, VoidCallback openForm) async {
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final picked = await showModalBottomSheet<VoidCallback>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text('More for ${pet.name}', style: Theme.of(c).textTheme.titleLarge),
            _grid(c, [for (final (e, l, onTap, _) in buttons) (e, l, () => Navigator.pop(c, onTap), null)]),
            TextButton.icon(
              onPressed: () => Navigator.pop(c, openForm),
              icon: const Icon(Icons.edit_note),
              label: const Text('Health form: count, notes, photo, earlier time'),
            ),
          ],
        ),
      ),
    ),
  );
  // Run it after the sheet closes, so its note shows on the pet's page.
  picked?.call();
}

/// "Logged 🤢 Vomit at 2:14 PM" with Undo and Change time.
void showLogged(BuildContext context, WidgetRef ref, String what, String col, List<Record> records, {PresenceEvent? arrival}) {
  final messenger = ScaffoldMessenger.of(context);
  final time = (records.first.toMap()['timestamp'] as int?) ?? nowMs();
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 6),
      content: Text('Logged $what at ${formatTime(time)}${arrival == null ? '' : '\n🏠 Arrived ${formatTime(arrival.timestamp)}'}'),
      action: SnackBarAction(label: 'Change time', onPressed: () => editEntry(context, ref, col, records.first)),
      showCloseIcon: false,
    ),
  );
}

/// Basic feeding: one tap for the usual combinations.
Future<void> showFeedSheet(BuildContext context, WidgetRef ref, Pet pet) async {
  final store = ref.read(storeProvider);
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  final at = store.lastFeedingStations(pet.id);
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final choice = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text('Feed ${pet.name}', style: Theme.of(c).textTheme.titleLarge),
            if (stations.isNotEmpty) StationChecks(stations: stations, selected: at),
            FilledButton(onPressed: () => Navigator.pop(c, 0), child: const Text('🥫 + 🥣  Wet + Dry')),
            FilledButton.tonal(onPressed: () => Navigator.pop(c, 1), child: const Text('🥣  Dry')),
            FilledButton.tonal(onPressed: () => Navigator.pop(c, 2), child: const Text('🥫  Wet')),
            OutlinedButton(onPressed: () => Navigator.pop(c, 3), child: const Text('➕  Top off the dry bowl')),
            OutlinedButton.icon(onPressed: () => Navigator.pop(c, 5), icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan a new food')),
            TextButton(onPressed: () => Navigator.pop(c, 4), child: const Text('More options (food, meds, last meal)')),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 4) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => FeedScreen(petId: pet.id)));
    return;
  }
  if (choice == 5) {
    final picked = await scanAndConfirmFood(context, ref);
    if (picked == null || !context.mounted) return;
    final (food, type) = picked;
    final (saved, arrival) = store.quickFeed(pet.id, [type], foodIds: {type: food.id}, stationIds: at);
    showLogged(context, ref, '🍽️ ${food.name}', Col.meals, saved, arrival: arrival);
    return;
  }
  final (types, topOff, label) = switch (choice) {
    0 => ([FoodType.wet, FoodType.dry], false, '🍽️ Wet + Dry'),
    1 => ([FoodType.dry], false, '🥣 Dry'),
    2 => ([FoodType.wet], false, '🥫 Wet'),
    _ => ([FoodType.dry], true, '➕ Top off'),
  };
  final (saved, arrival) = store.quickFeed(pet.id, types, topOff: topOff, stationIds: at);
  showLogged(context, ref, label + _atLabel(stations, at), Col.meals, saved, arrival: arrival);
}

String _atLabel(List<Station> stations, Set<String> ids) {
  final names = stations.where((s) => ids.contains(s.id)).map((s) => s.name).toList();
  return names.isEmpty ? '' : ' at ${names.join(' and ')}';
}

/// Meds: one tap for a medicine given before, or the full form.
Future<void> showMedSheet(BuildContext context, WidgetRef ref, Pet pet) async {
  final names = knownMedNames(ref, pet.id);
  if (names.isEmpty) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => HealthScreen(petId: pet.id)));
    return;
  }
  final last = {for (final d in (ref.read(medsProvider).value ?? const <MedDose>[]).where((d) => d.petId == pet.id)) d.name: d};
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final name = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Text('Meds for ${pet.name}', style: Theme.of(c).textTheme.titleLarge),
            for (final n in names)
              FilledButton.tonal(onPressed: () => Navigator.pop(c, n), child: Text('💊  $n${last[n]?.dose.isNotEmpty == true ? ' ${last[n]!.dose}' : ''}')),
            TextButton(onPressed: () => Navigator.pop(c, ''), child: const Text('Something else, or refused')),
          ],
        ),
      ),
    ),
  );
  if (name == null || !context.mounted) return;
  if (name.isEmpty) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => HealthScreen(petId: pet.id)));
    return;
  }
  final prev = last[name];
  final d = MedDose(petId: pet.id, name: name, dose: prev?.dose ?? '', method: prev?.method ?? MedMethod.pill.key, memberId: ref.read(currentMemberIdProvider));
  ref.read(storeProvider).logHealth(const [], [d]);
  showLogged(context, ref, '💊 $name', Col.meds, [d]);
}

/// Change when something happened, which pet it was, or the notes; or delete it.
Future<void> editEntry(BuildContext context, WidgetRef ref, String col, Record r) async {
  final map = r.toMap();
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  int when = (map['timestamp'] as int?) ?? nowMs();
  String? petId = map['petId'] as String?;
  final notes = TextEditingController(text: (map['notes'] as String?) ?? '');
  final isFeeding = map['feedingId'] != null && (col == Col.meals || col == Col.meds);
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final result = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text('Edit entry', style: Theme.of(c).textTheme.titleLarge),
            Labeled('When', DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v ?? nowMs()))),
            if (isFeeding) Text('The whole feeding moves together.', style: Theme.of(c).textTheme.bodySmall),
            if (petId != null && pets.length > 1)
              Labeled(
                'Pet',
                Wrap(
                  spacing: 8,
                  children: [for (final p in pets) ChoiceChip(label: Text(p.name), selected: p.id == petId, onSelected: (_) => setLocal(() => petId = p.id))],
                ),
              ),
            if (map.containsKey('notes'))
              TextField(
                controller: notes,
                decoration: const InputDecoration(labelText: 'Notes', border: OutlineInputBorder()),
              ),
            Row(
              children: [
                TextButton.icon(onPressed: () => Navigator.pop(c, 'delete'), icon: const Icon(Icons.delete_outline), label: const Text('Delete')),
                const Spacer(),
                TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
                FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Save')),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  final text = notes.text.trim();
  notes.dispose();
  if (result == null || !context.mounted) return;
  final store = ref.read(storeProvider);
  if (result == 'delete') {
    if (!await confirmDelete(context, isFeeding ? 'this feeding' : 'this entry')) return;
    if (isFeeding) {
      store.deleteFeeding(map['feedingId'] as String, map['petId'] as String);
    } else {
      store.undo(col, [r.id]);
    }
    return;
  }
  store.editEntry(col, r, time: when, petId: petId, notes: text);
}
