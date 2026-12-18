// The month calendar with a colored dot on each day that has reminders: red if one
// was missed, blue for today, orange for tomorrow, grey later.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/reminder_logic.dart';
import '../notifications.dart';
import '../state.dart';
import '../util/format.dart';
import 'reminder_edit.dart';
import 'widgets.dart';

Color? statusDotColor(List<ReminderStatus> s) {
  if (s.isEmpty) return null;
  if (s.contains(ReminderStatus.missed)) return missedColor;
  if (s.contains(ReminderStatus.today)) return todayColor;
  if (s.contains(ReminderStatus.tomorrow)) return tomorrowColor;
  return laterColor;
}

/// The dot on the Calendar tab: red if a reminder was missed, blue if one is still due today.
Color? calendarBadgeColor(List<Reminder> reminders) {
  final now = nowMs();
  final today = DateTime.now();
  final active = reminders.where((r) => r.active);
  if (active.any((r) => hasMissed(r, now: now))) return missedColor;
  if (active.any((r) => occursOn(r, today) && statusOn(r, today, now: now) == ReminderStatus.today)) return todayColor;
  return null;
}

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});
  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> with WidgetsBindingObserver {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime selected = dateOnly(DateTime.now());
  bool? allowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkAllowed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the phone's settings: check again, so the warning goes away.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkAllowed();
  }

  void _checkAllowed() => Notifications.instance.permissionGranted().then((v) {
    if (mounted) setState(() => allowed = v);
  });

  @override
  Widget build(BuildContext context) {
    final reminders = ref.list(remindersProvider);
    final pets = {for (final p in ref.list(petsProvider)) p.id: p.name};
    final members = {for (final m in ref.list(membersProvider)) m.id: m.name};
    final now = nowMs();
    final active = reminders.where((r) => r.active).toList();
    int minuteOfDay(Reminder r) {
      final t = DateTime.fromMillisecondsSinceEpoch(r.timeMillis);
      return t.hour * 60 + t.minute;
    }

    final day = active.where((r) => occursOn(r, selected)).toList()..sort((a, b) => minuteOfDay(a).compareTo(minuteOfDay(b)));
    final paused = reminders.where((r) => !r.active).toList();
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: const Text('Meds & appointments')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => open(ReminderEditScreen(day: selected)),
        tooltip: 'Add reminder',
        child: const Icon(Icons.add),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (allowed == false)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    const Text(
                      "Reminders can't pop up yet. Allow notifications so you don't miss meds. If the phone doesn't ask, its settings open: turn on notifications for Pet Tracker there.",
                    ),
                    FilledButton(
                      onPressed: () async {
                        final ok = await Notifications.instance.requestPermissionOrOpenSettings();
                        if (mounted) setState(() => allowed = ok);
                      },
                      child: const Text('Allow notifications'),
                    ),
                  ],
                ),
              ),
            ),
          Row(
            spacing: 14,
            children: [
              for (final (c, label) in [(missedColor, 'Missed'), (todayColor, 'Today'), (tomorrowColor, 'Tomorrow')])
                Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                    Text(' $label', style: Theme.of(context).textTheme.labelMedium),
                  ],
                ),
            ],
          ),
          _monthGrid(
            context,
            (d) => statusDotColor([
              for (final r in active)
                if (occursOn(r, d)) statusOn(r, d, now: now),
            ]),
          ),
          const SizedBox(height: 8),
          Text(formatFullDate(selected), style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (day.isEmpty) const EmptyState('📅', 'Nothing this day', 'Tap + to add a med, vet visit, or feeding reminder.'),
          for (final r in day) _row(context, r, statusOn(r, selected, now: now), pets, members, () => open(ReminderEditScreen(reminderId: r.id))),
          if (paused.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Turned off', style: Theme.of(context).textTheme.titleSmall),
            for (final r in paused) _row(context, r, null, pets, members, () => open(ReminderEditScreen(reminderId: r.id))),
          ],
          const SizedBox(height: 72),
        ],
      ),
    );
  }

  Widget _monthGrid(BuildContext context, Color? Function(DateTime) dot) {
    final scheme = Theme.of(context).colorScheme;
    final today = dateOnly(DateTime.now());
    final offset = DateTime(month.year, month.month, 1).weekday % 7; // Sunday first
    final days = DateTime(month.year, month.month + 1, 0).day;
    final rows = (offset + days + 6) ~/ 7;
    return Column(
      children: [
        Row(
          children: [
            IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Text(DateFormat.yMMMM().format(month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            ),
            IconButton(onPressed: () => setState(() => month = DateTime(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right)),
          ],
        ),
        Row(
          children: [
            for (final d in ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
              Expanded(
                child: Text(d, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
              ),
          ],
        ),
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final n = row * 7 + col - offset + 1;
                      if (n < 1 || n > days) return const SizedBox();
                      final date = DateTime(month.year, month.month, n);
                      final isSelected = date == selected;
                      final c = dot(date);
                      return AspectRatio(
                        aspectRatio: 1,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => setState(() => selected = date),
                            child: Ink(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isSelected ? scheme.primary : (date == today ? scheme.primaryContainer : null),
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Text('$n', style: TextStyle(color: isSelected ? scheme.onPrimary : scheme.onSurface)),
                                  if (c != null)
                                    Positioned(
                                      bottom: 4,
                                      child: Container(
                                        width: 7,
                                        height: 7,
                                        decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _row(BuildContext context, Reminder r, ReminderStatus? status, Map<String, String> pets, Map<String, String> members, VoidCallback onTap) {
    final kind = ReminderKind.from(r.kind);
    final who = r.assignees.map((id) => members[id]).whereType<String>().toList();
    final details = [
      formatTime(r.timeMillis),
      Repeat.from(r.repeat).label,
      if (pets[r.petId] != null) pets[r.petId]!,
      if (who.isNotEmpty) 'for ${who.join(' & ')}',
    ].join(' · ');
    final store = ref.read(storeProvider);
    final at = occurrenceOn(r, selected);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Text(kind.emoji, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.title, style: Theme.of(context).textTheme.titleMedium),
                    Text(details, style: Theme.of(context).textTheme.bodySmall),
                    if (status == ReminderStatus.missed)
                      Text(
                        'Missed',
                        style: TextStyle(color: missedColor, fontWeight: FontWeight.w600),
                      ),
                    if (status == ReminderStatus.done)
                      Text(
                        '✓ Done',
                        style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              if (status == ReminderStatus.missed || status == ReminderStatus.today || status == ReminderStatus.past)
                FilledButton.tonal(onPressed: () => store.setReminderDone(r, at, true), child: const Text('Done')),
              if (status == ReminderStatus.done) TextButton(onPressed: () => store.setReminderDone(r, at, false), child: const Text('Undo')),
            ],
          ),
        ),
      ),
    );
  }
}
