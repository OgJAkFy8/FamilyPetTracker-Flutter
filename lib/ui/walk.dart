// Logging a walk: start a timer when you head out, or enter the time and distance after.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state.dart';
import '../util/format.dart';
import 'widgets.dart';

class WalkScreen extends ConsumerStatefulWidget {
  const WalkScreen({super.key, required this.petId});
  final String petId;
  @override
  ConsumerState<WalkScreen> createState() => _WalkScreenState();
}

class _WalkScreenState extends ConsumerState<WalkScreen> {
  int? when;
  int? timerStart;
  Timer? _tick;
  int minutes = 0;
  final miles = TextEditingController();
  final notes = TextEditingController();
  String? memberId;

  @override
  void initState() {
    super.initState();
    memberId = ref.read(currentMemberIdProvider);
  }

  @override
  void dispose() {
    _tick?.cancel();
    miles.dispose();
    notes.dispose();
    super.dispose();
  }

  void _start() {
    setState(() {
      timerStart = nowMs();
      when = null;
    });
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  void _stop() {
    _tick?.cancel();
    setState(() {
      minutes = ((nowMs() - timerStart!) / 60000).round().clamp(1, 24 * 60);
      when = timerStart;
      timerStart = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pet = ref.list(petsProvider).where((p) => p.id == widget.petId).firstOrNull;
    final members = ref.list(membersProvider);
    final running = timerStart != null;
    final distance = double.tryParse(miles.text.trim()) ?? 0;
    final canSave = !running && (minutes > 0 || distance > 0);

    String elapsed() {
      final s = ((nowMs() - timerStart!) / 1000).floor();
      return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    }

    return Scaffold(
      appBar: AppBar(title: Text('Walk ${pet?.name ?? ''}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                spacing: 8,
                children: [
                  Text(
                    running ? elapsed() : (minutes > 0 ? walkSummary(minutes, 0) : 'Heading out now?'),
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  if (running) Text('Started ${formatTime(timerStart!)}. Keep this screen open, or come back and tap Stop.'),
                  FilledButton.icon(
                    onPressed: running ? _stop : _start,
                    icon: Icon(running ? Icons.stop : Icons.play_arrow),
                    label: Text(running ? 'Stop' : 'Start timer'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Or enter it after the walk', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Labeled('Started', DateTimeField(value: when, onChanged: running ? (_) {} : (v) => setState(() => when = v))),
          const SizedBox(height: 16),
          Labeled(
            'How long',
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final m in [10, 15, 20, 30, 45, 60])
                        ChoiceChip(label: Text('$m min'), selected: minutes == m, onSelected: running ? null : (_) => setState(() => minutes = m)),
                    ],
                  ),
                ),
                CountStepper(value: minutes, onChanged: (v) => setState(() => minutes = v)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: miles,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Distance in miles (optional)', border: OutlineInputBorder(), suffixText: 'mi'),
          ),
          const SizedBox(height: 16),
          Labeled('Who walked?', MemberPicker(members: members, selected: memberId, onChanged: (v) => setState(() => memberId = v))),
          const SizedBox(height: 16),
          TextField(
            controller: notes,
            decoration: const InputDecoration(labelText: 'Notes (pee, poop, met another dog...)', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: canSave
                ? () {
                    ref
                        .read(storeProvider)
                        .logWalk(
                          Walk(
                            petId: widget.petId,
                            minutes: minutes,
                            meters: (distance * metersPerMile).round(),
                            memberId: memberId,
                            notes: notes.text.trim(),
                            timestamp: when ?? nowMs() - minutes * 60000,
                          ),
                        );
                    Navigator.pop(context);
                  }
                : null,
            child: const Text('Save walk'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
