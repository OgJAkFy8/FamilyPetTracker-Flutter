import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pettracker/data/chores.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/state.dart';
import 'package:pettracker/ui/chores.dart';
import 'package:pettracker/ui/kid.dart';
import 'package:pettracker/ui/quick.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('kid look and Chores tab lay out, and checking a job counts its stars', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'currentMemberId': 'mia', 'chorePoints': true});
    final prefs = await SharedPreferences.getInstance();
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final created = DateTime(yesterday.year, yesterday.month, yesterday.day).millisecondsSinceEpoch;
    final members = [Member(id: 'mia', name: 'Mia', chores: true), Member(id: 'sam', name: 'Sam', chores: true), Member(id: 'mom', name: 'Mom')];
    final pets = [Pet(id: 'f', name: 'Frankie')];
    final feed = Chore(id: 'c1', kind: ChoreKind.feed.key, petId: 'f', assignees: ['mia'], dueMinutes: 0, graceMinutes: 0, createdAt: created);
    final water = Chore(id: 'c2', kind: ChoreKind.water.key, assignees: ['sam'], dueMinutes: 0, graceMinutes: 24 * 60 - 1, createdAt: created);
    final brush = Chore(id: 'c3', kind: ChoreKind.custom.key, name: 'Brush Frankie', assignees: ['mia'], dueMinutes: 23 * 60 + 59, createdAt: created);
    final health = [HealthEvent(petId: 'f', type: HealthType.water.key, memberId: 'sam', timestamp: DateTime.now().millisecondsSinceEpoch - 1000)];
    final marks = <ChoreMark>[];
    late WidgetRef r;
    Future<void> pump(Widget home) async {
      await tester.pumpWidget(
        ProviderScope(
          // A fresh household each time, with the marks as they are now.
          key: UniqueKey(),
          overrides: [
            prefsProvider.overrideWithValue(prefs),
            authProvider.overrideWith((ref) => Stream.value(null)),
            householdProvider.overrideWith((ref) => Stream.value(null)),
            membersProvider.overrideWith((ref) => Stream.value(members)),
            petsProvider.overrideWith((ref) => Stream.value(pets)),
            stationsProvider.overrideWith((ref) => Stream.value([Station(id: 'p', name: 'Porch', buttons: ['water', 'feed'])])),
            choresProvider.overrideWith((ref) => Stream.value([feed, water, brush])),
            choreMarksProvider.overrideWith((ref) => Stream.value(marks)),
            mealsProvider.overrideWith((ref) => Stream.value(const <Meal>[])),
            healthProvider.overrideWith((ref) => Stream.value(health)),
            walksProvider.overrideWith((ref) => Stream.value(const <Walk>[])),
            medsProvider.overrideWith((ref) => Stream.value(const <MedDose>[])),
            stationFeedingsProvider.overrideWith((ref) => Stream.value(const <StationFeeding>[])),
            stationVisitsProvider.overrideWith((ref) => Stream.value(const <StationVisit>[])),
            foodsProvider.overrideWith((ref) => Stream.value(const <Food>[])),
            remindersProvider.overrideWith((ref) => Stream.value(const <Reminder>[])),
            presenceProvider.overrideWith((ref) => Stream.value(const <PresenceEvent>[])),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                r = ref;
                return home;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(const KidHome());
    expect(find.text('Hi Mia! 👋'), findsOneWidget);
    expect(find.byTooltip("Share today's report"), findsOneWidget);
    expect(find.text('0 of 2 jobs done'), findsOneWidget);
    expect(find.text('I did it! 🙌'), findsNWidgets(2));
    // Sam's water job is done, and Mia can check it.
    expect(find.text('Can you check these? 🔍'), findsOneWidget);
    expect(r.read(choreBookProvider).awaitingCheck(nowMs()).single.chore.id, 'c2');

    await tester.tap(find.text('My stars'));
    await tester.pumpAndSettle();
    expect(find.text('stars this week'), findsOneWidget);

    await tester.tap(find.text('Pets'));
    await tester.pumpAndSettle();
    expect(find.text('Frankie'), findsOneWidget);
    // The Porch has the buttons the head of household picked, in order, then More;
    // in the simple view Put down is one-tap Wet and Dry.
    await tester.scrollUntilVisible(find.byType(StationActions), 200, scrollable: find.byType(Scrollable).first);
    final porch = find.descendant(of: find.byType(StationActions), matching: find.byType(Text));
    expect(tester.widgetList<Text>(porch).map((t) => t.data).whereType<String>().toList(), ['Water', '🥫', 'Wet', '🥣', 'Dry', '📝', 'More']);

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();

    // Once checked, Sam's stars count.
    marks.add(ChoreMark(choreId: 'c2', day: dayKey(DateTime.now()), mark: ChoreMark.validated, memberId: 'mia'));
    await pump(const ChoresScreen());
    final now = nowMs();
    expect(r.read(choreBookProvider).points(weekStart(DateTime.now()), now), {'sam': 1});
    expect(find.text('Chores'), findsOneWidget);
  });
}
