// Feeding a pet: how much of the last meal was eaten, what's served now (dry and/or
// wet), and any medicine mixed into the food.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/food_lookup.dart';
import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'widgets.dart';

/// The form for one serving (dry or wet).
class ServingForm {
  ServingForm(this.type);
  final FoodType type;
  bool enabled = false;
  String? foodId, barcode, photoPath;
  final name = TextEditingController();
  final brand = TextEditingController();
  final flavor = TextEditingController();
  final size = TextEditingController();
  bool lookingUp = false;
  int portion = 4;
  bool topOff = false;
  int quarters = notChecked;
  bool liked = false;

  bool get isValid => enabled && name.text.trim().isNotEmpty;

  void select(Food f) {
    foodId = f.id;
    name.text = f.name;
    brand.text = f.brand;
    flavor.text = f.flavor;
    size.text = f.size;
    barcode = f.barcode;
  }

  Serving toServing() => Serving(
    type: type,
    selectedFoodId: foodId,
    foodName: name.text.trim(),
    brand: brand.text.trim(),
    flavor: flavor.text.trim(),
    size: size.text.trim(),
    barcode: barcode,
    quarters: quarters,
    portion: portion,
    topOff: topOff,
    liked: liked,
    photoPath: photoPath,
  );

  void dispose() {
    name.dispose();
    brand.dispose();
    flavor.dispose();
    size.dispose();
  }
}

class ServingCard extends StatelessWidget {
  const ServingCard({super.key, required this.form, required this.foods, required this.onChanged, this.showTopOff = true});
  final ServingForm form;
  final List<Food> foods;
  final VoidCallback onChanged;
  final bool showTopOff;

  @override
  Widget build(BuildContext context) {
    void update(void Function() f) {
      f();
      onChanged();
    }

    return CollapsibleCard(
      title: '${form.type.label} food',
      subtitle: form.enabled ? (form.name.text.isEmpty ? 'Choose a food' : form.name.text) : 'Not serving',
      expanded: form.enabled,
      onToggle: () => update(() => form.enabled = !form.enabled),
      leading: Checkbox(value: form.enabled, onChanged: (v) => update(() => form.enabled = v ?? false)),
      children: [
        OutlinedButton.icon(
          onPressed: () async {
            final code = await scanBarcode(context);
            if (code == null || !context.mounted) return;
            final known = foods.where((f) => barcodeVariants(code).contains(f.barcode)).firstOrNull;
            if (known != null) {
              update(() => form.select(known));
              showMessage(context, 'Found ${known.name}');
              return;
            }
            update(() {
              form.foodId = null;
              form.barcode = code;
              form.lookingUp = true;
            });
            final info = await lookUpBarcode(code);
            update(() {
              form.lookingUp = false;
              if (info != null) {
                form.name.text = info.name;
                form.brand.text = info.brand;
                form.flavor.text = info.flavor;
                form.size.text = info.size;
              } else {
                form.name.clear();
                form.brand.clear();
                form.flavor.clear();
                form.size.clear();
              }
            });
            if (context.mounted) {
              showMessage(
                context,
                info != null ? 'Found ${info.brand} ${info.name}. Check the details.' : "Not in the food database. Type its name and it'll be remembered.",
              );
            }
          },
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan barcode'),
        ),
        if (foods.isNotEmpty)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final f in foods)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f.flavor.isEmpty ? f.name : '${f.name} · ${f.flavor}'),
                      selected: f.id == form.foodId,
                      onSelected: (_) => update(() => form.select(f)),
                    ),
                  ),
              ],
            ),
          ),
        TextField(
          controller: form.name,
          decoration: const InputDecoration(labelText: 'Food name', border: OutlineInputBorder()),
          onChanged: (_) => update(() => form.foodId = null),
        ),
        if (form.lookingUp) const LinearProgressIndicator(),
        TextField(
          controller: form.brand,
          decoration: const InputDecoration(labelText: 'Brand (optional)', border: OutlineInputBorder()),
          onChanged: (_) => update(() => form.foodId = null),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: form.flavor,
                decoration: const InputDecoration(labelText: 'Flavor', border: OutlineInputBorder()),
                onChanged: (_) => update(() => form.foodId = null),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 110,
              child: TextField(
                controller: form.size,
                decoration: const InputDecoration(labelText: 'Size', border: OutlineInputBorder()),
                onChanged: (_) => update(() {}),
              ),
            ),
          ],
        ),
        if (form.barcode != null) Text('Barcode: ${form.barcode}', style: Theme.of(context).textTheme.bodySmall),
        if (form.type == FoodType.dry && showTopOff)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Top off'),
            subtitle: const Text('Added to the bowl already down'),
            value: form.topOff,
            onChanged: (v) => update(() => form.topOff = v),
          )
        else if (form.type != FoodType.dry)
          Labeled(
            'How much',
            Wrap(
              spacing: 6,
              children: [
                for (final (q, label) in [(4, 'Whole'), (3, '¾'), (2, '½'), (1, '¼')])
                  ChoiceChip(label: Text(label), selected: form.portion == q, onSelected: (_) => update(() => form.portion = q)),
              ],
            ),
          ),
        PhotoField(path: form.photoPath, onChanged: (p) => update(() => form.photoPath = p)),
      ],
    );
  }
}

