// The kid-friendly look: big, bright and simple. It's the Basic mode look (Advanced
// mode keeps the regular screens). Tabs: the pets (with their one-tap buttons) and
// feeding stations, the calendar, and for someone doing chores, my jobs and my stars. It reads and writes the same household data as the regular look, so
// everything a kid logs still shows up in the pet's history and the vet report.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/chores.dart';
import '../data/models.dart';
import '../data/reminder_logic.dart';
import '../state.dart';
import '../util/format.dart';
import 'calendar.dart';
import 'chores.dart';
import 'pet_detail.dart';
import 'quick.dart';
import 'report.dart';
import 'settings.dart';
import 'stations.dart';
import 'widgets.dart';

/// Bright colors, rounder shapes and bigger text.
ThemeData kidTheme(Brightness b) {
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFFFF8A00), brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.vibrant);
  // Bigger text, colored for the phone's light or dark setting. (The bare text geometry
  // has no colors, which left names white on a light background.)
  final base = ThemeData(colorScheme: scheme);
  return ThemeData(
    colorScheme: scheme,
    textTheme: Typography.englishLike2021.merge(base.textTheme).apply(fontSizeFactor: 1.15, bodyColor: scheme.onSurface, displayColor: scheme.onSurface),
    cardTheme: const CardThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24)))),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        shape: const StadiumBorder(),
      ),
    ),
  );
}

class KidHome extends ConsumerStatefulWidget {
  const KidHome({super.key});
  @override
  ConsumerState<KidHome> createState() => _KidHomeState();
}

class _KidHomeState extends ConsumerState<KidHome> {
  int tab = 0;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.list(membersProvider);
    final me = members.where((m) => m.id == ref.watch(currentMemberIdProvider)).firstOrNull;
    final open = ref.watch(myOpenChoresProvider);
    // My jobs and My stars only for someone who does chores.
    final jobs = me != null && me.chores && ref.watch(choresOnProvider);
    Widget icon(String emoji) => Text(emoji, style: const TextStyle(fontSize: 28));
    final pages = <(String, Widget, Widget)>[
      if (jobs)
        (
          'My jobs',
          Badge(isLabelVisible: open > 0, label: Text('$open'), child: icon('🧹')),
          _MyJobs(me: me),
        ),
      ('Pets', icon('🐾'), const _Pets()),
      if (jobs && ref.watch(chorePointsProvider)) ('My stars', icon('⭐'), _MyStars(me: me)),
      // Regular-size text: the calendar grid is laid out for it.
      (
        'Calendar',
        icon('📅'),
        Builder(
          builder: (context) => Theme(data: ThemeData(colorScheme: Theme.of(context).colorScheme), child: const CalendarScreen()),
        ),
      ),
    ];
    if (tab >= pages.length) tab = 0;
    // The calendar has its own title bar.
    final onCalendar = pages[tab].$1 == 'Calendar';
    return Theme(
      data: kidTheme(Theme.of(context).brightness),
      child: Builder(
        builder: (context) => Scaffold(
          appBar: onCalendar && me != null
              ? null
              : AppBar(
                  title: Text(me == null ? 'Hi there! 👋' : 'Hi ${me.name}! 👋', style: Theme.of(context).textTheme.headlineSmall),
                  actions: [
                    IconButton(tooltip: "Share today's report", icon: const Icon(Icons.share), onPressed: () => showDayReport(context, ref)),
                    IconButton(
                      tooltip: 'Settings',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
                    ),
                  ],
                ),
          body: me == null && members.isNotEmpty
              ? _WhoAreYou(members: members)
              : IndexedStack(index: tab, children: [for (final p in pages) p.$3]),
          bottomNavigationBar: me == null && members.isNotEmpty
              ? null
              : NavigationBar(
                  height: 76,
                  selectedIndex: tab,
                  onDestinationSelected: (i) => setState(() => tab = i),
                  destinations: [for (final (label, i, _) in pages) NavigationDestination(icon: i, label: label)],
                ),
        ),
      ),
    );
  }
}

