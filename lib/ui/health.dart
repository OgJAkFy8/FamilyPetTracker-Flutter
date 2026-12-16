// Logging vomit, poop, pee, hairballs and so on (several at once, with counts), and
// medicine given by pill, injection, liquid or cream.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import 'feed.dart';
import 'widgets.dart';

class HealthScreen extends ConsumerStatefulWidget {
  const HealthScreen({super.key, required this.petId});
  final String petId;
  @override
  ConsumerState<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends ConsumerState<HealthScreen> {
  final counts = {for (final t in HealthType.symptoms) t: 0};
  final notes = TextEditingController();
  final meds = <MedForm>[];
  String? photoPath, memberId;
  int? when;

  @override
  void initState() {
    super.initState();
    memberId = ref.read(currentMemberIdProvider);
  }

  @override
  void dispose() {
    notes.dispose();
    for (final m in meds) {
      m.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pet = ref.list(petsProvider).where((p) => p.id == widget.petId).firstOrNull;
    final members = ref.list(membersProvider);
    final total = counts.values.fold(0, (a, b) => a + b);
    final other = counts[HealthType.other]! > 0;
    final canSave = (total > 0 || meds.isNotEmpty) && meds.every((m) => m.isValid) && (!other || notes.text.trim().isNotEmpty);
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text('Health & meds · ${pet?.name ?? ''}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('What happened? Tap each one, and use + if it happened more than once.', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          for (final t in HealthType.symptoms)
            Card(
              color: counts[t]! > 0 ? scheme.primaryContainer : scheme.surfaceContainerLow,
              child: InkWell(
                onTap: () => setState(() => counts[t] = counts[t]! > 0 ? 0 : 1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  child: Row(
                    children: [
                      Expanded(child: EmojiText('${t.emoji}  ${t.label}', style: Theme.of(context).textTheme.titleMedium)),
                      CountStepper(value: counts[t]!, onChanged: (v) => setState(() => counts[t] = v)),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          MedsSection(
            forms: meds,
            knownNames: knownMedNames(ref, widget.petId),
            inFood: false,
            title: '💊 Medication',
            subtitle: 'Pill, injection, liquid, or cream',
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: 16),
          Labeled('When', DateTimeField(value: when, onChanged: (v) => setState(() => when = v))),
          const SizedBox(height: 16),
          TextField(
            controller: notes,
            minLines: 2,
            maxLines: 5,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: other ? 'Describe it' : 'Notes (color, amount, where...)', border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          Labeled('Photo', PhotoField(path: photoPath, onChanged: (p) => setState(() => photoPath = p))),
          const SizedBox(height: 16),
          Labeled('Who found it?', MemberPicker(members: members, selected: memberId, onChanged: (v) => setState(() => memberId = v))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: canSave
                ? () {
                    final time = when ?? nowMs();
                    var photoUsed = false;
                    final events = [
                      for (final t in HealthType.symptoms)
                        if (counts[t]! > 0)
                          HealthEvent(
                            petId: widget.petId,
                            type: t.key,
                            count: counts[t]!,
                            notes: notes.text.trim(),
                            // Attach the photo to one entry, so deleting another keeps it.
                            photoPath: photoUsed
                                ? null
                                : (() {
                                    photoUsed = true;
                                    return photoPath;
                                  })(),
                            memberId: memberId,
                            timestamp: time,
                          ),
                    ];
                    ref.read(storeProvider).logHealth(events, meds.map((m) => m.toDose(widget.petId, memberId, time)).toList());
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
