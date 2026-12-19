// Chores: today's jobs for the person holding this phone, everyone's jobs for the
// head of household, and setting chores up. Points and streaks only when turned on
// in Settings.
// Only shown once someone has been moved into Settings → Chores.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/chores.dart';
import '../data/models.dart';
import '../data/reminder_logic.dart';
import '../state.dart';
import '../util/format.dart';
import 'quick.dart';
import 'station_sheets.dart';
import 'walk.dart';
import 'widgets.dart';

/// Whether this phone belongs to the head of household.
bool isHeadOfHousehold(WidgetRef ref) {
  final household = ref.watch(householdProvider).value;
  final uid = ref.watch(authProvider).value?.uid;
  return household == null || household.ownerUid.isEmpty || household.ownerUid == uid;
}

String choreTitle(Chore c, Map<String, String> petNames, Map<String, String> stationNames) {
  final kind = ChoreKind.from(c.kind);
  final base = c.name.trim().isNotEmpty ? c.name.trim() : kind.label;
  final what = c.petId != null ? petNames[c.petId] : (c.stationId != null ? stationNames[c.stationId] : null);
  return '${kind.emoji} $base${what == null ? '' : ' · $what'}';
}

String _span(int m) => m == 0 ? 'No extra time' : '${[if (m >= 60) '${m ~/ 60} h', if (m % 60 > 0) '${m % 60} min'].join(' ')} after';

String _minutesLabel(int m) => formatTime(DateTime(2000, 1, 1, m ~/ 60, m % 60).millisecondsSinceEpoch);

class ChoresScreen extends ConsumerStatefulWidget {
  const ChoresScreen({super.key});
  @override
  ConsumerState<ChoresScreen> createState() => _ChoresScreenState();
}

