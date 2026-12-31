// Trends for one pet: this week next to its usual week, a calendar with a dot for each
// kind of event, and day-by-day bars. Outdoor pets get a sightings calendar instead.

import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/insights.dart';
import '../data/models.dart';
import '../data/reminder_logic.dart';
import '../data/trends.dart';
import '../state.dart';
import '../util/format.dart';
import 'entry_card.dart';
import 'widgets.dart';

/// Checked for telling apart with color blindness, on light and dark screens. Each kind
/// also keeps its own place in a day's dots.
Color trendColor(BuildContext context, TrendKind k) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (k) {
    TrendKind.pee => dark ? const Color(0xFFC98F00) : const Color(0xFFE0A100),
    TrendKind.poop => dark ? const Color(0xFFA8552C) : const Color(0xFF8F4A22),
    TrendKind.vomit => dark ? const Color(0xFF17A673) : const Color(0xFF1BAF7A),
    TrendKind.meds => dark ? const Color(0xFFD65AA8) : const Color(0xFFD64A9A),
    TrendKind.walks => dark ? const Color(0xFF3F86E0) : const Color(0xFF2A78D6),
    TrendKind.other => laterColor,
  };
}

class TrendsScreen extends ConsumerStatefulWidget {
  const TrendsScreen({super.key, required this.petId});
  final String petId;
  @override
  ConsumerState<TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends ConsumerState<TrendsScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime selected = dateOnly(DateTime.now());

  /// The event whose daily bars are open.
  TrendKind? open;

  void _select(DateTime day) => setState(() {
    selected = day;
    month = DateTime(day.year, day.month);
  });

  @override
  Widget build(BuildContext context) {
    final pet = ref.list(petsProvider).where((p) => p.id == widget.petId).firstOrNull;
    if (pet == null) return Scaffold(appBar: AppBar(), body: const SizedBox());
    return Scaffold(
      appBar: AppBar(title: Text(pet.outdoor ? '${pet.name}: sightings' : '${pet.name}: trends')),
      body: ListView(padding: const EdgeInsets.all(16), children: pet.outdoor ? _sightings(context, pet) : _trends(context, pet)),
    );
  }

  Map<String, String> get _memberNames => {for (final m in ref.list(membersProvider)) m.id: m.name};

