// The evening pick-up reminder: a set time, or sunset plus a little, from a city picked
// by hand. Kept on this phone; the city is never uploaded.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/sun.dart';
import '../state.dart';
import '../util/format.dart';
import 'widgets.dart';

class PickupReminderSettings extends ConsumerWidget {
  const PickupReminderSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(pickupSettingsProvider);
    final today = DateTime.now();
    final tonight = s.pickupOn(today);
    String hm(int minutes) => formatTime(DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60).millisecondsSinceEpoch);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Remind me to pick up the outdoor bowls'),
          subtitle: Text(s.on ? 'Tonight at ${formatTime(tonight.millisecondsSinceEpoch)}' : 'Off'),
          value: s.on,
          onChanged: (v) => ref.read(pickupOnProvider.notifier).set(v),
        ),
        if (s.on) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Set time')),
              ButtonSegment(value: true, label: Text('After sunset')),
            ],
            selected: {s.atSunset},
            onSelectionChanged: (v) => ref.read(pickupAtSunsetProvider.notifier).set(v.first),
          ),
          if (!s.atSunset)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Time'),
              trailing: OutlinedButton(
                onPressed: () async {
                  final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: s.timeOfDay ~/ 60, minute: s.timeOfDay % 60));
                  if (t != null) ref.read(pickupTimeProvider.notifier).set(t.hour * 60 + t.minute);
                },
                child: Text(hm(s.timeOfDay)),
              ),
            )
          else ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Nearby city'),
              subtitle: Text(s.city == null ? 'Pick one so the phone can work out sunset. Until then, the set time is used.' : s.city!.label),
              trailing: OutlinedButton(
                onPressed: () async {
                  final city = await Navigator.push<City>(context, MaterialPageRoute(builder: (_) => const CityPickerScreen()));
                  if (city != null) ref.read(pickupCityProvider.notifier).set(city.line);
                },
                child: Text(s.city == null ? 'Choose' : 'Change'),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Minutes after sunset'),
              trailing: CountStepper(
                value: s.sunsetOffset,
                step: 15,
                onChanged: (v) => ref.read(pickupSunsetOffsetProvider.notifier).set(v.clamp(0, 180)),
              ),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Leftover reminder'),
            subtitle: Text(
              s.leftover
                  ? 'Again ${s.leftoverAfter} minutes later if food is still out'
                  : 'Off. Turn on for a second reminder if the bowls are still out.',
            ),
            value: s.leftover,
            onChanged: (v) => ref.read(leftoverOnProvider.notifier).set(v),
          ),
          if (s.leftover)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Minutes later'),
              trailing: CountStepper(
                value: s.leftoverAfter,
                step: 15,
                onChanged: (v) => ref.read(leftoverAfterProvider.notifier).set(v.clamp(15, 240)),
              ),
            ),
        ],
      ],
    );
  }
}

/// Search the built-in city list. Nothing leaves the phone.
class CityPickerScreen extends StatefulWidget {
  const CityPickerScreen({super.key});
  @override
  State<CityPickerScreen> createState() => _CityPickerScreenState();
}

class _CityPickerScreenState extends State<CityPickerScreen> {
  List<City> all = const [];
  String query = '';

  @override
  void initState() {
    super.initState();
    rootBundle.loadString('assets/cities.txt').then((text) {
      if (!mounted) return;
      setState(() => all = text.split('\n').map(City.parse).whereType<City>().toList());
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final matches = q.isEmpty ? const <City>[] : all.where((c) => c.label.toLowerCase().startsWith(q) || c.name.toLowerCase().contains(q)).take(50).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Nearby city')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => query = v),
              decoration: const InputDecoration(
                labelText: 'City name',
                helperText: 'Any large city near you works. Only used on this phone to work out sunset.',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                for (final c in matches) ListTile(title: Text(c.label), onTap: () => Navigator.pop(context, c)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
