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
        // One tap: the old bowl picked up, fresh food down. Long press: topped off.
        ActionButton.wet => () => quickFillTap(context, ref, store.lastBowlFor(pet.id), FoodType.wet, petId: pet.id),
        ActionButton.dry => () => quickFillTap(context, ref, store.lastBowlFor(pet.id), FoodType.dry, petId: pet.id),
        ActionButton.seen => () => showSeenSheet(context, ref, petId: pet.id),
        ActionButton.pickUp => () => showPickUp(context, ref, petId: pet.id),
        // Care, not symptoms: the water bowl (like food) and a scooped litter box (these check off chores).
        ActionButton.water => () => showWater(context, ref, petId: pet.id),
        ActionButton.pee => () => health(HealthType.pee),
        ActionButton.poop => () => health(HealthType.poop),
        ActionButton.vomit => () => health(HealthType.vomit),
        ActionButton.hairball => () => health(HealthType.hairball),
        ActionButton.litter => () => health(HealthType.litter),
        ActionButton.meds => advanced ? () => showMedSheet(context, ref, pet) : () => quickMeds(context, ref, pet),
        ActionButton.walk => advanced ? () => open(WalkScreen(petId: pet.id)) : () => quickWalk(context, ref, pet),
        ActionButton.arrived => () => presence(true),
        ActionButton.left => () => presence(false),
        ActionButton.fill => fillForm,
      },
      switch (x) {
        ActionButton.feed => fillForm,
        ActionButton.wet => () => quickFillTap(context, ref, store.lastBowlFor(pet.id), FoodType.wet, petId: pet.id, topOff: true),
        ActionButton.dry => () => quickFillTap(context, ref, store.lastBowlFor(pet.id), FoodType.dry, petId: pet.id, topOff: true),
        _ => null,
      },
    );
    final hasStations = (ref.watch(stationsProvider).value ?? const []).isNotEmpty;

    // Outdoor pets: feeding and coming and going. Indoor pets: feeding and the litter box.
    // Or whatever the head of household picked; this person's chores first. The rest is under More.
    final (all, usual) = petButtons(pet, hasStations: hasStations);
    var (main, more) = arrangeButtons(all: all, usual: usual, chosen: pet.buttons, mine: ref.watch(myChoreButtonsProvider)[pet.id] ?? const {});
    if (!advanced) (main, more) = (oneTapFeeding(main), oneTapFeeding(more));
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
      action: SnackBarAction(label: 'Edit', onPressed: () => editEntry(context, ref, col, records.first)),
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
  final medName = TextEditingController(text: col == Col.meds && map['name'] != notRecorded ? (map['name'] as String? ?? '') : '');
  int minutes = (map['minutes'] as int?) ?? 0;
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
            if (col == Col.meds && !isMedWithFood)
              TextField(
                controller: medName,
                decoration: const InputDecoration(labelText: 'Medicine (blank: not recorded)', border: OutlineInputBorder()),
              ),
            if (col == Col.walks)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Minutes'),
                subtitle: Text(minutes == 0 ? 'Not recorded' : walkSummary(minutes, 0)),
                trailing: CountStepper(value: minutes, step: 5, onChanged: (v) => setLocal(() => minutes = v.clamp(0, 600))),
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
  final med = medName.text.trim();
  notes.dispose();
  medName.dispose();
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
  store.editEntry(
    col,
    r,
    time: when,
    petId: petId,
    notes: text,
    quartersEaten: isServing && !fill.topOff ? eaten : null,
    hasMeds: isServing ? hasMeds : null,
    name: col == Col.meds && !isMedWithFood ? (med.isEmpty ? notRecorded : med) : null,
    minutes: col == Col.walks ? minutes : null,
  );
}

/// What a one-tap entry says when nobody said what it was.
const notRecorded = 'Not recorded';

/// Meds in one tap: which medicine isn't recorded; Edit can add it.
void quickMeds(BuildContext context, WidgetRef ref, Pet pet) {
  final d = MedDose(petId: pet.id, name: notRecorded, memberId: ref.read(currentMemberIdProvider));
  ref.read(storeProvider).logHealth(const [], [d]);
  showLogged(context, ref, '💊 Meds', Col.meds, [d]);
}

/// A walk in one tap: how long isn't recorded; Edit can add it.
void quickWalk(BuildContext context, WidgetRef ref, Pet pet) {
  final w = Walk(petId: pet.id, memberId: ref.read(currentMemberIdProvider));
  ref.read(storeProvider).logWalk(w);
  showLogged(context, ref, '🦮 Walk', Col.walks, [w]);
}

String _quickLabel(FoodType type, bool topOff) => switch (type) {
  FoodType.water => topOff ? '$waterEmoji Refilled water' : '$waterEmoji Clean water',
  FoodType.wet => topOff ? '🥫 Topped off wet' : '🥫 Wet',
  _ => topOff ? '🥣 Topped off dry' : '🥣 Dry',
};

/// One tap on Wet, Dry or Water at a bowl, with a note that offers Edit.
void quickFillTap(BuildContext context, WidgetRef ref, String bowl, FoodType type, {String? petId, bool topOff = false}) {
  final q = ref.read(storeProvider).quickFill(bowl, type, petId: petId, topOff: topOff);
  _quickNote(context, ref, q);
}

