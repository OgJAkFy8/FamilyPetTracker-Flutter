// Small building blocks shared by the screens.

import 'dart:io';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';

import '../data/models.dart';
import '../util/format.dart';

const missedColor = Color(0xFFD32F2F);
const todayColor = Color(0xFF1E88E5);
const tomorrowColor = Color(0xFFFB8C00);
const laterColor = Color(0xFF9E9E9E);

/// A photo saved on this phone, if it's here. Photos stay on the phone that took them.
File? localPhoto(String? path) {
  if (path == null) return null;
  final f = File(path);
  return f.existsSync() ? f : null;
}

class PetAvatar extends StatelessWidget {
  const PetAvatar(this.pet, {super.key, this.size = 48});
  final Pet pet;
  final double size;
  @override
  Widget build(BuildContext context) {
    final photo = localPhoto(pet.photoPath);
    final emoji = switch (pet.species.toLowerCase()) {
      'cat' => '🐱',
      'dog' => '🐶',
      'bird' => '🐦',
      'rabbit' => '🐰',
      'fish' => '🐟',
      _ => '🐾',
    };
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
      backgroundImage: photo == null ? null : FileImage(photo),
      child: photo == null ? Text(emoji, style: TextStyle(fontSize: size * 0.5)) : null,
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState(this.emoji, this.title, this.body, {super.key});
  final String emoji, title, body;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(emoji, style: const TextStyle(fontSize: 48)),
        const SizedBox(height: 8),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          body,
          textAlign: TextAlign.center,
          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    ),
  );
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Theme.of(context).colorScheme.primary, letterSpacing: 1.1));
}

class Labeled extends StatelessWidget {
  const Labeled(this.label, this.child, {super.key});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleSmall),
      const SizedBox(height: 6),
      child,
    ],
  );
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, required this.size});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// One month, Sunday first, with arrows to the months around it. What each day looks
/// like is up to [day].
class MonthGrid extends StatelessWidget {
  const MonthGrid({super.key, required this.month, required this.onMonth, required this.onDay, required this.day, this.lastMonth, this.dayShape = const CircleBorder()});
  final DateTime month;
  final ValueChanged<DateTime> onMonth, onDay;
  final Widget Function(DateTime) day;

  /// No going past this month.
  final DateTime? lastMonth;
  final ShapeBorder dayShape;

