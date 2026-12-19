import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pettracker/ui/kid.dart';

void main() {
  test('the kids look has readable text on light and dark phones', () {
    for (final b in Brightness.values) {
      final t = kidTheme(b);
      for (final style in [t.textTheme.headlineSmall, t.textTheme.titleLarge, t.textTheme.bodyMedium, t.textTheme.labelLarge]) {
        expect(style?.color, t.colorScheme.onSurface, reason: '$b');
      }
      // Still the bigger size.
      expect(t.textTheme.bodyMedium!.fontSize, greaterThan(Typography.englishLike2021.bodyMedium!.fontSize!));
    }
  });
}
