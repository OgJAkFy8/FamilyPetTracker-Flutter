import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/state.dart';
import 'package:pettracker/ui/chores.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('a new chore can be several jobs, for one person', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          membersProvider.overrideWith((ref) => Stream.value([Member(id: 'mia', name: 'Mia', chores: true), Member(id: 'sam', name: 'Sam', chores: true)])),
          petsProvider.overrideWith((ref) => Stream.value([Pet(id: 'l', name: "Lil' Bit")])),
          stationsProvider.overrideWith((ref) => Stream.value(const <Station>[])),
          choresProvider.overrideWith((ref) => Stream.value(const <Chore>[])),
        ],
        child: const MaterialApp(home: ChoreEditScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('What jobs? (pick one or more)'), findsOneWidget);
    Finder chip(String label) => find.ancestor(of: find.textContaining(label, findRichText: true), matching: find.byType(FilterChip)).first;
    await tester.tap(chip('Litter box'));
    await tester.tap(chip('Water'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Save 3 chores'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Save 3 chores'), findsOneWidget);

    // One person: picking Sam unpicks Mia.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Mia'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sam'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Mia')).selected, isFalse);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Sam')).selected, isTrue);
    expect(find.text('Take turns each day'), findsNothing);
  });
}