/// One medicine being recorded.
class MedForm {
  MedForm(this.inFood) : method = inFood ? MedMethod.inFood : MedMethod.pill;
  final bool inFood;
  final name = TextEditingController();
  final dose = TextEditingController();
  MedMethod method;
  MedOutcome outcome = MedOutcome.given;
  bool get isValid => name.text.trim().isNotEmpty;

  MedDose toDose(String petId, String? memberId, int timestamp) =>
      MedDose(petId: petId, name: name.text.trim(), dose: dose.text.trim(), method: method.key, outcome: outcome.key, memberId: memberId, timestamp: timestamp);

  void dispose() {
    name.dispose();
    dose.dispose();
  }
}

/// Medicines given before or set up as reminders for this pet, to pick from.
List<String> knownMedNames(WidgetRef ref, String petId) {
  final fromReminders = ref.list(remindersProvider).where((r) => r.petId == petId && r.kind == ReminderKind.medication.key).map((r) => r.title);
  final given = ref.list(medsProvider).map((d) => d.name);
  return {...fromReminders, ...given}.toList();
}

class MedsSection extends StatefulWidget {
  const MedsSection({
    super.key,
    required this.forms,
    required this.knownNames,
    required this.inFood,
    required this.title,
    required this.subtitle,
    required this.onChanged,
  });
  final List<MedForm> forms;
  final List<String> knownNames;
  final bool inFood;
  final String title, subtitle;
  final VoidCallback onChanged;
  @override
  State<MedsSection> createState() => _MedsSectionState();
}

class _MedsSectionState extends State<MedsSection> {
  bool expanded = false;

  void _add() {
    widget.forms.add(MedForm(widget.inFood));
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final forms = widget.forms;
    final names = forms.where((f) => f.isValid).map((f) => f.name.text.trim()).join(', ');
    return CollapsibleCard(
      title: widget.title,
      subtitle: names.isEmpty ? widget.subtitle : names,
      expanded: expanded || forms.isNotEmpty,
      onToggle: () {
        setState(() => expanded = !expanded);
        if (expanded && forms.isEmpty) _add();
      },
      children: [
        for (var i = 0; i < forms.length; i++)
          _medCard(context, forms[i], () {
            forms.removeAt(i).dispose();
            widget.onChanged();
          }),
        OutlinedButton.icon(onPressed: _add, icon: const Icon(Icons.add), label: Text(forms.isEmpty ? 'Add a medicine' : 'Add another medicine')),
      ],
    );
  }