class _ChoresScreenState extends ConsumerState<ChoresScreen> {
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
    final book = ref.watch(choreBookProvider);
    final members = ref.list(membersProvider);
    final doing = members.where((m) => m.chores).toList();
    final names = {for (final m in members) m.id: m.name};
    final petNames = {for (final p in ref.list(petsProvider)) p.id: p.name};
    final stationNames = {for (final s in ref.list(stationsProvider)) s.id: s.name};
    final me = ref.watch(currentMemberIdProvider);
    final meDoing = doing.any((m) => m.id == me);
    final head = isHeadOfHousehold(ref);
    final pts = ref.watch(chorePointsProvider);
    final now = nowMs();
    final today = dateOnly(DateTime.now());
    final todays = book.day(today, now);
    final mine = todays.where((cd) => cd.doers.contains(me)).toList();
    final week = book.points(weekStart(today), now);
    final toCheck = !pts ? const <ChoreDay>[] : book.awaitingCheck(now).where((cd) => cd.canValidate(me, head: head)).toList();
    final scheme = Theme.of(context).colorScheme;
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    Widget tile(ChoreDay cd, {bool showWho = false, bool showDay = false}) => _ChoreTile(
      cd: cd,
      title: choreTitle(cd.chore, petNames, stationNames),
      names: names,
      showWho: showWho,
      showDay: showDay,
      points: pts,
      onTap: () => choreActions(context, ref, cd),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chores'),
        actions: [if (head) IconButton(tooltip: 'Add a chore', icon: const Icon(Icons.add), onPressed: () => open(const ChoreEditScreen()))],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (meDoing) ...[
            Card(
              color: scheme.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    if (pts) Expanded(child: _Stat('⭐', '${week[me] ?? 0}', 'points this week')),
                    if (pts) Expanded(child: _Stat('🔥', '${book.streak(now, memberId: me)}', 'day streak')),
                    Expanded(child: _Stat('✅', '${mine.where((c) => c.state.finished).length}/${mine.length}', 'done today')),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            SectionLabel('My chores today · ${names[me] ?? ''}'),
            if (mine.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Nothing for you today. 🎉')),
            for (final cd in mine) tile(cd),
            const SizedBox(height: 16),
          ] else if (me == null || !names.containsKey(me))
            const Card(
              child: Padding(padding: EdgeInsets.all(16), child: Text('Pick who is using this phone in Settings to see your own chores.')),
            ),
          if (toCheck.isNotEmpty) ...[
            const SectionLabel('Waiting for a check ✋'),
            Text('Points count once someone checks the job was done.', style: Theme.of(context).textTheme.bodySmall),
            for (final cd in toCheck) tile(cd, showWho: true, showDay: true),
            const SizedBox(height: 16),
          ],
          SectionLabel(head ? 'Everyone today' : 'Everyone else today'),
          if (todays.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(head ? 'No chores yet. Tap + to add one.' : 'No chores today.')),
          for (final cd in todays.where((cd) => head || !cd.doers.contains(me))) tile(cd, showWho: true),
          if (pts) ...[
          const SizedBox(height: 16),
          const SectionLabel('This week'),
          const SizedBox(height: 4),
          Text('🏠 Household streak: ${plural(book.streak(now), 'day')} with every chore done', style: Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height: 4),
          for (final (i, m) in ([...doing]..sort((a, b) => (week[b.id] ?? 0).compareTo(week[a.id] ?? 0))).indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Text(i < 3 && (week[m.id] ?? 0) > 0 ? ['🥇', '🥈', '🥉'][i] : '  ', style: const TextStyle(fontSize: 22)),
              title: Text(m.name),
              subtitle: Text('🔥 ${plural(book.streak(now, memberId: m.id), 'day')} in a row'),
              trailing: Text('${week[m.id] ?? 0} ⭐', style: Theme.of(context).textTheme.titleMedium),
            ),
          Text('Points count once someone else checks the job, on the day it was done. They start over every Sunday. On time earns full points, late earns half.', style: Theme.of(context).textTheme.bodySmall),
          ],
          if (head) ...[
            const SizedBox(height: 16),
            const SectionLabel('All chores'),
            for (final c in [...book.chores]..sort((a, b) => a.dueMinutes.compareTo(b.dueMinutes)))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: EmojiText(choreTitle(c, petNames, stationNames)),
                subtitle: Text(_scheduleLine(c, names, points: pts)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(ChoreEditScreen(choreId: c.id)),
              ),
            TextButton.icon(onPressed: () => open(const ChoreEditScreen()), icon: const Icon(Icons.add), label: const Text('Add a chore')),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Doing a chore logs the real thing when it can (a meal, a walk, the water bowl),
/// so it shows in the pet's history; otherwise it's checked off by hand.
Future<void> doChore(BuildContext context, WidgetRef ref, ChoreDay cd) async {
  final c = cd.chore;
  final store = ref.read(storeProvider);
  final me = ref.read(currentMemberIdProvider);
  final pet = ref.read(petsProvider).value?.where((p) => p.id == c.petId).firstOrNull;
  final stations = ref.read(stationsProvider).value ?? const <Station>[];
  final station = stations.where((s) => s.id == c.stationId).firstOrNull;
  switch (ChoreKind.from(c.kind)) {
    case ChoreKind.feed when station != null:
      return showPutDown(context, ref, stationId: station.id);
    case ChoreKind.feed when pet != null:
      return showPutDown(context, ref, petId: pet.id);
    case ChoreKind.pickUp when station != null:
      return showPickUp(context, ref, stationIds: [station.id]);
    case ChoreKind.pickUp when pet != null:
      return showPickUp(context, ref, petId: pet.id);
    case ChoreKind.walk when pet != null:
      await Navigator.push(context, MaterialPageRoute(builder: (_) => WalkScreen(petId: pet.id)));
      return;
    case ChoreKind.meds when pet != null:
      return showMedSheet(context, ref, pet);
    case ChoreKind.water when station != null:
      return showWater(context, ref, stationId: station.id);
    case ChoreKind.water:
      return showWater(context, ref, petId: pet?.id);
    case ChoreKind.litter when pet != null:
      final t = HealthType.litter;
      final e = HealthEvent(petId: pet.id, type: t.key, memberId: me);
      store.logHealth([e], const []);
      showLogged(context, ref, '${t.emoji} ${t.label}', Col.health, [e]);
      return;
    default:
      final m = store.markChore(c, cd.day, memberId: me);
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('Done at ${formatTime(m.timestamp)}'),
          action: SnackBarAction(label: 'Undo', onPressed: () => store.clearChoreMarks(c, cd.day)),
        ),
      );
  }
}

Future<void> choreActions(BuildContext context, WidgetRef ref, ChoreDay cd) async {
  final head = isHeadOfHousehold(ref);
  final members = ref.read(membersProvider).value ?? const <Member>[];
  final doing = members.where((m) => m.chores).toList();
  final names = {for (final m in members) m.id: m.name};
  final store = ref.read(storeProvider);
  final me = ref.read(currentMemberIdProvider);
  final pts = ref.read(chorePointsProvider);
  final marked = (ref.read(choreMarksProvider).value ?? const <ChoreMark>[])
      .where((m) => m.choreId == cd.chore.id && m.day == dayKey(cd.day) && m.mark != ChoreMark.validated)
      .firstOrNull;
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pts && cd.canValidate(me, head: head))
            ListTile(
              leading: const Icon(Icons.verified_outlined),
              title: const Text('Check it was done'),
              subtitle: Text('${cd.creditTo == null ? 'Its' : "${names[cd.creditTo] ?? '?'}'s"} ${cd.points} ⭐ count once it\'s checked'),
              onTap: () => Navigator.pop(c, 'validate'),
            ),
          if (pts && cd.validated && (head || me == cd.validatedBy))
            ListTile(leading: const Icon(Icons.remove_done), title: const Text('Take back the check'), onTap: () => Navigator.pop(c, 'unvalidate')),
          if (!cd.state.finished)
            ListTile(leading: const Icon(Icons.check_circle_outline), title: const Text('Do it now'), onTap: () => Navigator.pop(c, 'do')),
          if (!cd.state.finished)
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('It was done earlier'),
              subtitle: const Text('Pick who did it and when'),
              onTap: () => Navigator.pop(c, 'earlier'),
            ),
          if (marked != null && marked.mark == ChoreMark.done)
            ListTile(leading: const Icon(Icons.schedule), title: const Text('Change who or when'), onTap: () => Navigator.pop(c, 'earlier')),
          if (marked != null)
            ListTile(
              leading: const Icon(Icons.undo),
              title: Text(marked.mark == ChoreMark.excused ? 'Not excused after all' : 'Not done after all'),
              onTap: () => Navigator.pop(c, 'undo'),
            ),
          if (cd.state.finished && marked == null)
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Checked off by what was logged'),
              subtitle: Text("To change it, edit or delete that entry on the pet's page."),
            ),
          if (head && !cd.state.finished)
            ListTile(
              leading: const Icon(Icons.beach_access_outlined),
              title: const Text('Excuse for today'),
              subtitle: Text(pts ? "Sick day, sleepover: it won't break a streak" : 'Sick day, sleepover: no reminder for it'),
              onTap: () => Navigator.pop(c, 'excuse'),
            ),
          if (head) ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Edit this chore'), onTap: () => Navigator.pop(c, 'edit')),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  switch (action) {
    case 'do':
      await doChore(context, ref, cd);
    case 'earlier':
      final picked = await _pickWhoAndWhen(context, cd, doing, marked?.memberId ?? (cd.doers.length == 1 ? cd.doers.first : me), marked?.timestamp);
      if (picked != null) store.markChore(cd.chore, cd.day, memberId: picked.$1, at: picked.$2);
    case 'undo':
      store.clearChoreMarks(cd.chore, cd.day);
    case 'validate':
      store.validateChore(cd.chore, cd.day, me!);
    case 'unvalidate':
      store.unvalidateChore(cd.chore, cd.day);
    case 'excuse':
      store.markChore(cd.chore, cd.day, mark: ChoreMark.excused, memberId: me);
    case 'edit':
      await Navigator.push(context, MaterialPageRoute(builder: (_) => ChoreEditScreen(choreId: cd.chore.id)));
  }
}

