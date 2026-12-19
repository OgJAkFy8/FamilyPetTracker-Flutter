import 'package:flutter_test/flutter_test.dart';
import 'package:pettracker/data/buttons.dart';
import 'package:pettracker/data/models.dart';

void main() {
  test('main buttons: usual ones, the head of household\'s pick, chores first', () {
    final lilBit = Pet(id: 'l', name: "Lil' Bit");
    final (all, usual) = petButtons(lilBit, hasStations: false);
    expect(usual, [ActionButton.feed, ActionButton.pickUp, ActionButton.pee, ActionButton.poop, ActionButton.vomit]);
    expect(all, isNot(contains(ActionButton.arrived)), reason: 'indoor cat');

    var (main, more) = arrangeButtons(all: all, usual: usual);
    expect(main, usual);
    expect(more, containsAll([ActionButton.water, ActionButton.meds, ActionButton.litter]));
    expect(more, isNot(contains(ActionButton.feed)));

    // Picked: just these, in order; a chore's button goes first.
    (main, more) = arrangeButtons(all: all, usual: usual, chosen: ['poop', 'feed', 'nonsense'], mine: {ActionButton.water});
    expect(main, [ActionButton.water, ActionButton.poop, ActionButton.feed]);
    expect(more, contains(ActionButton.pickUp));
    expect(more, isNot(contains(ActionButton.water)));

    // Saved with the pet and the station.
    final saved = Pet.fromDoc('l', lilBit.copyWith(buttons: (['poop'],)).toMap());
    expect(saved.buttons, ['poop']);
    expect(saved.copyWith(buttons: (null,)).buttons, isNull);
    expect(Station.fromDoc('p', Station(name: 'Porch', buttons: ['feed']).toMap()).buttons, ['feed']);
    expect(Station.fromDoc('p', Station(name: 'Porch').toMap()).buttons, isNull);
  });
}
