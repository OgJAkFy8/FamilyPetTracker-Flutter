import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'widgets.dart';

class ReminderEditScreen extends ConsumerStatefulWidget {
  const ReminderEditScreen({super.key, this.reminderId, this.day, this.initialPetId});
  final String? reminderId;
  final DateTime? day;
  final String? initialPetId;
  @override
  ConsumerState<ReminderEditScreen> createState() => _ReminderEditScreenState();
}

class _ReminderEditScreenState extends ConsumerState<ReminderEditScreen> {
  final title = TextEditingController();
  final notes = TextEditingController();
  ReminderKind kind = ReminderKind.medication;
  Repeat repeat = Repeat.none;
  String? petId;
  late DateTime date;
  TimeOfDay time = const TimeOfDay(hour: 8, minute: 0);
  List<String> assignees = [];
  bool active = true;
  Reminder? existing;

  @override
  void initState() {
    super.initState();
    petId = widget.initialPetId;
    date = widget.day ?? DateTime.now();
    existing = (ref.read(remindersProvider).value ?? const <Reminder>[]).where((r) => r.id == widget.reminderId).firstOrNull;
    final r = existing;
    if (r != null) {
      final at = DateTime.fromMillisecondsSinceEpoch(r.timeMillis);
      title.text = r.title;
      notes.text = r.notes;
      kind = ReminderKind.from(r.kind);
      repeat = Repeat.from(r.repeat);
      petId = r.petId;
      date = at;
      time = TimeOfDay.fromDateTime(at);
      assignees = [...r.assignees];
      active = r.active;
    }
  }

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pets = ref.list(petsProvider);
    final members = ref.list(membersProvider);
    final r = existing;
    return Scaffold(
      appBar: AppBar(
        title: Text(r == null ? 'New reminder' : 'Edit reminder'),
        actions: [
          if (r != null)
            IconButton(
              tooltip: 'Delete reminder',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (!await confirmDelete(context, 'this reminder')) return;
                ref.read(storeProvider).deleteReminder(r);
                if (context.mounted) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Labeled(
            'Type',
            Wrap(
              spacing: 8,
              children: [
                for (final k in ReminderKind.values)
                  ChoiceChip(label: Text('${k.emoji} ${k.label}'), selected: kind == k, onSelected: (_) => setState(() => kind = k)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: title,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: switch (kind) {
                ReminderKind.medication => 'Medicine and dose',
                ReminderKind.appointment => 'Appointment (vet, groomer...)',
                ReminderKind.feeding => 'Which meal',
                ReminderKind.other => 'What to remember',
              },
            ),
          ),
          if (pets.isNotEmpty) ...[
            const SizedBox(height: 16),
            Labeled(
              'Pet',
              Wrap(
                spacing: 8,
                children: [
                  for (final p in pets)
                    ChoiceChip(label: Text(p.name), selected: p.id == petId, onSelected: (_) => setState(() => petId = p.id == petId ? null : p.id)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Labeled(
            'When',
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: () async {
                    final d = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime(2100));
                    if (d != null) setState(() => date = d);
                  },
                  child: Text(formatDate(date)),
                ),
                OutlinedButton(
                  onPressed: () async {
                    final t = await showTimePicker(context: context, initialTime: time);
                    if (t != null) setState(() => time = t);
                  },
                  child: Text(time.format(context)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Labeled(
            'Repeat',
            Wrap(
              spacing: 8,
              children: [
                for (final x in Repeat.values) ChoiceChip(label: Text(x.label), selected: repeat == x, onSelected: (_) => setState(() => repeat = x)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Labeled(
            "Whose job? (none, one or several; it rings only on their phones)",
            MultiMemberPicker(members: members, selected: assignees, onChanged: (v) => setState(() => assignees = v)),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder()),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Reminder on'),
            value: active,
            onChanged: (v) => setState(() => active = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: title.text.trim().isEmpty
                ? null
                : () {
                    final millis = DateTime(date.year, date.month, date.day, time.hour, time.minute).millisecondsSinceEpoch;
                    ref
                        .read(storeProvider)
                        .saveReminder(
                          Reminder(
                            id: existing?.id,
                            petId: petId,
                            title: title.text.trim(),
                            kind: kind.key,
                            timeMillis: millis,
                            repeat: repeat.key,
                            assignees: assignees,
                            notes: notes.text.trim(),
                            active: active,
                            doneThrough: existing?.doneThrough ?? 0,
                          ),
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