Future<(String?, int)?> _pickWhoAndWhen(BuildContext context, ChoreDay cd, List<Member> doing, String? who, int? at) {
  final d = cd.day;
  final now = DateTime.now();
  // Default: due time that day, or now if that's still ahead.
  var time = at ?? (cd.due < now.millisecondsSinceEpoch ? cd.due : now.millisecondsSinceEpoch);
  var member = who;
  return showModalBottomSheet<(String?, int)>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text('Who did it?', style: Theme.of(c).textTheme.titleMedium),
              MemberPicker(members: doing, selected: member, onChanged: (v) => setLocal(() => member = v)),
              Text('When?', style: Theme.of(c).textTheme.titleMedium),
              OutlinedButton.icon(
                icon: const Icon(Icons.schedule),
                label: Text(formatDateTime(time)),
                onPressed: () async {
                  final t = await showTimePicker(context: c, initialTime: TimeOfDay.fromDateTime(DateTime.fromMillisecondsSinceEpoch(time)));
                  if (t != null) setLocal(() => time = DateTime(d.year, d.month, d.day, t.hour, t.minute).millisecondsSinceEpoch);
                },
              ),
              FilledButton(onPressed: () => Navigator.pop(c, (member, time)), child: const Text('Save')),
            ],
          ),
        ),
      ),
    ),
  );
}

