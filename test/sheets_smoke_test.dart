import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/state.dart';
import 'package:pettracker/ui/pickup_settings.dart';
import 'package:pettracker/ui/station_sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('station put-down sheet and pick-up settings lay out', (tester) async {
    SharedPreferences.setMockInitialValues({'pickupAtSunset': true, 'leftoverOn': true});
    final prefs = await SharedPreferences.getInstance();
    final porch = Station(id: 'p', name: 'Porch', petIds: 'f');
    final pets = [Pet(id: 'f', name: 'Frankie', outdoor: true), Pet(id: 'x', name: 'Felix', outdoor: true)];
    final fills = [
      StationFeeding(stationId: 'p', feedingId: 'm', foodType: 'DRY', timestamp: nowMs() - 3600000),
      StationFeeding(stationId: 'p', feedingId: 'w', foodType: 'WATER', timestamp: nowMs() - 30 * 3600000),
    ];
    late WidgetRef r;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          stationsProvider.overrideWith((ref) => Stream.value([porch])),
          petsProvider.overrideWith((ref) => Stream.value(pets)),
          stationFeedingsProvider.overrideWith((ref) => Stream.value(fills)),
          stationVisitsProvider.overrideWith((ref) => Stream.value(const <StationVisit>[])),
          mealsProvider.overrideWith((ref) => Stream.value(const <Meal>[])),
          foodsProvider.overrideWith((ref) => Stream.value(const <Food>[])),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              r = ref;
              ref.watch(stationsProvider);
              ref.watch(petsProvider);
              ref.watch(stationFeedingsProvider);
              ref.watch(stationVisitsProvider);
              return const Scaffold(body: SingleChildScrollView(child: PickupReminderSettings()));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Nearby city'), findsOneWidget);
    expect(find.text('Leftover reminder'), findsOneWidget);

    final context = tester.element(find.byType(PickupReminderSettings));
    showPutDown(context, r, stationId: 'p', petId: 'f');
    await tester.pumpAndSettle();
    expect(find.text('Who ate?'), findsOneWidget);
    expect(find.text('➕ Top off dry'), findsOneWidget);
    expect(find.text('➕ Top off wet'), findsNothing);
    expect(tester.widget<FilterChip>(find.widgetWithText(FilterChip, 'Frankie')).selected, isTrue);
    // Day-old water: feeding offers to clean it, already ticked.
    expect(find.textContaining('time to clean it'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value, isTrue);
    Navigator.pop(tester.element(find.text('Who ate?')));
    await tester.pumpAndSettle();

    // From the pet: its own bowl first, the station as a choice, and no "who ate".
    showPutDown(context, r, petId: 'f');
    await tester.pumpAndSettle();
    expect(find.text('Put down for Frankie'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, "Frankie's bowl"), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Porch'), findsOneWidget);
    expect(find.text('Who ate?'), findsNothing);
    expect(find.text('No water logged here'), findsOneWidget);
    Navigator.pop(tester.element(find.text('Put down for Frankie')));
    await tester.pumpAndSettle();

    showPickUp(context, r);
    await tester.pumpAndSettle();
    expect(find.text('Picked up Porch'), findsOneWidget);
  });
}
