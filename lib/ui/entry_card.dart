// One logged entry (a meal, a health note, a walk...) as a card. Tapping it edits it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../util/format.dart';
import 'quick.dart';
import 'widgets.dart';

class Entry {
  final int time;
  final String title, detail, notes;
  final String? photo, who;
  final String col;
  final Record record;
  Entry(this.time, this.title, this.col, this.record, {this.detail = '', this.notes = '', this.photo, this.who});

  // [names] is the family members' names by id.
  factory Entry.health(HealthEvent h, Map<String, String> names) => Entry(
    h.timestamp,
    '${HealthType.from(h.type).emoji} ${HealthType.from(h.type).label}${h.count > 1 ? ' ×${h.count}' : ''}',
    Col.health,
    h,
    photo: h.photoPath,
    notes: h.notes,
    who: names[h.memberId],
  );
  factory Entry.med(MedDose d, Map<String, String> names) => Entry(d.timestamp, d.label, Col.meds, d, notes: d.notes, who: names[d.memberId]);
  factory Entry.walk(Walk w, Map<String, String> names) =>
      Entry(w.timestamp, ['🦮 Walk', walkSummary(w.minutes, w.meters)].where((s) => s.isNotEmpty).join(' · '), Col.walks, w, notes: w.notes, who: names[w.memberId]);
  factory Entry.presence(PresenceEvent p, Map<String, String> names) =>
      Entry(p.timestamp, p.arrived ? '🏠 Arrived' : '🌳 Left', Col.presence, p, notes: p.notes, who: names[p.memberId]);
  factory Entry.seen(StationVisit v, Map<String, String> bowlNames, Map<String, String> names) => Entry(
    v.timestamp,
    '👀 Seen at ${bowlNames[v.stationId] ?? 'a station'}${v.liked ? '  👍' : ''}',
    Col.stationVisits,
    v,
    notes: v.notes,
    who: names[v.memberId],
  );
}

class EntryCard extends ConsumerWidget {
  const EntryCard(this.entry, {super.key});
  final Entry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = entry;
    final photo = localPhoto(e.photo);
    final subtitle = [e.detail, formatDateTime(e.time) + (e.who != null ? ' · by ${e.who}' : '')].where((s) => s.isNotEmpty).join(' · ');
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: () => editEntry(context, ref, e.col, e.record),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (photo != null) ...[
                GestureDetector(
                  onTap: () => showDialog(
                    context: context,
                    builder: (_) => Dialog(child: Image.file(photo)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(photo, width: 64, height: 64, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    EmojiText(e.title, style: Theme.of(context).textTheme.titleSmall),
                    Text(subtitle, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    if (e.notes.isNotEmpty) Text(e.notes),
                  ],
                ),
              ),
              const Icon(Icons.edit_outlined, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
