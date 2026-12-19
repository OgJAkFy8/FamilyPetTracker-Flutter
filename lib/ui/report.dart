// Share the day: a plain-text summary sent by text, email, or anything else on the phone.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../data/reminder_logic.dart';
import '../data/report.dart';
import '../state.dart';
import '../util/format.dart';

/// Opens a preview of the day's report for one pet ([petId]) or everyone, with a day
/// picker, Copy and Share.
Future<void> showDayReport(BuildContext context, WidgetRef ref, {String? petId}) async {
  List<T> l<T>(StreamProvider<List<T>> p) => ref.read(p).value ?? <T>[];
  final data = ReportData(
    pets: l(petsProvider),
    foods: l(foodsProvider),
    health: l(healthProvider),
    meds: l(medsProvider),
    presence: l(presenceProvider),
    walks: l(walksProvider),
    stations: l(stationsProvider),
    fills: l(stationFeedingsProvider),
    visits: l(stationVisitsProvider),
    members: l(membersProvider),
  );
  final today = dateOnly(DateTime.now());
  var day = today;
  var full = false;
  var inOrder = false;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => StatefulBuilder(
      builder: (c, setLocal) {
        final text = dayReport(data, day, petId: petId, full: full, inOrder: inOrder);
        final yesterday = today.subtract(const Duration(days: 1));
        final other = day != today && day != yesterday;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.85),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Text('Share the day', style: Theme.of(c).textTheme.titleLarge),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(label: const Text('Today'), selected: day == today, onSelected: (_) => setLocal(() => day = today)),
                    ChoiceChip(label: const Text('Yesterday'), selected: day == yesterday, onSelected: (_) => setLocal(() => day = yesterday)),
                    ChoiceChip(
                      label: Text(other ? formatDate(day) : 'Pick a day'),
                      selected: other,
                      onSelected: (_) async {
                        final picked = await showDatePicker(context: c, initialDate: day, firstDate: DateTime(2020), lastDate: today);
                        if (picked != null) setLocal(() => day = dateOnly(picked));
                      },
                    ),
                  ],
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Summary')),
                    ButtonSegment(value: true, label: Text("Full day's log")),
                  ],
                  selected: {full},
                  onSelectionChanged: (v) => setLocal(() => full = v.first),
                ),
                // The full log for everyone: by pet and station, or one list in time order.
                if (full && petId == null)
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('By pet & station')),
                      ButtonSegment(value: true, label: Text('In time order')),
                    ],
                    selected: {inOrder},
                    onSelectionChanged: (v) => setLocal(() => inOrder = v.first),
                  ),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(c).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SingleChildScrollView(child: SelectableText(text)),
                  ),
                ),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: text));
                          if (c.mounted) Navigator.pop(c);
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report copied')));
                        },
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy'),
                      ),
                    ),
                    Expanded(
                      child: Builder(
                        builder: (b) => FilledButton.icon(
                          onPressed: () {
                            final box = b.findRenderObject() as RenderBox?;
                            SharePlus.instance.share(
                              ShareParams(
                                text: text,
                                subject: text.split('\n').first.replaceAll('🐾 ', ''),
                                sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
                              ),
                            );
                          },
                          icon: const Icon(Icons.share),
                          label: const Text('Text, email…'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