void _quickNote(BuildContext context, WidgetRef ref, QuickFill q) {
  final messenger = ScaffoldMessenger.of(context);
  final type = FoodType.from(q.fill.foodType);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 6),
      content: EmojiText(
        'Logged ${_quickLabel(type, q.fill.topOff)} at ${formatTime(q.fill.timestamp)}'
        '${q.marker == null ? '' : '\n🧹 Old ${type == FoodType.water ? 'water' : type.label.toLowerCase()} picked up'}'
        '${q.arrival == null ? '' : '\n🏠 Arrived ${formatTime(q.arrival!.timestamp)}'}',
      ),
      action: SnackBarAction(label: 'Edit', onPressed: () => editQuickFill(context, ref, q)),
    ),
  );
}

/// Edit a one-tap feeding or water: time, kind, fresh or topped off, food, how much of
/// the old bowl was left, notes; or delete it with the pick-up before it.
Future<void> editQuickFill(BuildContext context, WidgetRef ref, QuickFill q) async {
  final foods = ref.read(foodsProvider).value ?? const <Food>[];
  var when = q.fill.timestamp;
  var type = FoodType.from(q.fill.foodType);
  var topOff = q.fill.topOff;
  var foodId = q.fill.foodId;
  var eaten = q.old?.quartersEaten ?? notChecked;
  final notes = TextEditingController(text: q.fill.notes);
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  final result = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        // "Not recorded" first, then the food list.
        final ofType = [
          ?foods.where((f) => f.id == genericFoodFor(type)).firstOrNull,
          ...foods.where((f) => !isGenericFood(f.id)),
        ];
        if (!ofType.any((f) => f.id == foodId)) foodId = genericFoodFor(type);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(type == FoodType.water ? 'Edit water' : 'Edit feeding', style: Theme.of(c).textTheme.titleLarge),
              Labeled('When', DateTimeField(value: when, onChanged: (v) => setLocal(() => when = v ?? nowMs()))),
              Wrap(
                spacing: 8,
                children: [
                  for (final t in const [FoodType.wet, FoodType.dry, FoodType.water])
                    ChoiceChip(label: EmojiText(_quickLabel(t, false)), selected: type == t, onSelected: (_) => setLocal(() => type = t)),
                ],
              ),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(type == FoodType.water ? 'Clean' : 'Fresh')),
                  ButtonSegment(value: true, label: Text(type == FoodType.water ? 'Refilled' : 'Topped off')),
                ],
                selected: {topOff},
                onSelectionChanged: (v) => setLocal(() => topOff = v.first),
              ),
              if (type != FoodType.water)
                DropdownButtonFormField<String>(
                  key: ValueKey(type),
                  initialValue: foodId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Food', border: OutlineInputBorder()),
                  items: [
                    for (final f in ofType)
                      DropdownMenuItem(
                        value: f.id,
                        child: Text(
                          isGenericFood(f.id) ? 'Not recorded' : [f.brand, f.name, f.flavor].where((s) => s.isNotEmpty).join(' '),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setLocal(() => foodId = v),
                ),
              if (q.old != null && !topOff && type == FoodType.from(q.fill.foodType) && type != FoodType.water)
                Labeled('How much of the old ${type.label.toLowerCase()} was left', LeftChips(eaten: eaten, onChanged: (v) => setLocal(() => eaten = v))),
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
        );
      },
    ),
  );
  final text = notes.text.trim();
  notes.dispose();
  if (result == null || !context.mounted) return;
  final store = ref.read(storeProvider);
  if (result == 'delete') {
    store.undoQuickFill(q);
    return;
  }
  // A different kind, or fresh vs topped off: log it again that way.
  if (type != FoodType.from(q.fill.foodType) || topOff != q.fill.topOff) {
    store.undoQuickFill(q);
    final again = store.quickFill(
      q.fill.stationId,
      type,
      petId: q.visit?.petId,
      topOff: topOff,
      at: when,
      foodId: type == FoodType.water ? null : foodId,
      notes: text,
      ignore: {q.fill.id, ?q.marker?.id},
    );
    _quickNote(context, ref, again);
    return;
  }
  store.editEntry(Col.stationFeedings, q.fill, time: when, notes: text, foodId: type == FoodType.water ? null : foodId);
  if (q.marker case final m?) store.editEntry(Col.stationFeedings, m, time: when - 5000);
  if (q.old case final old? when eaten != old.quartersEaten) store.editEntry(Col.stationFeedings, old, quartersEaten: eaten);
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
        ActionButton.wet => () => quickFillTap(context, ref, id, FoodType.wet),
        ActionButton.dry => () => quickFillTap(context, ref, id, FoodType.dry),
        _ => () => showPutDown(context, ref, stationId: id),
      },
      switch (x) {
        ActionButton.wet => () => quickFillTap(context, ref, id, FoodType.wet, topOff: true),
        ActionButton.dry => () => quickFillTap(context, ref, id, FoodType.dry, topOff: true),
        _ => null,
      },
    );
    var (main, more) = arrangeButtons(
      all: stationButtons,
      usual: stationMainButtons,
      chosen: station.buttons,
      mine: ref.watch(myChoreButtonsProvider)[id] ?? const {},
    );
    if (!ref.watch(advancedModeProvider)) (main, more) = (oneTapFeeding(main), oneTapFeeding(more));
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