class _WhoAreYou extends ConsumerWidget {
  const _WhoAreYou({required this.members});
  final List<Member> members;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text('Who are you?', style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
      const SizedBox(height: 16),
      for (final m in members)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton(onPressed: () => ref.read(currentMemberIdProvider.notifier).set(m.id), child: Text(m.name)),
        ),
    ],
  );
}

class _MyJobs extends ConsumerWidget {
  const _MyJobs({required this.me});
  final Member me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(choreBookProvider);
    final names = {for (final m in ref.list(membersProvider)) m.id: m.name};
    final petNames = {for (final p in ref.list(petsProvider)) p.id: p.name};
    final stationNames = {for (final s in ref.list(stationsProvider)) s.id: s.name};
    final now = nowMs();
    final mine = book.day(DateTime.now(), now).where((cd) => cd.doers.contains(me.id)).toList();
    final done = mine.where((cd) => cd.state.finished).length;
    final toCheck = !ref.watch(chorePointsProvider) ? const <ChoreDay>[] : book.awaitingCheck(now).where((cd) => cd.canValidate(me.id)).toList();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Text(
                  mine.isEmpty
                      ? 'No jobs today! 🎉'
                      : done == mine.length
                      ? 'All done! You rock! 🎉'
                      : '$done of ${mine.length} jobs done',
                  style: text.headlineSmall,
                ),
                if (mine.isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: LinearProgressIndicator(value: done / mine.length, minHeight: 16),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        for (final cd in mine) _JobCard(cd: cd, title: choreTitle(cd.chore, petNames, stationNames), names: names),
        if (toCheck.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Can you check these? 🔍', style: text.titleLarge),
          Text('Look and see if the job got done. Then the stars count!', style: text.bodyMedium),
          for (final cd in toCheck)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    EmojiText(choreTitle(cd.chore, petNames, stationNames), style: text.titleMedium),
                    Text(
                      '${names[cd.doneBy ?? cd.creditTo] ?? 'Someone'} did it '
                      '${dateOnly(cd.day) == dateOnly(DateTime.now()) ? 'at ${formatTime(cd.doneAt!)}' : formatDateTime(cd.doneAt!)}',
                    ),
                    FilledButton.icon(
                      onPressed: () => ref.read(storeProvider).validateChore(cd.chore, cd.day, me.id),
                      icon: const Text('👍', style: TextStyle(fontSize: 22)),
                      label: const Text('Yes, it\'s done!'),
                    ),
                  ],
                ),
              ),
            ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

