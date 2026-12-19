// One-tap buttons on a pet's page, like a traffic app's "report" buttons: each tap
// logs right away with the current time, and the note that pops up offers Undo and
// Change time.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'feed.dart';
import 'health.dart';
import 'station_sheets.dart';
import 'stations.dart';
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

    _Button b(String emoji, String label, VoidCallback onTap) => (emoji, label, onTap, null);
    // Every bowl works the same, the pet's own or a shared station.
    void fillForm() => open(StationFillScreen(stationId: store.lastBowlFor(pet.id), eaters: {pet.id}, medsPetId: pet.id));
    final feed = ('🍽️', 'Put down', advanced ? fillForm : () => showPutDown(context, ref, petId: pet.id), fillForm);
    final pee = b(peeEmoji, 'Pee', () => health(HealthType.pee));
    final poop = b('💩', 'Poop', () => health(HealthType.poop));
    final vomit = b('🤢', 'Vomit', () => health(HealthType.vomit));
    final hairball = b('🧶', 'Hairball', () => health(HealthType.hairball));
    // Care, not symptoms: the water bowl (like food) and a scooped litter box (these check off chores).
    final water = b(waterEmoji, 'Water', () => showWater(context, ref, petId: pet.id));
    final litter = b('🪣', 'Litter', () => health(HealthType.litter));
    final meds = b('💊', 'Meds', () => showMedSheet(context, ref, pet));
    final walk = b('🦮', 'Walk', () => open(WalkScreen(petId: pet.id)));
    final arrived = b('🏠', 'Arrived', () => presence(true));
    final left = b('🌳', 'Left', () => presence(false));
    final pickUp = b('🧹', 'Picked up', () => showPickUp(context, ref, petId: pet.id));
    final hasStations = (ref.watch(stationsProvider).value ?? const []).isNotEmpty;
    final seen = b('👀', 'Seen', () => showSeenSheet(context, ref, petId: pet.id));

    // Outdoor pets: feeding and coming and going. Indoor pets: feeding and the litter box.
    // Everything else is under More.
    final (main, more) = pet.outdoor
        ? (hasStations
              ? ([feed, seen, arrived, left], [pickUp, pee, poop, vomit, hairball, meds, water, if (pet.walks) walk])
              : ([feed, pickUp, arrived, left], [pee, poop, vomit, hairball, meds, water, if (pet.walks) walk]))
        : ([feed, pickUp, pee, poop, vomit, if (pet.walks) walk], [hairball, meds, water, litter, if (hasStations) seen]);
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
          // Shrinks to fit on small phones and with large text.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                EmojiText(emoji, style: const TextStyle(fontSize: 30)),
                const SizedBox(height: 4),
                Text(label, style: Theme.of(context).textTheme.labelLarge),
              ],
            ),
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
      content: EmojiText('Logged $what at ${formatTime(time)}${arrival == null ? '' : '\n🏠 Arrived ${formatTime(arrival.timestamp)}'}'),
      action: SnackBarAction(label: 'Change time', onPressed: () => editEntry(context, ref, col, records.first)),
      showCloseIcon: false,
    ),
  );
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

/// Change when something happened, which pet it was, or the notes; or delete it. For
/// food put down: how much was eaten and whether meds were in it.
Future<void> editEntry(BuildContext context, WidgetRef ref, String col, Record r) async {
  final map = r.toMap();
  final pets = ref.read(petsProvider).value ?? const <Pet>[];
  int when = (map['timestamp'] as int?) ?? nowMs();
  String? petId = map['petId'] as String?;
  final notes = TextEditingController(text: (map['notes'] as String?) ?? '');
  final fill = r is StationFeeding ? r : null;
  final isServing = fill != null && !fill.isCleared;
  final isPickUp = fill != null && fill.isCleared;
  final isMedWithFood = col == Col.meds && map['feedingId'] != null;
  int eaten = (map['quartersEaten'] as int?) ?? notChecked;
  bool hasMeds = (map['hasMeds'] as bool?) ?? false;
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
            Text(isPickUp ? 'Edit pick-up' : (isServing ? 'Edit feeding' : 'Edit entry'), style: Theme.of(c).textTheme.titleLarge),
            Labeled('When', DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v ?? nowMs()))),
            if (isServing || isMedWithFood) Text('The whole feeding moves together.', style: Theme.of(c).textTheme.bodySmall),
            if (isServing && !fill.topOff) Labeled('How much was left', LeftChips(eaten: eaten, onChanged: (q) => setLocal(() => eaten = q))),
            if (isServing && fill.foodType == FoodType.dry.key)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: hasMeds,
                onChanged: (v) => setLocal(() => hasMeds = v ?? false),
                title: const Text('💊 Meds mixed in'),
              ),
            if (petId != null && pets.length > 1)
              Labeled(
                'Pet',
                Wrap(
                  spacing: 8,
                  children: [for (final p in pets) ChoiceChip(label: Text(p.name), selected: p.id == petId, onSelected: (_) => setLocal(() => petId = p.id))],
                ),
              ),
            if (map.containsKey('notes') && !isPickUp)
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
    if (!await confirmDelete(context, isServing ? 'this feeding' : (isPickUp ? 'this pick-up' : 'this entry'))) return;
    if (isServing) {
      store.deleteFeeding(fill);
    } else {
      store.undo(col, [r.id]);
    }
    return;
  }
  store.editEntry(col, r, time: when, petId: petId, notes: text, quartersEaten: isServing && !fill.topOff ? eaten : null, hasMeds: isServing ? hasMeds : null);
}