  Widget _medCard(BuildContext context, MedForm form, VoidCallback onRemove) {
    final suggestions = widget.knownNames.where((n) => n != form.name.text).toList();
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: form.name,
                    decoration: const InputDecoration(labelText: 'Medicine', border: OutlineInputBorder()),
                    onChanged: (_) => widget.onChanged(),
                  ),
                ),
                IconButton(onPressed: onRemove, icon: const Icon(Icons.close), tooltip: 'Remove medicine'),
              ],
            ),
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in suggestions)
                    ActionChip(
                      label: Text(n),
                      onPressed: () {
                        form.name.text = n;
                        widget.onChanged();
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: form.dose,
              decoration: const InputDecoration(labelText: 'Dose (optional), e.g. ½ pill or 0.5 ml', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            if (!form.inFood) ...[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final m in MedMethod.values.where((m) => m != MedMethod.inFood))
                    ChoiceChip(
                      label: Text('${m.emoji} ${m.label}'),
                      selected: form.method == m,
                      onSelected: (_) {
                        form.method = m;
                        widget.onChanged();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final o in MedOutcome.values)
                    ChoiceChip(
                      label: Text(o.label),
                      selected: form.outcome == o,
                      onSelected: (_) {
                        form.outcome = o;
                        widget.onChanged();
                      },
                    ),
                ],
              ),
            ] else
              Text(
                'Recorded as mixed into this meal. How much of the meal gets eaten shows whether it went down.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key, required this.petId});
  final String petId;
  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  int? when;
  String? memberId;
  final notes = TextEditingController();
  final dry = ServingForm(FoodType.dry);
  final wet = ServingForm(FoodType.wet);
  final meds = <MedForm>[];
  final lastResults = <String, (int, bool)>{};
  bool lastExpanded = true;
  bool prefilled = false;
  late final Set<String> stationIds;

  @override
  void initState() {
    super.initState();
    memberId = ref.read(currentMemberIdProvider);
    stationIds = ref.read(storeProvider).lastFeedingStations(widget.petId);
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

  /// The servings of the newest feeding before the time being logged.
  List<Meal> _lastFeeding(List<Meal> meals) {
    final before = when ?? nowMs();
    final mine = meals.where((m) => m.petId == widget.petId && m.timestamp <= before).toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    if (mine.isEmpty) return const [];
    final first = mine.first;
    return mine.where((m) => first.feedingId != null ? m.feedingId == first.feedingId : m.timestamp == first.timestamp).toList();
  }

  @override
  Widget build(BuildContext context) {
    final pet = ref.list(petsProvider).where((p) => p.id == widget.petId).firstOrNull;
    final foods = ref.list(foodsProvider)..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final members = ref.list(membersProvider);
    final foodById = {for (final f in foods) f.id: f};
    final memberById = {for (final m in members) m.id: m.name};
    final last = _lastFeeding(ref.list(mealsProvider));
    lastResults.removeWhere((id, _) => !last.any((m) => m.id == id));

    // Start with a serving open for each kind served last time, with the same food.
    if (!prefilled && ref.watch(mealsProvider).hasValue) {
      prefilled = true;
      for (final m in last) {
        final form = FoodType.from(m.foodType) == FoodType.wet ? wet : dry;
        final f = foodById[m.foodId];
        if (!form.enabled && f != null) {
          form.enabled = true;
          form.select(f);
        }
      }
      if (!dry.enabled && !wet.enabled) dry.enabled = true;
    }

    final canSave =
        (dry.enabled || wet.enabled || lastResults.isNotEmpty || meds.isNotEmpty) &&
        (!dry.enabled || dry.isValid) &&
        (!wet.enabled || wet.isValid) &&
        meds.every((m) => m.isValid);

    return Scaffold(
      appBar: AppBar(title: Text('Feed ${pet?.name ?? ''}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Labeled('When', DateTimeField(value: when, onChanged: (v) => setState(() => when = v))),
          const SizedBox(height: 16),
          if (last.isNotEmpty) ...[
            CollapsibleCard(
              muted: true,
              title: 'Last meal',
              subtitle:
                  'Served ${formatDateTime(last.first.timestamp)}${memberById[last.first.memberId] != null ? ' by ${memberById[last.first.memberId]}' : ''}',
              expanded: lastExpanded,
              onToggle: () => setState(() => lastExpanded = !lastExpanded),
              children: [
                const Text('How much of it was eaten?'),
                for (final m in last)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${FoodType.from(m.foodType).label} · ${foodById[m.foodId]?.description ?? 'Food'}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Builder(
                        builder: (_) {
                          final r = lastResults[m.id] ?? (m.quartersEaten, m.liked);
                          return AmountAndLike(
                            quarters: r.$1,
                            liked: r.$2,
                            onQuarters: (q) => setState(() => lastResults[m.id] = (q, r.$2)),
                            onLiked: (l) => setState(() => lastResults[m.id] = (r.$1, l)),
                          );
                        },
                      ),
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
                      'This meal',
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(color: Theme.of(context).colorScheme.onPrimaryContainer, fontWeight: FontWeight.bold),
                    ),
                  ),
                  ServingCard(form: dry, foods: foods, onChanged: () => setState(() {})),
                  ServingCard(form: wet, foods: foods, onChanged: () => setState(() {})),
                  MedsSection(
                    forms: meds,
                    knownNames: knownMedNames(ref, widget.petId),
                    inFood: true,
                    title: '💊 Meds in this meal',
                    subtitle: 'A pill or medicine mixed into the food',
                    onChanged: () => setState(() {}),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (ref.list(stationsProvider) case final stations when stations.isNotEmpty) ...[
            StationChecks(stations: stations, selected: stationIds),
            const SizedBox(height: 16),
          ],
          Labeled('Who fed?', MemberPicker(members: members, selected: memberId, onChanged: (v) => setState(() => memberId = v))),
          const SizedBox(height: 16),
          TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: canSave
                ? () {
                    final time = when ?? nowMs();
                    final arrival = ref
                        .read(storeProvider)
                        .logFeeding(
                          petId: widget.petId,
                          lastMealResults: Map.of(lastResults),
                          servings: [dry, wet].where((f) => f.isValid).map((f) => f.toServing()).toList(),
                          memberId: memberId,
                          notes: notes.text.trim(),
                          timestamp: time,
                          meds: meds.map((m) => m.toDose(widget.petId, memberId, time)).toList(),
                          stationIds: stationIds,
                        );
                    if (arrival != null) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('🏠 Arrival logged at ${formatTime(arrival.timestamp)}')));
                    }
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