class _JobCard extends ConsumerWidget {
  const _JobCard({required this.cd, required this.title, required this.names});
  final ChoreDay cd;
  final String title;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final kind = ChoreKind.from(cd.chore.kind);
    final label = title.replaceFirst('${kind.emoji} ', '');
    final pts = ref.watch(chorePointsProvider);
    final worth = pts ? ' · ${cd.chore.points} ⭐' : '';
    final (color, line) = switch (cd.state) {
      ChoreState.done || ChoreState.late when !pts => (Colors.green, 'Done! 🎉'),
      ChoreState.done || ChoreState.late when cd.validated => (Colors.green, 'Done! +${cd.points} ⭐'),
      ChoreState.done || ChoreState.late => (Colors.orange, 'Done! ✋ Waiting for someone to check it'),
      ChoreState.excused => (scheme.outline, 'Day off from this one 🏖️'),
      ChoreState.upcoming => (scheme.onSurfaceVariant, 'Do it by ${formatTime(cd.due)}$worth'),
      ChoreState.due => (scheme.primary, 'Time to do it!$worth'),
      ChoreState.overdue => (Colors.red, pts ? 'Oops, it\'s late! Still worth ${(cd.chore.points + 1) ~/ 2} ⭐' : 'Oops, it\'s late! Do it now'),
    };
    return Card(
      color: cd.state.finished ? scheme.surfaceContainerLow : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onLongPress: () => choreActions(context, ref, cd),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            spacing: 16,
            children: [
              EmojiText(cd.state.finished ? '✅' : kind.emoji, style: const TextStyle(fontSize: 48)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    EmojiText(label, style: text.titleLarge),
                    Text(line, style: text.bodyLarge?.copyWith(color: color, fontWeight: FontWeight.w600)),
                    if (!cd.state.finished)
                      FilledButton(onPressed: () => doChore(context, ref, cd), child: const Text('I did it! 🙌')),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pets extends ConsumerWidget {
  const _Pets();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pets = ref.list(petsProvider)..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final stations = ref.list(stationsProvider);
    final fills = ref.list(stationFeedingsProvider);
    final names = {for (final m in ref.list(membersProvider)) m.id: m.name};
    final now = nowMs();
    if (pets.isEmpty) return const Center(child: EmptyState('🐾', 'No pets yet', 'A grown-up can add them in Settings.'));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final pet in pets)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  InkWell(
                    onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PetDetailScreen(petId: pet.id))),
                    child: Row(
                      spacing: 12,
                      children: [
                        PetAvatar(pet, size: 72),
                        Expanded(child: Text(pet.name, style: Theme.of(context).textTheme.headlineMedium)),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                  ),
                  // Regular-size labels, so the button grid fits.
                  Theme(
                    data: ThemeData(colorScheme: Theme.of(context).colorScheme),
                    child: QuickActions(pet: pet, onArrived: (_) {}),
                  ),
                ],
              ),
            ),
          ),
        if (stations.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Feeding stations', style: Theme.of(context).textTheme.titleLarge),
          for (final st in stations)
            Card(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                      leading: const Text('🥣', style: TextStyle(fontSize: 36)),
                      title: Text(st.name, style: Theme.of(context).textTheme.titleLarge),
                      subtitle: Text(stationStatus(st.id, fills, names, now)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => StationScreen(stationId: st.id))),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      // Regular-size labels, so the button grid fits.
                      child: Theme(
                        data: ThemeData(colorScheme: Theme.of(context).colorScheme),
                        child: StationActions(station: st),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _MyStars extends ConsumerWidget {
  const _MyStars({required this.me});
  final Member me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = ref.watch(choreBookProvider);
    final doing = ref.list(membersProvider).where((m) => m.chores).toList();
    final now = nowMs();
    final week = book.points(weekStart(DateTime.now()), now);
    final waiting = book.awaitingCheck(now).where((cd) => cd.creditTo == me.id).fold(0, (a, cd) => a + cd.points);
    final streak = book.streak(now, memberId: me.id);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final ranked = [...doing]..sort((a, b) => (week[b.id] ?? 0).compareTo(week[a.id] ?? 0));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: scheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Text('⭐', style: TextStyle(fontSize: 64)),
                Text('${week[me.id] ?? 0}', style: text.displayMedium?.copyWith(fontWeight: FontWeight.bold)),
                Text('stars this week', style: text.titleMedium),
                if (waiting > 0) Text('+ $waiting waiting for a check ✋', style: text.bodyLarge),
              ],
            ),
          ),
        ),
        Card(
          color: scheme.tertiaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              spacing: 16,
              children: [
                const Text('🔥', style: TextStyle(fontSize: 48)),
                Expanded(
                  child: Text(
                    streak == 0 ? 'Do all your jobs today to start a streak!' : '${plural(streak, 'day')} in a row!',
                    style: text.titleLarge,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('This week', style: text.titleLarge),
        for (final (i, m) in ranked.indexed)
          Card(
            color: m.id == me.id ? scheme.secondaryContainer : null,
            child: ListTile(
              leading: Text(i < 3 && (week[m.id] ?? 0) > 0 ? ['🥇', '🥈', '🥉'][i] : '🙂', style: const TextStyle(fontSize: 32)),
              title: Text(m.name, style: text.titleMedium),
              trailing: Text('${week[m.id] ?? 0} ⭐', style: text.titleLarge),
            ),
          ),
        const SizedBox(height: 8),
        Text('Stars start over on Sunday.', style: text.bodyMedium, textAlign: TextAlign.center),
        const SizedBox(height: 24),
      ],
    );
  }
}