String _scheduleLine(Chore c, Map<String, String> names, {bool points = true}) {
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final when = c.weekdays.length == 7 ? 'Every day' : (c.weekdays.toList()..sort()).map((d) => days[d - 1]).join(', ');
  final who = c.assignees.map((id) => names[id] ?? '?').join(', ');
  final rotate = Rotate.from(c.rotate);
  return [
    '$when at ${_minutesLabel(c.dueMinutes)}',
    if (who.isNotEmpty) rotate == Rotate.none || c.assignees.length < 2 ? who : '$who (${rotate == Rotate.daily ? 'turns each day' : 'turns each week'})',
    if (points) '${c.points} ⭐',
  ].join(' · ');
}

class _Stat extends StatelessWidget {
  const _Stat(this.emoji, this.value, this.label);
  final String emoji, value, label;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text('$emoji $value', style: Theme.of(context).textTheme.headlineSmall),
      Text(label, style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
    ],
  );
}

/// "Done 7:30 AM by Sam", "late", and whether its points are waiting for a check.
String choreStatusLine(ChoreDay cd, Map<String, String> names, {bool points = true}) {
  final by = cd.doneBy != null ? ' by ${names[cd.doneBy] ?? '?'}' : '';
  final worth = points ? ' · ${cd.chore.points} ⭐' : '';
  final stars = !cd.done || !points
      ? ''
      : cd.validated
      ? ' · +${cd.points} ⭐ (checked by ${names[cd.validatedBy] ?? '?'})'
      : ' · ${cd.points} ⭐ waiting for a check';
  return switch (cd.state) {
    ChoreState.done => 'Done ${formatTime(cd.doneAt!)}$by$stars',
    ChoreState.late => 'Done late ${formatTime(cd.doneAt!)}$by$stars',
    ChoreState.excused => 'Excused',
    ChoreState.upcoming => 'Due ${formatTime(cd.due)}$worth',
    ChoreState.due => 'Due now (${formatTime(cd.due)})$worth',
    ChoreState.overdue => 'Overdue since ${formatTime(cd.due)}',
  };
}

class _ChoreTile extends StatelessWidget {
  const _ChoreTile({
    required this.cd,
    required this.title,
    required this.names,
    required this.showWho,
    this.showDay = false,
    this.points = true,
    required this.onTap,
  });
  final ChoreDay cd;
  final String title;
  final Map<String, String> names;
  final bool showWho, showDay, points;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = switch (cd.state) {
      ChoreState.done || ChoreState.late when points && cd.awaitingCheck => ('✋', Colors.orange),
      ChoreState.done => ('✅', Colors.green),
      ChoreState.late => ('☑️', Colors.orange),
      ChoreState.excused => ('🏖️', scheme.outline),
      ChoreState.upcoming => ('⏳', scheme.outline),
      ChoreState.due => ('👉', todayColor),
      ChoreState.overdue => ('⏰', missedColor),
    };
    final who = cd.doers.map((id) => names[id] ?? '?').join(', ');
    final isToday = dateOnly(DateTime.now()) == dateOnly(cd.day);
    return Card(
      color: cd.state.finished ? scheme.surfaceContainerLow : null,
      child: ListTile(
        leading: Text(icon, style: const TextStyle(fontSize: 26)),
        title: EmojiText(title, style: cd.state.finished ? TextStyle(color: scheme.onSurfaceVariant) : null),
        subtitle: Text(
          [if (showDay && !isToday) formatDate(cd.day), if (showWho && who.isNotEmpty) who, choreStatusLine(cd, names, points: points)].join(' · '),
          style: TextStyle(color: color),
        ),
        trailing: const Icon(Icons.more_vert),
        onTap: onTap,
      ),
    );
  }
}

