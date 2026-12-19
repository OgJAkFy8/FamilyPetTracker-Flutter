import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/state.dart';
import 'package:pettracker/ui/home.dart';
import 'package:pettracker/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('pet tiles: fed, watered, today and notes; no cleanup lines', (tester) async {
    SharedPreferences.setMockInitialValues({'currentMemberId': 'e'});
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    int at(int h, [int m = 0]) => DateTime(now.year, now.month, now.day, h, m).millisecondsSinceEpoch;
    final lilBit = Pet(id: 'l', name: "Lil' Bit");
    final bowl = bowlIdFor('l');
    // Times early in the day, so they're before "now" whenever the test runs.
    final fills = [
      StationFeeding(stationId: bowl, feedingId: 'f', foodType: 'DRY', memberId: 'e', timestamp: at(0, 4)),
      StationFeeding(stationId: bowl, feedingId: 'w', foodType: 'WATER', memberId: 'e', timestamp: at(0, 5)),
    ];
    final visits = [StationVisit(stationId: bowl, feedingId: 'f', petId: 'l', memberId: 'e', timestamp: at(0, 4))];
    final health = [
      HealthEvent(petId: 'l', type: 'PEE', timestamp: at(0, 6)),
      HealthEvent(petId: 'l', type: 'VOMIT', notes: 'on the couch', timestamp: at(0, 7)),
      HealthEvent(petId: 'l', type: 'POOP', timestamp: at(0, 8)),
    ];
    Stream<List<T>> s<T>(List<T> v) => Stream.value(v);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          petsProvider.overrideWith((ref) => s([lilBit])),
          membersProvider.overrideWith((ref) => s([Member(id: 'e', name: 'Erik')])),
          stationsProvider.overrideWith((ref) => s(const <Station>[])),
          stationFeedingsProvider.overrideWith((ref) => s(fills)),
          stationVisitsProvider.overrideWith((ref) => s(visits)),
          healthProvider.overrideWith((ref) => s(health)),
          presenceProvider.overrideWith((ref) => s(const <PresenceEvent>[])),
          medsProvider.overrideWith((ref) => s(const <MedDose>[])),
          walksProvider.overrideWith((ref) => s(const <Walk>[])),
          remindersProvider.overrideWith((ref) => s(const <Reminder>[])),
          householdProvider.overrideWith((ref) => Stream.value(null)),
          authProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(home: HomeScreen(onOpenSettings: () {})),
      ),
    );
    await tester.pumpAndSettle();
    final lines = tester.widgetList<EmojiText>(find.byType(EmojiText)).map((e) => e.text).toList();
    expect(lines.take(4), [
      startsWith('🍽️ Fed 12:04'),
      startsWith('$waterEmoji Watered 12:05'),
      'Today: 💩×1  ${peeEmoji}×1  🤢×1',
      '📝 on the couch',
    ]);
    expect(lines.any((l) => l.contains('Dry down')), isFalse);
  });
}
