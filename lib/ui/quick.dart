// One-tap buttons on a pet's page, like a traffic app's "report" buttons: each tap
// logs right away with the current time, and the note that pops up offers Undo and
// Change time.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/buttons.dart';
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

    // Every bowl works the same, the pet's own or a shared station.
    void fillForm() => open(StationFillScreen(stationId: store.lastBowlFor(pet.id), eaters: {pet.id}, medsPetId: pet.id));
    _Button button(ActionButton x) => (
      x.emoji,
      x.label,
      switch (x) {
        ActionButton.feed => advanced ? fillForm : () => showPutDown(context, ref, petId: pet.id),
        ActionButton.seen => () => showSeenSheet(context, ref, petId: pet.id),
        ActionButton.pickUp => () => showPickUp(context, ref, petId: pet.id),
        // Care, not symptoms: the water bowl (like food) and a scooped litter box (these check off chores).
        ActionButton.water => () => showWater(context, ref, petId: pet.id),
        ActionButton.pee => () => health(HealthType.pee),
        ActionButton.poop => () => health(HealthType.poop),
        ActionButton.vomit => () => health(HealthType.vomit),
        ActionButton.hairball => () => health(HealthType.hairball),
        ActionButton.litter => () => health(HealthType.litter),
        ActionButton.meds => () => showMedSheet(context, ref, pet),
        ActionButton.walk => () => open(WalkScreen(petId: pet.id)),
        ActionButton.arrived => () => presence(true),
        ActionButton.left => () => presence(false),
        ActionButton.fill => fillForm,
      },
      x == ActionButton.feed ? fillForm : null,
    );
    final hasStations = (ref.watch(stationsProvider).value ?? const []).isNotEmpty;

    // Outdoor pets: feeding and coming and going. Indoor pets: feeding and the litter box.
    // Or whatever the head of household picked; this person's chores first. The rest is under More.
    final (all, usual) = petButtons(pet, hasStations: hasStations);
    final (main, more) = arrangeButtons(all: all, usual: usual, chosen: pet.buttons, mine: ref.watch(myChoreButtonsProvider)[pet.id] ?? const {});
    final buttons = <_Button>[
      ...main.map(button),
      ('📝', 'More', () => _showMore(context, 'More for ${pet.name}', more.map(button).toList(), () => open(HealthScreen(petId: pet.id))), null),
    ];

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
Future<void> _showMore(BuildContext context, String title, List<_Button> buttons, VoidCallback? openForm) async {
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
            Text(title, style: Theme.of(c).textTheme.titleLarge),
            _grid(c, [for (final (e, l, onTap, _) in buttons) (e, l, () => Navigator.pop(c, onTap), null)]),
            if (openForm != null)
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

/// A feeding station's one-tap buttons: the main ones, this person's chores first, and More.
class StationActions extends ConsumerWidget {
  const StationActions({super.key, required this.station});
  final Station station;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = station.id;
    final hasFood = ref.read(storeProvider).lastFill(id, nowMs()).isNotEmpty;
    ref.watch(stationFeedingsProvider);
    _Button button(ActionButton x) => (
      x.emoji,
      x.label,
      switch (x) {
        ActionButton.seen => () => showSeenSheet(context, ref, stationId: id),
        ActionButton.pickUp => () => hasFood ? showPickUp(context, ref, stationIds: [id]) : showMessage(context, 'No food is down at ${station.name}.'),
        ActionButton.water => () => showWater(context, ref, stationId: id),
        ActionButton.fill => () => Navigator.push(context, MaterialPageRoute(builder: (_) => StationFillScreen(stationId: id))),
        _ => () => showPutDown(context, ref, stationId: id),
      },
      null,
    );
    final (main, more) = arrangeButtons(
      all: stationButtons,
      usual: stationMainButtons,
      chosen: station.buttons,
      mine: ref.watch(myChoreButtonsProvider)[id] ?? const {},
    );
    final buttons = <_Button>[
      ...main.map(button),
      if (more.isNotEmpty) ('📝', 'More', () => _showMore(context, 'More for ${station.name}', more.map(button).toList(), null), null),
    ];
    return _grid(context, buttons, columns: buttons.length <= 4 ? 4 : 3);
  }
}

/// For the head of household: which buttons are on the main screen for a pet or station,
/// in the order tapped. The rest go under More. Null means the usual ones.
class MainButtonsPicker extends StatelessWidget {
  const MainButtonsPicker({super.key, required this.all, required this.usual, required this.chosen, required this.onChanged});
  final List<ActionButton> all, usual;
  final List<String>? chosen;
  final ValueChanged<List<String>?> onChanged;

  @override
  Widget build(BuildContext context) {
    final picked = chosen == null ? usual : [for (final k in chosen!) ?ActionButton.from(k)];
    final choices = {...picked, ...all}.toList();
    return Labeled(
      'Main buttons (for everyone; the rest go under More)',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final x in choices)
                FilterChip(
                  label: EmojiText('${picked.contains(x) ? '${picked.indexOf(x) + 1}. ' : ''}${x.emoji} ${x.label}'),
                  selected: picked.contains(x),
                  onSelected: (on) => onChanged([
                    for (final p in picked)
                      if (p != x) p.name,
                    if (on) x.name,
                  ]),
                ),
            ],
          ),
          Text(
            'Tap in the order you want them. Someone with a chore here also sees that chore\'s button first.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (chosen != null) TextButton(onPressed: () => onChanged(null), child: const Text('Back to the usual buttons')),
        ],
      ),
    );
  }
}
