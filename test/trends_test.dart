import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/data/trends.dart';
import 'package:pettracker/state.dart';
import 'package:pettracker/ui/entry_card.dart';
import 'package:pettracker/ui/trends.dart';

const day = 24 * 3600 * 1000;

Widget screen(Pet pet, {List<HealthEvent> health = const [], List<MedDose> meds = const [], List<Walk> walks = const [], List<PresenceEvent> presence = const [], List<StationVisit> visits = const []}) =>
    ProviderScope(
      overrides: [
        petsProvider.overrideWith((ref) => Stream.value([pet])),
        membersProvider.overrideWith((ref) => Stream.value([Member(id: 'e', name: 'Erik')])),
        stationsProvider.overrideWith((ref) => Stream.value([Station(id: 'p', name: 'Porch')])),
        healthProvider.overrideWith((ref) => Stream.value(health)),
        medsProvider.overrideWith((ref) => Stream.value(meds)),
        walksProvider.overrideWith((ref) => Stream.value(walks)),
        presenceProvider.overrideWith((ref) => Stream.value(presence)),
        stationVisitsProvider.overrideWith((ref) => Stream.value(visits)),
      ],
      child: MaterialApp(home: TrendsScreen(petId: pet.id)),
    );

void main() {
  final now = DateTime(2026, 12, 25, 9).millisecondsSinceEpoch;

  test('what counts: diarrhea is a poop; water, litter and refused doses are not events', () {
    final events = trendEvents(
      'l',
      health: [
        for (final t in ['PEE', 'POOP', 'DIARRHEA', 'HAIRBALL', 'WATER', 'LITTER']) HealthEvent(petId: 'l', type: t, timestamp: now),
        HealthEvent(petId: 'l', type: 'VOMIT', count: 2, timestamp: now),
        HealthEvent(petId: 'someone else', type: 'VOMIT', timestamp: now),
      ],
      meds: [
        MedDose(petId: 'l', name: 'Pill', timestamp: now),
        MedDose(petId: 'l', name: 'Pill', outcome: 'REFUSED', timestamp: now),
      ],
      walks: const [],
    );
    expect(countsByDay(events), {
      DateTime(2026, 12, 25): {TrendKind.pee: 1, TrendKind.poop: 2, TrendKind.other: 1, TrendKind.vomit: 2, TrendKind.meds: 1},
    });
    expect(trendKinds(Pet(name: "Lil' Bit"), events), [TrendKind.pee, TrendKind.poop, TrendKind.vomit, TrendKind.meds]);
    expect(trendKinds(Pet(name: 'Rex', species: 'Dog'), const []), [TrendKind.pee, TrendKind.poop, TrendKind.vomit, TrendKind.walks]);
  });

  test('this week vs usual: only weeks since tracking began, and only real differences stand out', () {
    // Three pees a day for five weeks, and three vomits, all this week.
    final events = [
      for (var d = 0; d < 35; d++) TrendEvent(TrendKind.pee, now - d * day - 1000, 3),
      for (var d = 0; d < 3; d++) TrendEvent(TrendKind.vomit, now - d * day - 1000),
    ];
    final pee = weekVsUsual(events, TrendKind.pee, now);
    expect((pee.count, pee.usualLabel, pee.compared), (21, 'usually 21', Compared.same));
    final vomit = weekVsUsual(events, TrendKind.vomit, now);
    expect((vomit.count, vomit.usualLabel, vomit.compared), (3, 'usually none', Compared.more));

    // Two weeks and a bit of history: one week to compare with isn't enough.
    final short = events.where((e) => e.time > now - 16 * day).toList();
    expect(weekVsUsual(short, TrendKind.pee, now).usual, isNull);
    // Three and a half: the two whole weeks before count, not the four weeks tracking hadn't started.
    final some = events.where((e) => e.time > now - 24 * day).toList();
    expect(weekVsUsual(some, TrendKind.pee, now).usual, 21);

    expect(const WeekVsUsual(16, 21).compared, Compared.fewer);
    expect(const WeekVsUsual(19, 21).compared, Compared.same);
    expect(const WeekVsUsual(1, 0.5).compared, Compared.same);
    expect(const WeekVsUsual(1, 0.5).usualLabel, 'usually less than 1');
    expect(weekVsUsual(const [], TrendKind.pee, now).compared, isNull);
  });

  test('sightings: arriving, leaving, eating and being spotted all count; days go by the calendar', () {
    final seen = sightings(
      'f',
      presence: [PresenceEvent(petId: 'f', arrived: true, timestamp: now - 3 * day), PresenceEvent(petId: 'x', arrived: true, timestamp: now)],
      visits: [StationVisit(stationId: 'p', petId: 'f', timestamp: now - day)],
    );
    expect(seen, [now - day, now - 3 * day]);
    int at(int d, int h) => DateTime(2026, 12, d, h).millisecondsSinceEpoch;
    expect(daysAgo(at(25, 1), at(25, 23)), 'today');
    expect(daysAgo(at(24, 23), at(25, 1)), 'yesterday');
    expect(daysAgo(at(23, 23), at(25, 1)), '2 days ago');
  });

  testWidgets('trends: tapping an event opens its daily bars, tapping a day shows what was logged', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final t = nowMs();
    await tester.pumpWidget(
      screen(
        Pet(id: 'l', name: "Lil' Bit"),
        health: [
          for (var d = 0; d < 35; d++) HealthEvent(petId: 'l', type: 'PEE', count: 3, timestamp: t - d * day),
          HealthEvent(petId: 'l', type: 'VOMIT', count: 2, notes: 'on the couch', memberId: 'e', timestamp: t),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('More than usual'), findsOneWidget);
    expect(find.text('usually 21'), findsOneWidget);
    expect(find.text('Walks'), findsNothing);
    expect(find.text('on the couch'), findsOneWidget, reason: 'today is picked at first');

    expect(find.text('Vomit, last 28 days'), findsNothing);
    await tester.tap(find.text('usually none').last);
    await tester.pumpAndSettle();
    expect(find.text('Vomit, last 28 days'), findsOneWidget);
    expect(find.text('2 in all · most in a day: 2'), findsOneWidget);

    // A quiet day, picked on the bars.
    final yesterday = lastDays(t, 2).first;
    await tester.tap(find.bySemanticsLabel(RegExp(': 0\$')).last);
    await tester.pumpAndSettle();
    expect(find.text('on the couch'), findsNothing);
    expect(find.textContaining('${yesterday.day}: 0'), findsOneWidget);
  });

  test('a one-tap walk has no length to show', () {
    expect(Entry.walk(Walk(petId: 'l'), const {}).title, '🦮 Walk');
    expect(Entry.walk(Walk(petId: 'l', minutes: 20), const {}).title, '🦮 Walk · 20 min');
  });

  testWidgets('outdoor cats: only sightings, even if something else was logged', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final t = nowMs();
    await tester.pumpWidget(
      screen(
        Pet(id: 'f', name: 'Felix', outdoor: true),
        health: [HealthEvent(petId: 'f', type: 'POOP', timestamp: t)],
        visits: [StationVisit(stationId: 'p', petId: 'f', timestamp: t)],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Last seen today'), findsOneWidget);
    expect(find.textContaining('seen on 1 of the last 7 days'), findsOneWidget);
    expect(find.text('👀 Seen at Porch'), findsOneWidget);
    expect(find.textContaining('Poop'), findsNothing);
  });
}
