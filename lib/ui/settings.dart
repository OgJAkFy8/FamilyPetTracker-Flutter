// Settings: who's holding this phone, pets, stations, family, the dashboard shading,
// and the shared household. Adding and changing pets, stations and family is for the
// head of household (the person who created it).

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/insights.dart';
import '../data/models.dart';
import '../state.dart';
import 'foods.dart';
import 'pet_edit.dart';
import 'sign_in.dart';
import 'stations.dart';
import 'pickup_settings.dart';
import 'widgets.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pets = ref.list(petsProvider)..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final stations = ref.list(stationsProvider);
    final members = ref.list(membersProvider);
    final me = ref.watch(currentMemberIdProvider);
    final hours = ref.watch(fedWindowHoursProvider);
    final household = ref.watch(householdProvider).value;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final isHead = household == null || household.ownerUid.isEmpty || household.ownerUid == uid;
    final store = ref.read(storeProvider);
    void open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SectionLabel('Who is using this phone?'),
          const SizedBox(height: 6),
          if (members.isEmpty)
            const Text('Add family members below, then pick yourself.')
          else
            Wrap(
              spacing: 8,
              children: [
                for (final m in members)
                  ChoiceChip(label: Text(m.name), selected: m.id == me, onSelected: (_) => ref.read(currentMemberIdProvider.notifier).set(m.id)),
              ],
            ),
          const Text('Reminders for other people only ring on their phones.', style: TextStyle(fontSize: 12)),
          const SizedBox(height: 24),
          const SectionLabel('Logging'),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Advanced mode'),
          subtitle: const Text(
            'Off (Basic): the big, simple look, and Feed is one tap (Dry, Wet, Wet + Dry, Top off). On: the regular screens, and Feed opens the full form with foods, portions, meds and how much of the last meal was eaten.',
          ),
          value: ref.watch(advancedModeProvider),
          onChanged: (v) => ref.read(advancedModeProvider.notifier).set(v),
        ),
        const SizedBox(height: 16),
        const SectionLabel('Dashboard'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Shade a pet\'s tile when fed within'),
            subtitle: Text('$hours hour${hours == 1 ? '' : 's'}'),
            trailing: CountStepper(value: hours, onChanged: (v) => ref.read(fedWindowHoursProvider.notifier).set(v.clamp(1, 24))),
          ),
          Builder(
            builder: (_) {
              final lead = ref.watch(arrivalLeadMinutesProvider);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Feeding an outdoor pet logs its arrival'),
                subtitle: Text(lead == 0 ? 'Off' : '$lead minute${lead == 1 ? '' : 's'} before the feeding, unless it already arrived'),
                trailing: CountStepper(value: lead, onChanged: (v) => ref.read(arrivalLeadMinutesProvider.notifier).set(v.clamp(0, 30))),
              );
            },
          ),
          const SizedBox(height: 16),
          const SectionLabel('Evening pick-up reminder'),
          const PickupReminderSettings(),
          const SizedBox(height: 16),
          const SectionLabel('Water reminder'),
          Consumer(
            builder: (context, ref, _) {
              final hours = ref.watch(waterHoursProvider);
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Remind me to clean the water'),
                subtitle: Text(hours == 0 ? 'Off' : 'After ${waterAge(hours)} of the same water. Feeding asks about water once it is due.'),
                trailing: CountStepper(value: hours, step: 6, onChanged: (v) => ref.read(waterHoursProvider.notifier).set(v.clamp(0, 72))),
              );
            },
          ),
          const SizedBox(height: 16),
          if (!isHead)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Only the head of household can add or change pets, feeding stations and family members.'),
              ),
            ),
          const SectionLabel('Pets'),
          for (final p in pets)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: PetAvatar(p, size: 40),
              title: Text(p.name),
              subtitle: Text(p.species + (p.outdoor ? ' · comes and goes' : '')),
              trailing: isHead ? const Icon(Icons.chevron_right) : null,
              onTap: isHead ? () => open(PetEditScreen(petId: p.id)) : null,
            ),
          if (isHead) TextButton.icon(onPressed: () => open(const PetEditScreen()), icon: const Icon(Icons.add), label: const Text('Add pet')),
          const SizedBox(height: 16),
          const SectionLabel('Feeding stations'),
          for (final s in stations)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Text('🥣', style: TextStyle(fontSize: 24)),
              title: Text(s.name),
              trailing: isHead ? const Icon(Icons.chevron_right) : null,
              onTap: isHead ? () => open(StationEditScreen(stationId: s.id)) : null,
            ),
          if (isHead)
            TextButton.icon(onPressed: () => open(const StationEditScreen()), icon: const Icon(Icons.add), label: const Text('Add feeding station')),
          const SizedBox(height: 16),
          const SectionLabel('Foods'),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Text('🥫', style: TextStyle(fontSize: 24)),
          title: const Text('Foods'),
          subtitle: const Text('Scan to add; fix names, flavors and sizes'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => open(const FoodsScreen()),
        ),
        const SizedBox(height: 16),
        const SectionLabel('Family'),
          for (final m in members)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.person_outline),
              title: Text(m.name + (m.id == me ? ' (this phone)' : '')),
              trailing: isHead
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Rename',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () async {
                            final name = await _askName(context, 'Rename', m.name);
                            if (name != null) store.renameMember(m, name);
                          },
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (await confirmDelete(context, m.name)) store.deleteMember(m);
                          },
                        ),
                      ],
                    )
                  : null,
            ),
          if (isHead)
            TextButton.icon(
              onPressed: () async {
                final name = await _askName(context, 'Add family member', '');
                if (name != null) store.addMember(name);
              },
              icon: const Icon(Icons.person_add),
              label: const Text('Add family member'),
            ),
          const SizedBox(height: 24),
          const SectionLabel('Chores'),
          _ChoresSettings(members: members, isHead: isHead),
          const SizedBox(height: 24),
          const SectionLabel('Sharing'),
          if (household != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Text(household.name, style: Theme.of(context).textTheme.titleMedium),
                    const Text('To add a phone, install the app there and enter this invite code:'),
                    Row(
                      children: [
                        SelectableText(household.inviteCode, style: Theme.of(context).textTheme.headlineSmall?.copyWith(letterSpacing: 3)),
                        IconButton(
                          tooltip: 'Copy code',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: household.inviteCode));
                            showMessage(context, 'Invite code copied');
                          },
                        ),
                      ],
                    ),
                    if (isHead)
                      TextButton.icon(
                        onPressed: () async {
                          if (!await _confirm(
                            context,
                            'Make a new invite code?',
                            'The old code stops working. Phones already in the household stay in.',
                          )) {
                            return;
                          }
                          await ref.read(repoProvider).newInviteCode(household);
                        },
                        icon: const Icon(Icons.refresh),
                        label: const Text('New invite code'),
                      ),
                    const Divider(),
                    Text('Phones in this household (${household.memberUids.length})', style: Theme.of(context).textTheme.titleSmall),
                    for (final id in household.memberUids)
                      Row(
                        children: [
                          Icon(id == household.ownerUid ? Icons.shield_outlined : Icons.phone_android, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${household.memberNames[id] ?? 'Phone ${id.substring(0, 5)}'}'
                              '${id == household.ownerUid ? ' · head of household' : ''}${id == uid ? ' · this phone' : ''}',
                            ),
                          ),
                          if (isHead && id != household.ownerUid)
                            IconButton(
                              tooltip: 'Remove this phone',
                              icon: const Icon(Icons.person_remove_outlined),
                              onPressed: () async {
                                if (!await _confirm(
                                  context,
                                  'Remove ${household.memberNames[id] ?? 'this phone'}?',
                                  "It loses access right away. You'll also get a new invite code, so the old one can't be used to come back.",
                                )) {
                                  return;
                                }
                                await ref.read(repoProvider).newInviteCode(household, removeUid: id);
                              },
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text('Signed in as ${FirebaseAuth.instance.currentUser?.email ?? 'a guest (invite code)'}', style: Theme.of(context).textTheme.bodySmall),
          Wrap(
            spacing: 8,
            children: [
              if (!isHead)
                OutlinedButton(
                  onPressed: () async {
                    if (!await _confirm(
                      context,
                      'Leave this household?',
                      "This phone stops seeing the household. You'd need a new invite code to come back.",
                    )) {
                      return;
                    }
                    final hid = household.id;
                    if (uid != null) await ref.read(repoProvider).leaveHousehold(hid, uid);
                    ref.read(householdIdProvider.notifier).set(null);
                  },
                  child: const Text('Leave household'),
                ),
              OutlinedButton(
                onPressed: () async {
                  if (!await _confirm(context, 'Sign out?', 'You can sign in again any time.')) return;
                  ref.read(householdIdProvider.notifier).set(null);
                  await signOut();
                },
                child: const Text('Sign out'),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const SectionLabel('About'),
          const _AboutTile(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Future<String?> _askName(BuildContext context, String title, String initial) async {
    final c = TextEditingController(text: initial);
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    c.dispose();
    return (name == null || name.isEmpty) ? null : name;
  }

  Future<bool> _confirm(BuildContext context, String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('OK')),
          ],
        ),
      ) ==
      true;
}

/// The app's version and build number, matching the Build number on GitHub releases.
class _AboutTile extends StatelessWidget {
  const _AboutTile();
  @override
  Widget build(BuildContext context) => FutureBuilder<PackageInfo>(
    future: PackageInfo.fromPlatform(),
    builder: (context, snap) {
      final info = snap.data;
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Text('🐾', style: TextStyle(fontSize: 28)),
        title: const Text('Pet Tracker'),
        subtitle: Text(
          info == null ? '' : 'Version ${info.version} · Build ${info.buildNumber}\nCity list from GeoNames (geonames.org), CC BY 4.0',
        ),
      );
    },
  );
}

/// Shown when someone signs in but hasn't said which family member they are.
class WhoAreYouCard extends ConsumerWidget {
  const WhoAreYouCard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.list(membersProvider);
    if (members.isEmpty || ref.watch(currentMemberIdProvider) != null) return const SizedBox();
    return Material(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Who is using this phone?'),
            Wrap(
              spacing: 8,
              children: [
                for (final Member m in members)
                  ActionChip(label: Text(m.name), onPressed: () => ref.read(currentMemberIdProvider.notifier).set(m.id)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Moving names into Chores turns it on; moving everyone out hides it again. Past
/// chores and points are kept.
class _ChoresSettings extends ConsumerWidget {
  const _ChoresSettings({required this.members, required this.isHead});
  final List<Member> members;
  final bool isHead;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.read(storeProvider);
    final doing = members.where((m) => m.chores).toList();
    final notDoing = members.where((m) => !m.chores).toList();
    final small = Theme.of(context).textTheme.bodySmall;
    Widget chip(Member m, bool on) => isHead
        ? InputChip(
            label: Text(m.name),
            avatar: Icon(on ? Icons.arrow_downward : Icons.arrow_upward, size: 18),
            tooltip: on ? 'Take out of Chores' : 'Move into Chores',
            onPressed: () => store.setMemberChores(m, !on),
          )
        : Chip(label: Text(m.name));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Text(
          doing.isEmpty
              ? 'Chores is off. Move someone in to turn on a Chores tab, where you hand out jobs like feeding, water and the litter box, with a reminder when each is due.'
              : 'Chores is on for everyone in the household.',
          style: small,
        ),
        Text('Doing chores', style: Theme.of(context).textTheme.titleSmall),
        if (doing.isEmpty) Text('Nobody yet', style: small),
        Wrap(spacing: 8, runSpacing: 4, children: [for (final m in doing) chip(m, true)]),
        Text('Family members', style: Theme.of(context).textTheme.titleSmall),
        if (notDoing.isEmpty) Text(members.isEmpty ? 'Add family members above first.' : 'Everyone is doing chores.', style: small),
        Wrap(spacing: 8, runSpacing: 4, children: [for (final m in notDoing) chip(m, false)]),
        if (isHead) Text('Tap a name to move it. Moving everyone out hides Chores again; past chores and points are kept.', style: small),
        if (!isHead) Text('Only the head of household can change who does chores.', style: small),
        if (doing.isNotEmpty)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Points and stars'),
            subtitle: const Text('Off: chores are reminders that check themselves off. On (this phone): points, streaks, and a check by someone else.'),
            value: ref.watch(chorePointsProvider),
            onChanged: (v) => ref.read(chorePointsProvider.notifier).set(v),
          ),
      ],
    );
  }
}
