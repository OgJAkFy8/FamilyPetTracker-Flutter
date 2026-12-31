// Which one-tap buttons a pet or a feeding station shows. The head of household picks
// the main ones for each pet and station (the same for the whole household); the rest
// are under More. Someone with a chore there gets that chore's button first.

import 'models.dart';

enum ActionButton {
  feed('🍽️', 'Put down'),

  /// The simple view's one-tap feeding: Put down becomes these two.
  wet('🥫', 'Wet'),
  dry('🥣', 'Dry'),
  seen('👀', 'Seen'),
  pickUp('🧹', 'Picked up'),
  water(waterEmoji, 'Water'),
  pee(peeEmoji, 'Pee'),
  poop('💩', 'Poop'),
  vomit('🤢', 'Vomit'),
  hairball('🧶', 'Hairball'),
  meds('💊', 'Meds'),
  litter('🪣', 'Litter'),
  walk('🦮', 'Walk'),
  arrived('🏠', 'Arrived'),
  left('🌳', 'Left'),

  /// Stations only: the full fill form.
  fill('📋', 'Food details');

  const ActionButton(this.emoji, this.label);
  final String emoji, label;
  static ActionButton? from(String k) => values.where((v) => v.name == k).firstOrNull;
}

/// The button for a chore, if it has one.
ActionButton? buttonForChore(ChoreKind k) => switch (k) {
  ChoreKind.feed => ActionButton.feed,
  ChoreKind.pickUp => ActionButton.pickUp,
  ChoreKind.water => ActionButton.water,
  ChoreKind.litter => ActionButton.litter,
  ChoreKind.walk => ActionButton.walk,
  ChoreKind.meds => ActionButton.meds,
  ChoreKind.custom => null,
};

/// The buttons that make sense for a pet, and the main ones it starts with.
(List<ActionButton> all, List<ActionButton> main) petButtons(Pet pet, {required bool hasStations}) {
  const b = ActionButton.values;
  final all = [
    for (final x in b)
      if (x != ActionButton.fill &&
          x != ActionButton.wet &&
          x != ActionButton.dry &&
          (x != ActionButton.seen || hasStations) &&
          (x != ActionButton.walk || pet.walks) &&
          ((x != ActionButton.arrived && x != ActionButton.left) || pet.outdoor))
        x,
  ];
  final main = pet.outdoor
      ? (hasStations
            ? [ActionButton.feed, ActionButton.seen, ActionButton.arrived, ActionButton.left]
            : [ActionButton.feed, ActionButton.pickUp, ActionButton.arrived, ActionButton.left])
      : [ActionButton.feed, ActionButton.pickUp, ActionButton.pee, ActionButton.poop, ActionButton.vomit, if (pet.walks) ActionButton.walk];
  return (all, main);
}

/// A feeding station's buttons, and the main ones it starts with.
const stationButtons = [ActionButton.feed, ActionButton.seen, ActionButton.pickUp, ActionButton.water, ActionButton.fill];
const stationMainButtons = [ActionButton.feed, ActionButton.seen, ActionButton.pickUp, ActionButton.water];

/// In the simple view, Put down is a Wet and a Dry button.
List<ActionButton> oneTapFeeding(List<ActionButton> buttons) => [
  for (final x in buttons)
    if (x == ActionButton.feed) ...[ActionButton.wet, ActionButton.dry] else x,
];

/// Main buttons and More: the chosen ones (or the usual ones), with this person's chores
/// first, and everything else that fits under More.
(List<ActionButton> main, List<ActionButton> more) arrangeButtons({
  required List<ActionButton> all,
  required List<ActionButton> usual,
  List<String>? chosen,
  Iterable<ActionButton> mine = const [],
}) {
  final picked = chosen == null ? usual : [for (final k in chosen) ?ActionButton.from(k)];
  final main = <ActionButton>{...mine, ...picked}.toList();
  return (main, [for (final x in all) if (!main.contains(x)) x]);
}
