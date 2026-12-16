import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/chores.dart';
import 'package:pettracker/data/models.dart';

int ms(int y, int m, int d, [int h = 0, int min = 0]) => DateTime(y, m, d, h, min).millisecondsSinceEpoch;

void main() {
  // Monday 7 December 2026.
  final start = ms(2026, 12, 7, 6);
  final day = DateTime(2026, 12, 9);

  test('feeding a pet checks off its feed chore, on time or late', () {
    final c = Chore(kind: ChoreKind.feed.key, petId: 'frankie', assignees: ['sam'], dueMinutes: 7 * 60, graceMinutes: 60, createdAt: start);
    var book = ChoreBook(chores: [c], stationFeedings: [StationFeeding(stationId: bowlIdFor('frankie'), feedingId: 'f', foodType: 'WET', memberId: 'sam', timestamp: ms(2026, 12, 9, 7, 30))]);
    var cd = book.on(c, day, ms(2026, 12, 9, 12));
    expect(cd.state, ChoreState.done);
    expect(cd.creditTo, 'sam');
    expect(cd.points, 2);

    book = ChoreBook(chores: [c], stationFeedings: [StationFeeding(stationId: bowlIdFor('frankie'), feedingId: 'f', foodType: 'WET', memberId: 'mia', timestamp: ms(2026, 12, 9, 10))]);
    cd = book.on(c, day, ms(2026, 12, 9, 12));
    expect(cd.state, ChoreState.late);
    // Whoever did it gets the (half) points.
    expect(cd.creditTo, 'mia');
    expect(cd.points, 1);

    // Another pet's meal doesn't count.
    book = ChoreBook(chores: [c], stationFeedings: [StationFeeding(stationId: bowlIdFor('lilbit'), feedingId: 'f', foodType: 'WET', timestamp: ms(2026, 12, 9, 7))]);
    expect(book.on(c, day, ms(2026, 12, 9, 7, 30)).state, ChoreState.due);
    expect(book.on(c, day, ms(2026, 12, 9, 9)).state, ChoreState.overdue);
    expect(book.on(c, day, ms(2026, 12, 9, 6)).state, ChoreState.upcoming);
  });

  test('breakfast and dinner split the day, so one meal checks off one of them', () {
    final am = Chore(kind: ChoreKind.feed.key, petId: 'frankie', dueMinutes: 7 * 60, createdAt: start);
    final pm = Chore(kind: ChoreKind.feed.key, petId: 'frankie', dueMinutes: 18 * 60, createdAt: start);
    final book = ChoreBook(chores: [am, pm], stationFeedings: [StationFeeding(stationId: bowlIdFor('frankie'), feedingId: 'f', foodType: 'WET', timestamp: ms(2026, 12, 9, 17, 50))]);
    final now = ms(2026, 12, 9, 20);
    expect(book.on(am, day, now).state, ChoreState.overdue);
    expect(book.on(pm, day, now).state, ChoreState.done);
  });

  test('station chores, water, litter and Done by hand', () {
    final pick = Chore(kind: ChoreKind.pickUp.key, stationId: 'porch', dueMinutes: 20 * 60, createdAt: start);
    final water = Chore(kind: ChoreKind.water.key, dueMinutes: 8 * 60, createdAt: start);
    final brush = Chore(kind: ChoreKind.custom.key, name: 'Brush', dueMinutes: 9 * 60, createdAt: start);
    final book = ChoreBook(
      chores: [pick, water, brush],
      stationFeedings: [
        StationFeeding(stationId: 'porch', feedingId: 'x', foodType: 'DRY', timestamp: ms(2026, 12, 9, 7)),
        StationFeeding(stationId: 'porch', feedingId: 'y', foodType: StationFeeding.cleared, memberId: 'mia', timestamp: ms(2026, 12, 9, 20, 5)),
      ],
      health: [HealthEvent(petId: 'lilbit', type: HealthType.water.key, timestamp: ms(2026, 12, 9, 8))],
      marks: [ChoreMark(choreId: brush.id, day: dayKey(day), memberId: 'sam', timestamp: ms(2026, 12, 9, 9, 30))],
    );
    final now = ms(2026, 12, 9, 22);
    expect(book.on(pick, day, now).doneBy, 'mia');
    expect(book.on(water, day, now).state, ChoreState.done);
    expect(book.on(brush, day, now).creditTo, 'sam');
  });

  test('taking turns each day or each week', () {
    final daily = Chore(kind: ChoreKind.litter.key, assignees: ['sam', 'mia'], rotate: Rotate.daily.key, createdAt: start);
    expect(doersOn(daily, DateTime(2026, 12, 7)), ['sam']);
    expect(doersOn(daily, DateTime(2026, 12, 8)), ['mia']);
    expect(doersOn(daily, DateTime(2026, 12, 9)), ['sam']);

    // Mon/Wed/Fri still alternates.
    final mwf = Chore(kind: ChoreKind.litter.key, assignees: ['sam', 'mia'], rotate: Rotate.daily.key, weekdays: [1, 3, 5], createdAt: start);
    expect(doersOn(mwf, DateTime(2026, 12, 7)), ['sam']);
    expect(doersOn(mwf, DateTime(2026, 12, 9)), ['mia']);
    expect(doersOn(mwf, DateTime(2026, 12, 11)), ['sam']);
    expect(happensOn(mwf, DateTime(2026, 12, 8)), isFalse);

    final weekly = Chore(kind: ChoreKind.water.key, assignees: ['sam', 'mia'], rotate: Rotate.weekly.key, createdAt: start);
    expect(doersOn(weekly, DateTime(2026, 12, 12)), ['sam']);
    // A new week starts on Sunday.
    expect(doersOn(weekly, DateTime(2026, 12, 13)), ['mia']);

    // Nothing before the chore was made.
    expect(happensOn(daily, DateTime(2026, 12, 6)), isFalse);
  });

  test('streaks: excused days count, a missed day breaks it, today waits', () {
    final c = Chore(kind: ChoreKind.water.key, assignees: ['mia'], dueMinutes: 8 * 60, createdAt: start);
    HealthEvent w(int d) => HealthEvent(petId: 'p', type: HealthType.water.key, memberId: 'mia', timestamp: ms(2026, 12, d, 8));
    final book = ChoreBook(
      chores: [c],
      health: [w(7), w(9), w(10), w(11)],
      marks: [ChoreMark(choreId: c.id, day: dayKey(DateTime(2026, 12, 8)), mark: ChoreMark.excused)],
    );
    // 12 Dec at 9 AM: today not done yet (overdue), but it doesn't break the streak.
    expect(book.streak(ms(2026, 12, 12, 9), memberId: 'mia'), 5);
    expect(book.streak(ms(2026, 12, 12, 9), memberId: 'sam'), 0);
    // The next day, the 12th counts as missed.
    expect(book.streak(ms(2026, 12, 13, 9)), 0);
    // Nobody has checked the jobs yet, so no points.
    expect(book.points(weekStart(DateTime(2026, 12, 9)), ms(2026, 12, 12, 9)), isEmpty);
  });

  test('points count once someone else checks the job, on the day it was done', () {
    final c = Chore(kind: ChoreKind.water.key, assignees: ['mia'], dueMinutes: 8 * 60, createdAt: start);
    // Done Saturday the 12th; checked on Sunday the 13th, when a new week starts.
    final marks = [ChoreMark(choreId: c.id, day: '2026-12-12', mark: ChoreMark.validated, memberId: 'sam', timestamp: ms(2026, 12, 13, 9))];
    final water = HealthEvent(petId: 'p', type: HealthType.water.key, memberId: 'mia', timestamp: ms(2026, 12, 12, 8));
    final unchecked = ChoreBook(chores: [c], health: [water]).on(c, DateTime(2026, 12, 12), ms(2026, 12, 12, 9));
    expect(unchecked.awaitingCheck, isTrue);
    expect(unchecked.canValidate('mia'), isFalse);
    expect(unchecked.canValidate('mia', head: true), isTrue);
    expect(unchecked.canValidate('sam'), isTrue);

    final book = ChoreBook(chores: [c], health: [water], marks: marks);
    final now = ms(2026, 12, 13, 10);
    expect(book.on(c, DateTime(2026, 12, 12), now).validatedBy, 'sam');
    expect(book.points(DateTime(2026, 12, 6), now), {'mia': 1});
    // Not in the new week's points, since it was done last week.
    expect(book.points(DateTime(2026, 12, 13), now), isEmpty);
    expect(book.awaitingCheck(now), isEmpty);
  });

  test('chore reminders: when due, and a nudge if still not done; points only when on', () {
    final c = Chore(kind: ChoreKind.feed.key, petId: 'frankie', assignees: ['sam'], dueMinutes: 7 * 60, graceMinutes: 60, createdAt: start);
    final book = ChoreBook(chores: [c]);
    final members = [Member(id: 'sam', name: 'Sam', chores: true)];
    final pets = [Pet(id: 'frankie', name: 'Frankie')];
    final now = ms(2026, 12, 9, 6);
    var alerts = choreAlerts(book, me: 'sam', members: members, pets: pets, stations: const [], now: now);
    expect(alerts.first.at, ms(2026, 12, 9, 7));
    expect(alerts.first.body, 'Your chore');
    expect(alerts[1].title, startsWith('⏰ Still to do'));
    expect(alerts[1].body, isNot(contains('points')));
    alerts = choreAlerts(book, me: 'sam', members: members, pets: pets, stations: const [], now: now, points: true);
    expect(alerts.first.body, contains('⭐'));
    expect(choreAlerts(book, me: 'mia', members: members, pets: pets, stations: const [], now: now), isEmpty, reason: 'only your own chores');
  });
}
