import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'data/care_alerts.dart';
import 'data/chores.dart';
import 'data/models.dart';
import 'notifications.dart';
import 'state.dart';
import 'ui/calendar.dart';
import 'ui/chores.dart';
import 'ui/home.dart';
import 'ui/kid.dart';
import 'ui/settings.dart';
import 'ui/sign_in.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  final prefs = await SharedPreferences.getInstance();
  await Notifications.instance.init();
  runApp(ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs)], child: const PetTrackerApp()));
}

class PetTrackerApp extends StatelessWidget {
  const PetTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D6B), brightness: b),
    );
    return MaterialApp(
      title: 'Pet Tracker',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      // Keep every screen, sheet and note above the phone's own navigation buttons.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainer,
        child: SafeArea(top: false, child: child ?? const SizedBox()),
      ),
      home: const _Gate(),
    );
  }
}

/// Sign in, then pick a household, then the app.
class _Gate extends ConsumerWidget {
  const _Gate();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    if (auth.isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (auth.value == null) return const SignInScreen();
    if (ref.watch(householdIdProvider) == null) return const HouseholdSetupScreen();
    return const MainTabs();
  }
}

class MainTabs extends ConsumerStatefulWidget {
  const MainTabs({super.key});
  @override
  ConsumerState<MainTabs> createState() => _MainTabsState();
}

class _MainTabsState extends ConsumerState<MainTabs> {
  int tab = 0;
  StreamSubscription<ReminderTap>? _taps;
  ReminderTap? _pending;

  @override
  void initState() {
    super.initState();
    _pending = Notifications.instance.launchTap;
    Notifications.instance.launchTap = null;
    _taps = Notifications.instance.taps.listen((t) {
      _pending = t;
      _handlePending();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!await Notifications.instance.permissionGranted()) await Notifications.instance.requestPermission();
    });
  }

  @override
  void dispose() {
    _taps?.cancel();
    super.dispose();
  }

  /// A tap on a reminder opens the calendar; its Done button also marks it done.
  void _handlePending() {
    final t = _pending;
    final reminders = ref.read(remindersProvider).value;
    if (t == null || reminders == null) return;
    _pending = null;
    final r = reminders.where((r) => r.id == t.reminderId).firstOrNull;
    if (t.done && r != null) ref.read(storeProvider).setReminderDone(r, t.at, true);
    setState(() => tab = _calendarTab);
  }

  int get _calendarTab => ref.read(choresOnProvider) ? 2 : 1;

  void _reschedule() {
    final store = ref.read(storeProvider);
    final stations = ref.read(stationsProvider).value ?? const [];
    final now = nowMs();
    Notifications.instance.reschedule(
      ref.read(remindersProvider).value ?? const [],
      ref.read(petsProvider).value ?? const [],
      ref.read(currentMemberIdProvider),
      careAlerts(
        now: now,
        pickup: ref.read(pickupSettingsProvider),
        hasStations: stations.isNotEmpty,
        foodDownOutside: stations.any((s) => store.lastFill(s.id, now).isNotEmpty),
        pets: ref.read(petsProvider).value ?? const [],
        fills: ref.read(stationFeedingsProvider).value ?? const [],
        stations: stations,
        waterHours: ref.read(waterHoursProvider),
      ),
      choreAlerts(
        ref.read(choreBookProvider),
        me: ref.read(currentMemberIdProvider),
        members: ref.read(membersProvider).value ?? const [],
        pets: ref.read(petsProvider).value ?? const [],
        stations: stations,
        now: now,
        points: ref.read(chorePointsProvider),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep phone reminders in step with the household's calendar.
    ref.listen(remindersProvider, (_, next) {
      _reschedule();
      _handlePending();
    });
    ref.listen(petsProvider, (_, _) => _reschedule());
    ref.listen(currentMemberIdProvider, (_, _) => _reschedule());
    // Feedings logged the old way (by the original app) are turned into bowl records.
    void convert() {
      if (ref.read(mealsProvider).hasValue && ref.read(stationFeedingsProvider).hasValue && ref.read(stationVisitsProvider).hasValue) {
        ref.read(storeProvider).convertOldMeals();
      }
    }
    ref.listen(mealsProvider, (_, _) => convert());
    ref.listen(stationVisitsProvider, (_, _) => convert());
    ref.listen(stationsProvider, (_, _) => _reschedule());
    ref.listen(stationFeedingsProvider, (_, _) {
      _reschedule();
      convert();
    });
    ref.listen(pickupSettingsProvider, (_, _) => _reschedule());
    ref.listen(waterHoursProvider, (_, _) => _reschedule());
    ref.listen(choreBookProvider, (_, _) => _reschedule());
    ref.listen(chorePointsProvider, (_, _) => _reschedule());
    ref.listen(membersProvider, (_, _) => _reschedule());
    // Keep the same page open when the Chores tab appears or goes away.
    ref.listen(choresOnProvider, (before, on) {
      if (before == on || tab == 0) return;
      setState(() => tab = on ? tab + 1 : (tab == 1 ? 0 : tab - 1));
    });

    final reminders = ref.list(remindersProvider);
    final badge = calendarBadgeColor(reminders);
    final household = ref.watch(householdProvider);
    if (household.hasError) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(friendlyError(household.error!), textAlign: TextAlign.center),
                TextButton(onPressed: () => ref.read(householdIdProvider.notifier).set(null), child: const Text('Choose a household')),
              ],
            ),
          ),
        ),
      );
    }
    // Chores gets its own tab once someone is moved into Settings → Chores.
    final chores = ref.watch(choresOnProvider);
    // Basic mode is the big, bright, simple look; Advanced keeps the regular screens.
    if (!ref.watch(advancedModeProvider)) return const KidHome();
    final pages = [
      HomeScreen(onOpenSettings: () => setState(() => tab = chores ? 3 : 2)),
      if (chores) const ChoresScreen(),
      const CalendarScreen(),
      const SettingsScreen(),
    ];
    if (tab >= pages.length) tab = pages.length - 1;
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(index: tab, children: pages),
          ),
          if (tab == 0) const SafeArea(top: false, child: WhoAreYouCard()),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.pets), label: 'Pets'),
          if (chores)
            NavigationDestination(
              icon: Badge(isLabelVisible: ref.watch(myOpenChoresProvider) > 0, label: Text('${ref.watch(myOpenChoresProvider)}'), child: const Icon(Icons.checklist)),
              label: 'Chores',
            ),
          NavigationDestination(
            icon: Badge(isLabelVisible: badge != null, backgroundColor: badge, smallSize: 9, child: const Icon(Icons.calendar_month)),
            label: 'Calendar',
          ),
          const NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
