import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../time/iana_timezone_converter.dart';
import 'notification_reconciler.dart';

const String kChannelDueId = 'donforget_due_reminders';
const String kChannelDueName = 'Condition & Interval Reminders';
const String kChannelSystemId = 'donforget_system_health';
const String kChannelSystemName = 'Weather & System Status';

const String kActionMarkDone = 'ACTION_MARK_DONE';
const String kActionSnooze1Day = 'ACTION_SNOOZE_1D';
const String kDarwinCategoryTask = 'donforget_task_actions';

final class NotificationPermissionStatus {
  const NotificationPermissionStatus({
    required this.notificationsAllowed,
    required this.exactAlarmsAllowed,
  });

  final bool notificationsAllowed;
  final bool exactAlarmsAllowed;
}

/// Production [NotificationGateway] backed by `flutter_local_notifications`.
final class FlutterNotificationGateway implements NotificationGateway {
  FlutterNotificationGateway([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;

  Future<void> initialize({
    DidReceiveNotificationResponseCallback? onForegroundResponse,
    DidReceiveBackgroundNotificationResponseCallback? onBackgroundResponse,
  }) async {
    if (_initialized) return;
    IanaTimeZoneConverter.initializeSync();

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');

    final darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          kDarwinCategoryTask,
          actions: [
            DarwinNotificationAction.plain(kActionMarkDone, 'Mark Done'),
            DarwinNotificationAction.plain(kActionSnooze1Day, 'Snooze 1d'),
          ],
        ),
      ],
    );

    final settings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
      macOS: darwinSettings,
    );

    await _plugin.initialize(
      settings,
      onDidReceiveNotificationResponse: onForegroundResponse,
      onDidReceiveBackgroundNotificationResponse: onBackgroundResponse,
    );

    if (!kIsWeb && Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          kChannelDueId,
          kChannelDueName,
          description: 'Triggered reminders from conditions and intervals',
          importance: Importance.high,
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          kChannelSystemId,
          kChannelSystemName,
          description: 'Offline weather staleness and diagnostics',
          importance: Importance.low,
        ),
      );
    }

    _initialized = true;
  }

  Future<bool> requestNotificationPermissions() async {
    if (kIsWeb) return false;
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return (await android?.requestNotificationsPermission()) ?? false;
    }
    if (Platform.isIOS) {
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      return (await ios?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          )) ??
          false;
    }
    return false;
  }

  Future<bool> requestExactAlarmPermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return (await android?.requestExactAlarmsPermission()) ?? false;
  }

  Future<NotificationPermissionStatus> checkPermissions() async {
    if (kIsWeb) {
      return const NotificationPermissionStatus(
        notificationsAllowed: false,
        exactAlarmsAllowed: false,
      );
    }
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final notifOk = (await android?.areNotificationsEnabled()) ?? true;
      final exactOk = (await android?.canScheduleExactNotifications()) ?? false;
      return NotificationPermissionStatus(
        notificationsAllowed: notifOk,
        exactAlarmsAllowed: exactOk,
      );
    }
    if (Platform.isIOS) {
      final ios = _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();
      final perms = await ios?.checkPermissions();
      return NotificationPermissionStatus(
        notificationsAllowed: perms?.isEnabled ?? true,
        exactAlarmsAllowed: true,
      );
    }
    return const NotificationPermissionStatus(
      notificationsAllowed: true,
      exactAlarmsAllowed: true,
    );
  }

  NotificationDetails _details({String? groupKey}) {
    final android = AndroidNotificationDetails(
      kChannelDueId,
      kChannelDueName,
      channelDescription: 'Triggered condition and interval reminders',
      importance: Importance.high,
      priority: Priority.high,
      groupKey: groupKey,
      actions: const [
        AndroidNotificationAction(
          kActionMarkDone,
          'Mark Done',
          showsUserInterface: false,
        ),
        AndroidNotificationAction(
          kActionSnooze1Day,
          'Snooze 1d',
          showsUserInterface: false,
        ),
      ],
    );
    const darwin = DarwinNotificationDetails(
      categoryIdentifier: kDarwinCategoryTask,
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );
    return NotificationDetails(android: android, iOS: darwin, macOS: darwin);
  }

  @override
  Future<void> showImmediate({
    required int id,
    required String title,
    required String body,
    required String taskId,
    String? groupKey,
  }) async {
    await initialize();
    await _plugin.show(
      id,
      title,
      body,
      _details(groupKey: groupKey),
      payload: jsonEncode({'taskId': taskId}),
    );
  }

  @override
  Future<void> scheduleZoned({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledForUtc,
    required String taskId,
    required bool useExactAlarms,
    String? groupKey,
  }) async {
    await initialize();
    final targetTz = tz.TZDateTime.from(scheduledForUtc.toUtc(), tz.UTC);
    final mode = useExactAlarms
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    await _plugin.zonedSchedule(
      id,
      title,
      body,
      targetTz,
      _details(groupKey: groupKey),
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: mode,
      payload: jsonEncode({'taskId': taskId}),
    );
  }

  @override
  Future<void> cancel(int id) async {
    await initialize();
    await _plugin.cancel(id);
  }

  @override
  Future<void> cancelAll() async {
    await initialize();
    await _plugin.cancelAll();
  }
}
