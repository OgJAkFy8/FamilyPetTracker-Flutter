import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/insights.dart';
import 'package:pettracker/data/models.dart';
import 'package:pettracker/data/reminder_logic.dart';

int ms(int y, int m, int d, [int h = 0, int min = 0]) => DateTime(y, m, d, h, min).millisecondsSinceEpoch;

void main() {
  group('reminders', () {
    test('daily, weekly and monthly repeats land on the right days', () {
      final daily = Reminder(title: 'Pill', timeMillis: ms(2026, 1, 10, 8), repeat: 'DAILY');
      expect(occursOn(daily, DateTime(2026, 1, 9)), isFalse);
      expect(occursOn(daily, DateTime(2026, 3, 1)), isTrue);

      final weekly = Reminder(title: 'Flea', timeMillis: ms(2026, 1, 10, 8), repeat: 'WEEKLY');
      expect(occursOn(weekly, DateTime(2026, 1, 17)), isTrue);
      expect(occursOn(weekly, DateTime(2026, 1, 18)), isFalse);
      // Across the March clock change.
      expect(occursOn(weekly, DateTime(2026, 3, 14)), isTrue);

      final monthly = Reminder(title: 'Shot', timeMillis: ms(2026, 1, 31, 8), repeat: 'MONTHLY');
      expect(occursOn(monthly, DateTime(2026, 2, 28)), isTrue);
      expect(occursOn(monthly, DateTime(2026, 3, 31)), isTrue);
      expect(occursOn(monthly, DateTime(2026, 3, 28)), isFalse);

      final once = Reminder(title: 'Vet', timeMillis: ms(2026, 5, 2, 14));
      expect(occursOn(once, DateTime(2026, 5, 2)), isTrue);
      expect(occursOn(once, DateTime(2026, 5, 3)), isFalse);
    });

    test('status: done, missed, today, tomorrow', () {
      final now = ms(2026, 6, 10, 12);
      final r = Reminder(title: 'Pill', timeMillis: ms(2026, 6, 1, 8), repeat: 'DAILY');
      expect(statusOn(r, DateTime(2026, 6, 10), now: now), ReminderStatus.missed);
      expect(statusOn(r, DateTime(2026, 6, 11), now: now), ReminderStatus.tomorrow);
      expect(statusOn(r, DateTime(2026, 6, 12), now: now), ReminderStatus.later);
      expect(statusOn(r, DateTime(2026, 5, 20), now: now), ReminderStatus.past);
      final evening = Reminder(title: 'Pill', timeMillis: ms(2026, 6, 1, 20), repeat: 'DAILY');
      expect(statusOn(evening, DateTime(2026, 6, 10), now: now), ReminderStatus.today);
      final done = r.withDoneThrough(ms(2026, 6, 10, 8));
      expect(statusOn(done, DateTime(2026, 6, 10), now: now), ReminderStatus.done);
      expect(hasMissed(done, now: now), isFalse);
      expect(hasMissed(r, now: now), isTrue);
    });

    test('next trigger and upcoming occurrences', () {
      final now = ms(2026, 6, 10, 12);
      final r = Reminder(title: 'Pill', timeMillis: ms(2026, 6, 1, 8), repeat: 'DAILY');
      expect(nextTrigger(r, now: now), ms(2026, 6, 11, 8));
      expect(occurrencesBetween(r, now, ms(2026, 6, 13, 23)), [ms(2026, 6, 11, 8), ms(2026, 6, 12, 8), ms(2026, 6, 13, 8)]);
      final past = Reminder(title: 'Vet', timeMillis: ms(2026, 6, 1, 8));
      expect(nextTrigger(past, now: now), isNull);
    });

    test('assignees: none rings for everyone, otherwise only for them', () {
      final r = Reminder(title: 'Pill', timeMillis: 0, assignees: ['a', 'b']);
      expect(r.ringsFor('a'), isTrue);
      expect(r.ringsFor('c'), isFalse);
      expect(Reminder(title: 'x', timeMillis: 0).ringsFor('c'), isTrue);
    });

    test('assignees stay readable by the Android app', () {
      final r = Reminder(title: 'Pill', timeMillis: 0, assignees: ['a', 'b']);
      final m = r.toMap();
      expect(m['assignedMemberId'], 'a');
      expect(m['assignedMemberIds'], 'a,b');
      expect(Reminder.fromDoc(r.id, m).assignees, ['a', 'b']);
      // A reminder written by the Android app.
      expect(Reminder.fromDoc('x', {'title': 'Pill', 'timeMillis': 5, 'assignedMemberId': 'k'}).assignees, ['k']);
    });
  });

  test('records round-trip through Firestore maps', () {
    final meal = Meal(petId: 'p', foodId: 'f', quartersEaten: 3, liked: true, foodType: 'WET', feedingId: 'x');
    final back = Meal.fromDoc(meal.id, meal.toMap());
    expect(back.quartersEaten, 3);
    expect(back.liked, isTrue);
    expect(back.foodType, 'WET');
    final dose = MedDose(petId: 'p', name: 'Amoxicillin', dose: '50 mg', method: 'PILL', outcome: 'REFUSED');
    expect(dose.label, '💊 Amoxicillin 50 mg · Pill · Refused / spit out');
  });

  test('favorite foods count shared station fills toward likes but not amount', () {
    final foods = [Food(id: 'f1', name: 'Tuna'), Food(id: 'f2', name: 'Chicken')];
    final own = [
      StationFeeding(stationId: bowlIdFor('p'), feedingId: 'a', foodId: 'f1', foodType: 'WET', quartersEaten: 4),
      StationFeeding(stationId: bowlIdFor('p'), feedingId: 'b', foodId: 'f1', foodType: 'WET', quartersEaten: 4),
      StationFeeding(stationId: bowlIdFor('p'), feedingId: 'c', foodId: 'f2', foodType: 'WET', quartersEaten: 0),
    ];
    final fill = StationFeeding(stationId: 's', feedingId: 'fill', foodId: 'f2', quartersEaten: 4);
    final visits = [
      StationVisit(stationId: bowlIdFor('p'), feedingId: 'a', petId: 'p', liked: true),
      StationVisit(stationId: bowlIdFor('p'), feedingId: 'b', petId: 'p', liked: true),
      StationVisit(stationId: bowlIdFor('p'), feedingId: 'c', petId: 'p'),
      StationVisit(stationId: 's', feedingId: 'fill', petId: 'p', liked: true),
      StationVisit(stationId: 's', feedingId: 'fill', petId: 'q'),
    ];
    final sm = stationMealsFor('p', visits, [...own, fill], [Station(id: 's', name: 'Porch')]);
    expect(sm.where((m) => m.visit.stationId == 's').single.petsSharing, 2);
    final scores = foodScores('p', sm, foods);
    expect(scores.first.name, 'Tuna');
    final chicken = scores.firstWhere((s) => s.foodId == 'f2');
    expect(chicken.timesServed, 2);
    expect(chicken.timesLiked, 1);
    expect(chicken.avgQuarters, 0); // the shared fill's amount isn't counted
  });
}
