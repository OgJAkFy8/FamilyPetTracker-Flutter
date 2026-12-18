// Phone reminders for meds, appointments and feeding. Each phone schedules the coming
// occurrences of every reminder that is for its person (or for everyone).

import 'dart:async';
import 'dart:io';

import 'package:app_settings/app_settings.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'data/care_alerts.dart';
import 'data/models.dart';
import 'data/reminder_logic.dart';

/// A tap on a reminder or its Done button.
class ReminderTap {
  final String reminderId;
  final int at;
  final bool done;
  ReminderTap(this.reminderId, this.at, this.done);
}

class Notifications {
  Notifications._();
  static final instance = Notifications._();

  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<ReminderTap>.broadcast();
  Stream<ReminderTap> get taps => _taps.stream;
  ReminderTap? launchTap;
  bool _ready = false;
  String _lastKey = '';

  static const _channelId = 'reminders';
  static const _category = 'reminder';
  static const _doneAction = 'done';

  // iPhones keep at most 64 waiting notifications per app.
  static const _maxScheduled = 60;
  static const _daysAhead = 14;

  Future<void> init() async {
    if (_ready || !(Platform.isAndroid || Platform.isIOS)) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Fall back to UTC math; times are still built from local DateTimes.
    }
    await _plugin.initialize(
      settings: InitializationSettings(
        android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
          notificationCategories: [
            DarwinNotificationCategory(
              _category,
              actions: [
                DarwinNotificationAction.plain(_doneAction, 'Done', options: {DarwinNotificationActionOption.foreground}),
              ],
            ),
          ],
        ),
      ),
      onDidReceiveNotificationResponse: (r) {
        final tap = _parse(r.payload, r.actionId);
        if (tap != null) _taps.add(tap);
      },
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      final r = launch!.notificationResponse;
      launchTap = _parse(r?.payload, r?.actionId);
    }
    _ready = true;
  }

  ReminderTap? _parse(String? payload, String? actionId) {
    final parts = payload?.split('|');
    if (parts == null || parts.length != 2) return null;
    return ReminderTap(parts[0], int.tryParse(parts[1]) ?? 0, actionId == _doneAction);
  }

  Future<bool> permissionGranted() async {
    if (Platform.isAndroid) {
      return await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.areNotificationsEnabled() ?? false;
    }
    if (Platform.isIOS) {
      final p = await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.checkPermissions();
      return p?.isEnabled ?? false;
    }
    return false;
  }

  /// Asks for notifications. A phone only shows that question once or twice; after
  /// that (or if they were turned off in the phone's settings) this opens the app's
  /// notification settings instead, so the person can switch them on there.
  Future<bool> requestPermissionOrOpenSettings() async {
    if (await requestPermission() || await permissionGranted()) return true;
    await AppSettings.openAppSettings(type: AppSettingsType.notification);
    return false;
  }

  Future<bool> requestPermission() async {
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final ok = await android?.requestNotificationsPermission() ?? false;
      if (ok && !(await android?.canScheduleExactNotifications() ?? true)) {
        await android?.requestExactAlarmsPermission();
      }
      return ok;
    }
    if (Platform.isIOS) {
      return await _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()?.requestPermissions(
            alert: true,
            sound: true,
            badge: true,
          ) ??
          false;
    }
    return false;
  }

  /// Replaces every scheduled reminder with the coming occurrences of [reminders].
  /// [alerts] (evening pick-up, old dry bowls) ring on every phone.
  /// [chores] are this phone's person's chores.
  Future<void> reschedule(List<Reminder> reminders, List<Pet> pets, String? me, [List<CareAlert> alerts = const [], List<CareAlert> chores = const []]) async {
    if (!_ready) return;
    final now = nowMs();
    final until = now + _daysAhead * 24 * 3600 * 1000;
    final names = {for (final p in pets) p.id: p.name};
    final upcoming = <(int, Reminder)>[];
    for (final r in reminders) {
      // A reminder assigned to other people only rings on their phones.
      if (!r.active || !r.ringsFor(me)) continue;
      for (final at in occurrencesBetween(r, now, until)) {
        if (at > r.doneThrough) upcoming.add((at, r));
      }
    }
    upcoming.sort((a, b) => a.$1.compareTo(b.$1));
    final chosenAlerts = alerts.where((a) => a.at > now).take(20).toList();
    final chosenChores = chores.where((a) => a.at > now).take(20).toList();
    final chosen = upcoming.take(_maxScheduled - chosenAlerts.length - chosenChores.length).toList();

    // Skip the work if nothing changed since last time.
    final key =
        chosen.map((e) => '${e.$2.id}@${e.$1}:${e.$2.title}:${names[e.$2.petId]}:${e.$2.notes}').join(',') +
        chosenAlerts.map((a) => '|${a.at}:${a.title}').join() +
        chosenChores.map((a) => '#${a.at}:${a.title}').join();
    if (key == _lastKey) return;
    _lastKey = key;

    await _plugin.cancelAll();
    var mode = AndroidScheduleMode.inexactAllowWhileIdle;
    if (Platform.isAndroid) {
      final exact = await _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.canScheduleExactNotifications();
      if (exact == true) mode = AndroidScheduleMode.exactAllowWhileIdle;
    }
    for (var i = 0; i < chosen.length; i++) {
      final (at, r) = chosen[i];
      final kind = ReminderKind.from(r.kind);
      final details = [if (names[r.petId] != null) names[r.petId]!, if (r.notes.isNotEmpty) r.notes].join(' · ');
      await _plugin.zonedSchedule(
        id: i,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, at),
        notificationDetails: NotificationDetails(
          android: const AndroidNotificationDetails(
            _channelId,
            'Meds, appointments and feeding',
            channelDescription: 'Reminders you set in the calendar',
            importance: Importance.high,
            priority: Priority.high,
            actions: [AndroidNotificationAction(_doneAction, 'Done', showsUserInterface: true)],
          ),
          iOS: const DarwinNotificationDetails(categoryIdentifier: _category),
        ),
        androidScheduleMode: mode,
        title: '${kind.emoji} ${r.title}',
        body: details.isEmpty ? kind.label : details,
        payload: '${r.id}|$at',
      );
    }
    for (var i = 0; i < chosenAlerts.length; i++) {
      final a = chosenAlerts[i];
      await _plugin.zonedSchedule(
        id: 1000 + i,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, a.at),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'care',
            'Bowls to pick up',
            channelDescription: 'Evening pick-up of outdoor bowls, and dry food that has been down too long',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: mode,
        title: a.title,
        body: a.body,
        payload: 'care|pickup|${a.at}',
      );
    }
    for (var i = 0; i < chosenChores.length; i++) {
      final a = chosenChores[i];
      await _plugin.zonedSchedule(
        id: 2000 + i,
        scheduledDate: tz.TZDateTime.fromMillisecondsSinceEpoch(tz.local, a.at),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'chores',
            'Chores',
            channelDescription: 'Your chores, when they are due and if they are still not done',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        androidScheduleMode: mode,
        title: a.title,
        body: a.body,
        payload: 'care|chores|${a.at}',
      );
    }
  }
}