/// Adding or changing a chore. Head of household only.
class ChoreEditScreen extends ConsumerStatefulWidget {
  const ChoreEditScreen({super.key, this.choreId});
  final String? choreId;
  @override
  ConsumerState<ChoreEditScreen> createState() => _ChoreEditScreenState();
}

class _ChoreEditScreenState extends ConsumerState<ChoreEditScreen> {
  Chore? existing;
  final name = TextEditingController();
  /// A new chore can be several jobs at once, one chore each; editing changes just one.
  List<ChoreKind> kinds = [ChoreKind.feed];
  ChoreKind get kind => kinds.isEmpty ? ChoreKind.feed : kinds.first;
  String? petId, stationId;
  List<String> assignees = [];
  Rotate rotate = Rotate.none;
  Set<int> weekdays = {1, 2, 3, 4, 5, 6, 7};
  int due = 8 * 60, grace = 120;
  int? points;

  @override
  void initState() {
    super.initState();
    final c = (ref.read(choresProvider).value ?? const <Chore>[]).where((c) => c.id == widget.choreId).firstOrNull;
    existing = c;
    if (c != null) {
      name.text = c.name;
      kinds = [ChoreKind.from(c.kind)];
      petId = c.petId;
      stationId = c.stationId;
      assignees = [...c.assignees];
      rotate = Rotate.from(c.rotate);
      weekdays = {...c.weekdays};
      due = c.dueMinutes;
      grace = c.graceMinutes;
      points = c.points;
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pets = ref.list(petsProvider)..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final stations = ref.list(stationsProvider);
    final doing = ref.list(membersProvider).where((m) => m.chores).toList();
    final store = ref.read(storeProvider);
    bool atStation(ChoreKind k) => k == ChoreKind.feed || k == ChoreKind.pickUp;
    final usesStation = kinds.any(atStation) && stations.isNotEmpty;
    final many = existing == null;
    // One person, unless an older chore already takes turns between several.
    final onePerson = existing == null || existing!.assignees.length < 2;
    final canSave = weekdays.isNotEmpty && kinds.isNotEmpty && (!kinds.contains(ChoreKind.custom) || name.text.trim().isNotEmpty);
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return Scaffold(
      appBar: AppBar(
        title: Text(existing == null ? 'New chore' : 'Edit chore'),
        actions: [
          if (existing != null)
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                if (await confirmDelete(context, 'this chore') && context.mounted) {
                  store.deleteChore(existing!);
                  Navigator.pop(context);
                }
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Labeled(
            many ? 'What jobs? (pick one or more)' : 'What job?',
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final k in ChoreKind.values)
                  if (many)
                    FilterChip(
                      label: EmojiText('${k.emoji} ${k.label}'),
                      selected: kinds.contains(k),
                      onSelected: (on) => setState(() {
                        on ? kinds.add(k) : kinds.remove(k);
                        if (!kinds.any(atStation)) stationId = null;
                      }),
                    )
                  else
                    ChoiceChip(
                      label: EmojiText('${k.emoji} ${k.label}'),
                      selected: kind == k,
                      onSelected: (_) => setState(() {
                        kinds = [k];
                        if (!atStation(k)) stationId = null;
                      }),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: name,
            decoration: InputDecoration(
              labelText: kinds.contains(ChoreKind.custom)
                  ? 'Name${kinds.length > 1 ? ' of the other job' : ''} (brush Frankie, vacuum the cat tree)'
                  : 'Name (optional)',
              hintText: kinds.length == 1 ? kind.label : null,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          Labeled(
            'For which pet?',
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(label: const Text('Any'), selected: petId == null, onSelected: (_) => setState(() => petId = null)),
                for (final p in pets)
                  ChoiceChip(
                    label: Text(p.name),
                    selected: petId == p.id,
                    onSelected: (_) => setState(() {
                      petId = p.id;
                      stationId = null;
                    }),
                  ),
              ],
            ),
          ),
          if (usesStation) ...[
            const SizedBox(height: 16),
            Labeled(
              'Or at a feeding station',
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in stations)
                    ChoiceChip(
                      label: Text('🥣 ${s.name}'),
                      selected: stationId == s.id,
                      onSelected: (on) => setState(() {
                        stationId = on ? s.id : null;
                        if (on) petId = null;
                      }),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Labeled(
            'Who does it?',
            doing.isEmpty
                ? const Text('Move family members into Settings → Chores first.')
                : onePerson
                ? MemberPicker(members: doing, selected: assignees.firstOrNull, onChanged: (v) => setState(() => assignees = [?v]))
                : MultiMemberPicker(members: doing, selected: assignees, onChanged: (v) => setState(() => assignees = v)),
          ),
          if (assignees.length > 1) ...[
            const SizedBox(height: 8),
            SegmentedButton<Rotate>(
              segments: [for (final r in Rotate.values) ButtonSegment(value: r, label: Text(r == Rotate.none ? 'Anyone of them' : r.label))],
              selected: {rotate},
              onSelectionChanged: (s) => setState(() => rotate = s.first),
            ),
          ],
          const SizedBox(height: 16),
          Labeled(
            'Which days?',
            Wrap(
              spacing: 4,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    label: Text(days[d - 1]),
                    selected: weekdays.contains(d),
                    showCheckmark: false,
                    onSelected: (on) => setState(() => on ? weekdays.add(d) : weekdays.remove(d)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Due at'),
            trailing: OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(_minutesLabel(due)),
              onPressed: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: due ~/ 60, minute: due % 60),
                );
                if (t != null) setState(() => due = t.hour * 60 + t.minute);
              },
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Still on time for'),
            subtitle: Text(_span(grace)),
            trailing: CountStepper(value: grace, step: 15, onChanged: (v) => setState(() => grace = v.clamp(0, 12 * 60))),
          ),
          if (ref.watch(chorePointsProvider))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Points'),
            subtitle: const Text('Half if it\'s done late'),
            trailing: CountStepper(value: points ?? kind.points, onChanged: (v) => setState(() => points = v.clamp(0, 50))),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: canSave
                ? () {
                    // One chore per job, each with the same person, pet and schedule.
                    for (final k in kinds) {
                      store.saveChore(
                        Chore(
                          id: existing?.id,
                          // With several jobs, the name is the other job's.
                          name: kinds.length == 1 || k == ChoreKind.custom ? name.text.trim() : '',
                          kind: k.key,
                          petId: petId,
                          stationId: atStation(k) ? stationId : null,
                          assignees: assignees,
                          rotate: assignees.length > 1 ? rotate.key : Rotate.none.key,
                          weekdays: weekdays.toList()..sort(),
                          dueMinutes: due,
                          graceMinutes: grace,
                          points: points ?? k.points,
                          createdAt: existing?.createdAt,
                        ),
                      );
                    }
                    Navigator.pop(context);
                  }
                : null,
            child: Text(kinds.length > 1 ? 'Save ${kinds.length} chores' : 'Save'),
          ),
          const SizedBox(height: 8),
          for (final k in kinds) Text(_howItChecksOff(k), style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

String _howItChecksOff(ChoreKind k) => switch (k) {
  ChoreKind.feed => 'Checked off when the pet gets a meal logged, or the station gets food put down.',
  ChoreKind.pickUp => 'Checked off when the bowls are picked up.',
  ChoreKind.water => 'Checked off when the water is cleaned or refilled.',
  ChoreKind.litter => 'Checked off when Litter is logged.',
  ChoreKind.walk => 'Checked off when a walk is logged.',
  ChoreKind.meds => 'Checked off when the meds are logged.',
  ChoreKind.custom => 'Checked off with the Done button on the Chores tab.',
};
