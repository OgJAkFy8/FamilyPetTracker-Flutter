import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/state.dart';
import 'package:pettracker/ui/stations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingStore extends Store {
  _RecordingStore(super.ref);
  Map<String, int>? results;

  @override
  void fillStation({
    required String stationId,
    required Map<String, int> lastFillResults,
    required List<Serving> servings,
    required String? memberId,
    required String notes,
    required int timestamp,
    Set<String> eaters = const {},
    Map<String, bool> liked = const {},
    List<MedDose> meds = const [],
  }) {
    results = lastFillResults;
  }
}

void main() {
  testWidgets('last food put down can be left, or set back to, not recorded', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final pet = Pet(id: 'b', name: "Lil' Bit");
    final fill = StationFeeding(id: 'last', stationId: bowlIdFor('b'), feedingId: 'm', foodId: 'tuna', foodType: 'WET', timestamp: nowMs() - 3600000);
    late _RecordingStore store;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          storeProvider.overrideWith((ref) => store = _RecordingStore(ref)),
          stationsProvider.overrideWith((ref) => Stream.value(<Station>[])),
          petsProvider.overrideWith((ref) => Stream.value([pet])),
          membersProvider.overrideWith((ref) => Stream.value(<Member>[])),
          stationFeedingsProvider.overrideWith((ref) => Stream.value([fill])),
          stationVisitsProvider.overrideWith((ref) => Stream.value(<StationVisit>[])),
          mealsProvider.overrideWith((ref) => Stream.value(<Meal>[])),
          medsProvider.overrideWith((ref) => Stream.value(<MedDose>[])),
          foodsProvider.overrideWith((ref) => Stream.value([Food(id: 'tuna', name: 'Tuna')])),
        ],
        child: MaterialApp(home: StationFillScreen(stationId: bowlIdFor('b'), medsPetId: 'b')),
      ),
    );
    await tester.pumpAndSettle();
    bool on(String label) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label).first).selected;

    // Nobody noted the amount, and the form says so.
    expect(on('Not recorded'), isTrue);
    expect(on('None'), isFalse);

    // A mistaken tap can be taken back.
    await tester.tap(find.widgetWithText(ChoiceChip, 'All').first);
    await tester.pumpAndSettle();
    expect(on('All'), isTrue);
    expect(on('Not recorded'), isFalse);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Not recorded'));
    await tester.pumpAndSettle();
    expect(on('Not recorded'), isTrue);

    await tester.scrollUntilVisible(find.widgetWithText(FilledButton, 'Save'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(store.results, {'last': notChecked}, reason: 'saved as unknown, not as none eaten');
  });
}