  List<Widget> _trends(BuildContext context, Pet pet) {
    final health = ref.list(healthProvider).where((h) => h.petId == pet.id && !HealthType.from(h.type).care).toList();
    final meds = ref.list(medsProvider).where((d) => d.petId == pet.id).toList();
    final walks = ref.list(walksProvider).where((w) => w.petId == pet.id).toList();
    final now = nowMs();
    final events = trendEvents(pet.id, health: health, meds: meds, walks: walks);
    final kinds = trendKinds(pet, events);
    final byDay = countsByDay(events);
    final dots = [...kinds, if (events.any((e) => e.kind == TrendKind.other)) TrendKind.other];
    final names = _memberNames;
    final small = Theme.of(context).textTheme.bodySmall;

    return [
      const SectionLabel('Last 7 days'),
      Text('Next to an average week, from up to 4 weeks before. Tap one to see it day by day.', style: small),
      const SizedBox(height: 8),
      for (var i = 0; i < kinds.length; i += 2) ...[
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final k in kinds.skip(i).take(2)) Expanded(child: _weekCard(context, k, weekVsUsual(events, k, now))),
              if (i + 1 == kinds.length) const Spacer(),
            ],
          ),
        ),
        if (kinds.skip(i).take(2).contains(open)) _DailyBars(kind: open!, days: lastDays(now, 28), byDay: byDay, selected: selected, onDay: _select),
      ],
      const SizedBox(height: 16),
      const SectionLabel('Calendar'),
      const SizedBox(height: 4),
      Wrap(
        spacing: 14,
        runSpacing: 4,
        children: [
          for (final k in dots)
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                Dot(trendColor(context, k), size: 9),
                Text(k.label, style: Theme.of(context).textTheme.labelMedium),
              ],
            ),
        ],
      ),
      _calendar(
        (d) => [
          for (final k in dots) (byDay[d]?[k] ?? 0) > 0 ? trendColor(context, k) : null,
        ],
        (d) => [
          for (final k in dots)
            if ((byDay[d]?[k] ?? 0) > 0) '${k.label} ${byDay[d]![k]}',
        ].join(', '),
      ),
      ..._dayEntries([
        for (final h in health) Entry.health(h, names),
        for (final d in meds) Entry.med(d, names),
        for (final w in walks) Entry.walk(w, names),
      ], 'Nothing logged this day.'),
    ];
  }

  List<Widget> _sightings(BuildContext context, Pet pet) {
    final presence = ref.list(presenceProvider).where((p) => p.petId == pet.id).toList();
    final visits = ref.list(stationVisitsProvider).where((v) => v.petId == pet.id).toList();
    final now = nowMs();
    final seen = sightings(pet.id, presence: presence, visits: visits).where((t) => t <= now).toList();
    final days = seen.map(dayOf).toSet();
    final week = lastDays(now, 7).where(days.contains).length;
    final names = _memberNames;
    final bowlNames = {for (final b in allBowls(ref.list(petsProvider), ref.list(stationsProvider))) b.id: b.name};
    final color = Theme.of(context).colorScheme.primary;

    return [
      Card(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [
              Text(seen.isEmpty ? 'Not seen yet' : 'Last seen ${daysAgo(seen.first, now)}', style: Theme.of(context).textTheme.headlineSmall),
              Text(
                seen.isEmpty
                    ? 'Tapping Seen, Arrived, Left or feeding ${pet.name} counts as a sighting.'
                    : '${_capitalized(clockTime(seen.first, now))} · seen on $week of the last 7 days',
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        spacing: 5,
        children: [Dot(color, size: 9), Text('Seen that day', style: Theme.of(context).textTheme.labelMedium)],
      ),
      _calendar((d) => [days.contains(d) ? color : null], (d) => days.contains(d) ? 'seen' : ''),
      ..._dayEntries([
        for (final p in presence) Entry.presence(p, names),
        for (final v in visits) Entry.seen(v, bowlNames, names),
      ], '${pet.name} wasn’t logged as seen this day.'),
    ];
  }

  /// A month with each day's [dots] under its number. A dot's place never changes, so a
  /// missing one leaves a gap.
  Widget _calendar(List<Color?> Function(DateTime) dots, String Function(DateTime) label) {
    final scheme = Theme.of(context).colorScheme;
    final today = dateOnly(DateTime.now());
    final shape = BorderRadius.circular(10);
    return MonthGrid(
      month: month,
      lastMonth: today,
      onMonth: (m) => setState(() => month = m),
      onDay: _select,
      dayShape: RoundedRectangleBorder(borderRadius: shape),
      day: (d) {
        final all = dots(d);
        return Semantics(
          label: label(d),
          selected: d == selected,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: shape,
              color: d == today ? scheme.surfaceContainerHighest : null,
              border: d == selected ? Border.all(color: scheme.primary, width: 2) : null,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Text('${d.day}', style: TextStyle(fontSize: 13, height: 1.2, color: d.isAfter(today) ? scheme.onSurfaceVariant : scheme.onSurface)),
                  for (var i = 0; i < all.length; i += 3)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 2,
                      children: [for (final c in all.skip(i).take(3)) Dot(c ?? Colors.transparent, size: 8)],
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _dayEntries(List<Entry> entries, String nothing) {
    final day = entries.where((e) => dayOf(e.time) == selected).toList()..sort((a, b) => a.time.compareTo(b.time));
    return [
      const SizedBox(height: 12),
      Text(formatFullDate(selected), style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      if (day.isEmpty) Text(nothing, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
      for (final e in day) EntryCard(e),
      const SizedBox(height: 24),
    ];
  }

  Widget _weekCard(BuildContext context, TrendKind k, WeekVsUsual w) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isOpen = open == k;
    return Card(
      color: isOpen ? scheme.secondaryContainer : scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => open = isOpen ? null : k),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 6,
                children: [
                  Dot(trendColor(context, k), size: 10),
                  Expanded(child: EmojiText('${k.label} ${k.emoji}', style: text.titleSmall)),
                  Icon(isOpen ? Icons.expand_less : Icons.expand_more, size: 18, color: scheme.onSurfaceVariant),
                ],
              ),
              Text('${w.count}', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
              Text(w.usualLabel, style: text.bodySmall),
              switch (w.compared) {
                null => const SizedBox(),
                Compared.same => Text('About the same', style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                final c => Row(
                  spacing: 4,
                  children: [
                    Icon(c == Compared.more ? Icons.arrow_upward : Icons.arrow_downward, size: 14),
                    Flexible(
                      child: Text(
                        c == Compared.more ? 'More than usual' : 'Fewer than usual',
                        style: text.bodySmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              },
            ],
          ),
        ),
      ),
    );
  }
}

/// One bar a day for one kind of event. Tapping a day picks it.
class _DailyBars extends StatelessWidget {
  const _DailyBars({required this.kind, required this.days, required this.byDay, required this.selected, required this.onDay});
  final TrendKind kind;
  final List<DateTime> days;
  final Map<DateTime, Map<TrendKind, int>> byDay;
  final DateTime selected;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    int count(DateTime d) => byDay[d]?[kind] ?? 0;
    final most = days.map(count).reduce(max);
    final total = days.map(count).fold(0, (a, b) => a + b);
    const height = 64.0;
    return Card(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${kind.label}, last ${days.length} days', style: Theme.of(context).textTheme.titleSmall),
            Text(total == 0 ? 'None logged' : '$total in all · most in a day: $most', style: small),
            const SizedBox(height: 8),
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final d in days)
                    Expanded(
                      child: Semantics(
                        label: '${DateFormat.MMMd().format(d)}: ${count(d)}',
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onDay(d),
                          child: Container(
                            color: d == selected ? scheme.surfaceContainerHighest : null,
                            padding: const EdgeInsets.symmetric(horizontal: 1),
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              height: most == 0 ? 0 : height * count(d) / most,
                              decoration: BoxDecoration(
                                color: trendColor(context, kind),
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(height: 1, color: scheme.outlineVariant),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(DateFormat.MMMd().format(days.first), style: small),
                Expanded(
                  child: Text(
                    days.contains(selected) ? '${DateFormat.MMMd().format(selected)}: ${count(selected)}' : '',
                    textAlign: TextAlign.center,
                    style: small?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.bold),
                  ),
                ),
                Text('Today', style: small),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _capitalized(String s) => s[0].toUpperCase() + s.substring(1);