  @override
  Widget build(BuildContext context) {
    final offset = DateTime(month.year, month.month, 1).weekday % 7;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final rows = (offset + days + 6) ~/ 7;
    final atEnd = lastMonth != null && !month.isBefore(DateTime(lastMonth!.year, lastMonth!.month));
    return Column(
      children: [
        Row(
          children: [
            IconButton(onPressed: () => onMonth(DateTime(month.year, month.month - 1)), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Text(DateFormat.yMMMM().format(month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            ),
            IconButton(onPressed: atEnd ? null : () => onMonth(DateTime(month.year, month.month + 1)), icon: const Icon(Icons.chevron_right)),
          ],
        ),
        Row(
          children: [
            for (final d in ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
              Expanded(
                child: Text(d, textAlign: TextAlign.center, style: Theme.of(context).textTheme.labelMedium),
              ),
          ],
        ),
        for (var row = 0; row < rows; row++)
          Row(
            children: [
              for (var col = 0; col < 7; col++)
                Expanded(
                  child: Builder(
                    builder: (_) {
                      final n = row * 7 + col - offset + 1;
                      if (n < 1 || n > days) return const SizedBox();
                      final date = DateTime(month.year, month.month, n);
                      return AspectRatio(
                        aspectRatio: 1,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: InkWell(customBorder: dayShape, onTap: () => onDay(date), child: day(date)),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// "Now", or a date and time picked for something that happened earlier.
class DateTimeField extends StatelessWidget {
  const DateTimeField({super.key, required this.value, required this.onChanged});
  final int? value;
  final ValueChanged<int?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final start = value == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(value!);
    final date = await showDatePicker(context: context, initialDate: start, firstDate: DateTime(2020), lastDate: DateTime.now().add(const Duration(days: 1)));
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (time == null) return;
    onChanged(DateTime(date.year, date.month, date.day, time.hour, time.minute).millisecondsSinceEpoch);
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      OutlinedButton.icon(onPressed: () => _pick(context), icon: const Icon(Icons.schedule), label: Text(value == null ? 'Now' : formatDateTime(value!))),
      if (value != null) TextButton(onPressed: () => onChanged(null), child: const Text('Use now')),
    ],
  );
}

/// Pick one family member, or nobody.
class MemberPicker extends StatelessWidget {
  const MemberPicker({super.key, required this.members, required this.selected, required this.onChanged});
  final List<Member> members;
  final String? selected;
  final ValueChanged<String?> onChanged;
  @override
  Widget build(BuildContext context) {
    if (members.isEmpty) return const Text('Add family members in Settings to record who did it.');
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final m in members) ChoiceChip(label: Text(m.name), selected: m.id == selected, onSelected: (_) => onChanged(m.id == selected ? null : m.id)),
      ],
    );
  }
}

/// Pick any number of family members.
class MultiMemberPicker extends StatelessWidget {
  const MultiMemberPicker({super.key, required this.members, required this.selected, required this.onChanged});
  final List<Member> members;
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;
  @override
  Widget build(BuildContext context) {
    if (members.isEmpty) return const Text('Add family members in Settings to give someone the job.');
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final m in members)
          FilterChip(
            label: Text(m.name),
            selected: selected.contains(m.id),
            onSelected: (on) => onChanged(on ? [...selected, m.id] : selected.where((id) => id != m.id).toList()),
          ),
      ],
    );
  }
}

/// Takes a photo with the camera and keeps a copy in the app's own folder.
Future<String?> takePhoto({ImageSource source = ImageSource.camera}) async {
  final shot = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 80);
  if (shot == null) return null;
  final dir = Directory('${(await getApplicationDocumentsDirectory()).path}/photos');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final dest = '${dir.path}/${newId()}.jpg';
  await File(shot.path).copy(dest);
  return dest;
}

class PhotoField extends StatelessWidget {
  const PhotoField({super.key, required this.path, required this.onChanged});
  final String? path;
  final ValueChanged<String?> onChanged;
  @override
  Widget build(BuildContext context) {
    final photo = localPhoto(path);
    return Row(
      children: [
        if (photo != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(photo, width: 72, height: 72, fit: BoxFit.cover),
          ),
          const SizedBox(width: 12),
        ],
        OutlinedButton.icon(
          onPressed: () async {
            final p = await takePhoto();
            if (p != null) onChanged(p);
          },
          icon: const Icon(Icons.photo_camera),
          label: Text(photo == null ? 'Take photo' : 'Retake'),
        ),
        if (photo != null) IconButton(onPressed: () => onChanged(null), icon: const Icon(Icons.close), tooltip: 'Remove photo'),
      ],
    );
  }
}

/// A count with − and + buttons.
class CountStepper extends StatelessWidget {
  const CountStepper({super.key, required this.value, required this.onChanged, this.step = 1});
  final int value, step;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(onPressed: value > 0 ? () => onChanged(value - step) : null, icon: const Icon(Icons.remove_circle_outline)),
      SizedBox(
        width: step > 1 ? 36 : 24,
        child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
      ),
      IconButton(onPressed: () => onChanged(value + step), icon: const Icon(Icons.add_circle_outline)),
    ],
  );
}

/// Quarter chips plus a thumbs-up.
class AmountAndLike extends StatelessWidget {
  const AmountAndLike({super.key, required this.quarters, required this.liked, required this.onQuarters, this.onLiked, this.allowNotYet = false});
  final int quarters;
  final bool liked;
  final ValueChanged<int> onQuarters;
  final ValueChanged<bool>? onLiked;
  final bool allowNotYet;
  @override
  Widget build(BuildContext context) {
    final options = [if (allowNotYet) notChecked, 0, 1, 2, 3, 4];
    return Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final q in options)
                ChoiceChip(label: Text(q == notChecked ? 'Not yet' : quartersLabel(q)), selected: quarters == q, onSelected: (_) => onQuarters(q)),
            ],
          ),
        ),
        if (onLiked != null)
          IconButton(
            onPressed: () => onLiked!(!liked),
            tooltip: 'Liked it',
            icon: Icon(
              liked ? Icons.thumb_up : Icons.thumb_up_outlined,
              color: liked ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class CollapsibleCard extends StatelessWidget {
  const CollapsibleCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.expanded,
    required this.onToggle,
    this.leading,
    required this.children,
    this.muted = false,
  });
  final bool muted;
  final String title;
  final String? subtitle;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget? leading;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
    color: muted ? Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.6) : Theme.of(context).colorScheme.surfaceContainerLow,
    elevation: muted ? 0 : null,
    child: Column(
      children: [
        ListTile(
          leading: leading,
          textColor: muted ? Theme.of(context).colorScheme.onSurfaceVariant : null,
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle!),
          trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          onTap: onToggle,
        ),
        if (expanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final c in children) Padding(padding: const EdgeInsets.only(bottom: 12), child: c)],
            ),
          ),
      ],
    ),
  );
}

Future<bool> confirmDelete(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Delete $what?'),
      content: const Text("This can't be undone."),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
      ],
    ),
  );
  return ok == true;
}

void showMessage(BuildContext context, String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Opens the camera to read a food barcode.
Future<String?> scanBarcode(BuildContext context) => Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _ScannerPage()));

class _ScannerPage extends StatefulWidget {
  const _ScannerPage();
  @override
  State<_ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<_ScannerPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upcA, BarcodeFormat.upcE, BarcodeFormat.code128, BarcodeFormat.qrCode],
  );
  bool _done = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan the food barcode')),
    body: MobileScanner(
      controller: _controller,
      onDetect: (capture) {
        final code = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
        if (code == null || _done) return;
        _done = true;
        Navigator.of(context).pop(code);
      },
    ),
  );
}

/// "Where?" checkboxes for feeding a pet at feeding stations. Changes [selected] in place.
class StationChecks extends StatefulWidget {
  const StationChecks({super.key, required this.stations, required this.selected});
  final List<Station> stations;
  final Set<String> selected;
  @override
  State<StationChecks> createState() => _StationChecksState();
}

class _StationChecksState extends State<StationChecks> {
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text('Where?', style: Theme.of(context).textTheme.titleSmall),
      for (final s in widget.stations)
        FilterChip(
          label: Text(s.name),
          selected: widget.selected.contains(s.id),
          onSelected: (on) => setState(() => on ? widget.selected.add(s.id) : widget.selected.remove(s.id)),
        ),
    ],
  );
}

/// How much was left in a bowl when it was picked up. Stores how much was eaten.
class LeftChips extends StatelessWidget {
  const LeftChips({super.key, required this.eaten, required this.onChanged});
  final int eaten;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      for (final (q, label) in const [(notChecked, 'Not sure'), (4, 'Empty'), (3, '¼ left'), (2, '½ left'), (1, '¾ left'), (0, 'Untouched')])
        ChoiceChip(label: Text(label), selected: eaten == q, onSelected: (_) => onChanged(q)),
    ],
  );
}

/// Text with emoji, where the pee marker is drawn as a yellow drop and water as a
/// color faucet, the same on every phone.
class EmojiText extends StatelessWidget {
  const EmojiText(this.text, {super.key, this.style, this.maxLines});
  final String text;
  final TextStyle? style;

  /// Cut long text short with an ellipsis.
  final int? maxLines;
  @override
  Widget build(BuildContext context) {
    final overflow = maxLines == null ? null : TextOverflow.ellipsis;
    if (!text.contains(peeEmoji) && !text.contains(waterEmoji)) return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    final base = DefaultTextStyle.of(context).style.merge(style);
    final size = (base.fontSize ?? 14) * 1.15;
    final spans = <InlineSpan>[];
    final pattern = RegExp('${RegExp.escape(peeEmoji)}|${RegExp.escape(waterEmoji)}');
    var at = 0;
    for (final m in pattern.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: m.group(0) == peeEmoji ? Icon(Icons.water_drop, size: size, color: const Color(0xFFF2C21B)) : FaucetIcon(size: size),
        ),
      );
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return Text.rich(TextSpan(children: spans), style: style, maxLines: maxLines, overflow: overflow);
  }
}

/// The water faucet, drawn in color: a steel tap with a blue handle and a drop of water.
class FaucetIcon extends StatelessWidget {
  const FaucetIcon({super.key, this.size = 24});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: size, child: CustomPaint(painter: _FaucetPainter()));
}

class _FaucetPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 36;
    canvas.scale(s);
    const steel = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE3E8EE), Color(0xFF8C98A6)]);
    Paint fill(Color c) => Paint()..color = c;
    Paint metal(Rect r) => Paint()..shader = steel.createShader(r);
    // Wall plate.
    final plate = RRect.fromRectAndRadius(const Rect.fromLTWH(1, 8, 4, 14), const Radius.circular(1.5));
    canvas.drawRRect(plate, fill(const Color(0xFF6B7785)));
    // Pipe out of the wall, and the spout turning down.
    final pipe = Path()
      ..moveTo(4, 12)
      ..lineTo(20, 12)
      ..quadraticBezierTo(27, 12, 27, 19)
      ..lineTo(27, 24)
      ..lineTo(21, 24)
      ..lineTo(21, 20)
      ..quadraticBezierTo(21, 18, 19, 18)
      ..lineTo(4, 18)
      ..close();
    canvas.drawPath(pipe, metal(const Rect.fromLTWH(4, 12, 23, 12)));
    canvas.drawPath(pipe, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = const Color(0xFF5E6A78));
    // Valve stem and handle.
    canvas.drawRect(const Rect.fromLTWH(11, 7, 4, 5), metal(const Rect.fromLTWH(11, 7, 4, 5)));
    final handle = RRect.fromRectAndRadius(const Rect.fromLTWH(5, 3, 16, 4.5), const Radius.circular(2.25));
    canvas.drawRRect(handle, fill(const Color(0xFF1E88E5)));
    canvas.drawCircle(const Offset(13, 5.25), 1.6, fill(const Color(0xFFBBDEFB)));
    // A drop of water.
    final drop = Path()
      ..moveTo(24, 26)
      ..cubicTo(24, 26, 20, 30.5, 20, 32.2)
      ..arcToPoint(const Offset(28, 32.2), radius: const Radius.circular(4), clockwise: false)
      ..cubicTo(28, 30.5, 24, 26, 24, 26)
      ..close();
    canvas.drawPath(drop, fill(const Color(0xFF29B6F6)));
    canvas.drawCircle(const Offset(22.6, 32), 0.9, fill(const Color(0xFFE1F5FE)));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
