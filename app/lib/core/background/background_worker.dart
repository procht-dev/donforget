import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:rule_engine/rule_engine.dart';
import 'package:workmanager/workmanager.dart';

import '../../features/completions/completion_tracker.dart';
import '../../features/weather/weather_provider.dart';
import '../../features/weather/weather_sync_coordinator.dart';
import '../database/app_database.dart';
import '../notifications/flutter_notification_gateway.dart';
import '../notifications/notification_reconciler.dart';
import '../orchestration/evaluation_orchestrator.dart';
import '../settings/app_preferences.dart';
import '../time/iana_timezone_converter.dart';

const String kPeriodicEvaluationTaskId = 'donforget_periodic_eval';
const String kPeriodicEvaluationTaskName = 'donforgetPeriodicEvaluation';
const String kIosBgRefreshIdentifier = 'com.donforget.donforget.weatherEval';

@pragma('vm:entry-point')
void donforgetBackgroundDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    final db = AppDatabase.defaults();
    try {
      final localTz = await IanaTimeZoneConverter.ensureInitialized();
      final tzConverter = IanaTimeZoneConverter();
      final gateway = FlutterNotificationGateway();
      await gateway.initialize();
      final reconciler = NotificationReconciler(db: db, gateway: gateway);
      final sync = WeatherSyncCoordinator(
        db: db,
        provider: OpenMeteoWeatherProvider(),
      );
      final orchestrator = EvaluationOrchestrator(
        db: db,
        evaluator: RuleEvaluator(timeZoneConverter: tzConverter),
        reconciler: reconciler,
        weatherSync: sync,
        isIos: Platform.isIOS,
      );

      final report = await orchestrator
          .evaluateAndReconcile(
            syncWeatherIfNeeded: true,
            emitImmediateAlerts: true,
            currentDeviceTimezone: localTz,
          )
          .timeout(const Duration(seconds: 20));

      final prefsRaw = await db.getSetting(kPrefsSettingKey);
      final updatedPrefs = AppPreferences.fromJsonString(prefsRaw).copyWith(
        lastBackgroundRunUtcMs: report.ranAtUtc.millisecondsSinceEpoch,
        lastBackgroundResult:
            'OK (${report.evaluatedTasks} tasks, ${report.dueNowCount} due)',
      );
      await db.setSetting(
        kPrefsSettingKey,
        updatedPrefs.toJsonString(),
        report.ranAtUtc.millisecondsSinceEpoch,
      );

      if (Platform.isIOS) {
        await Workmanager().registerOneOffTask(
          kIosBgRefreshIdentifier,
          kIosBgRefreshIdentifier,
          initialDelay: const Duration(hours: 6),
          constraints: Constraints(networkType: NetworkType.connected),
        );
      }
      return true;
    } catch (e) {
      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final prefsRaw = await db.getSetting(kPrefsSettingKey);
      final updatedPrefs = AppPreferences.fromJsonString(prefsRaw).copyWith(
        lastBackgroundRunUtcMs: nowMs,
        lastBackgroundResult: 'ERROR: $e',
      );
      await db.setSetting(kPrefsSettingKey, updatedPrefs.toJsonString(), nowMs);
      return false;
    } finally {
      await db.close();
    }
  });
}

@pragma('vm:entry-point')
void donforgetNotificationBackgroundHandler(NotificationResponse response) async {
  WidgetsFlutterBinding.ensureInitialized();
  final payloadRaw = response.payload;
  if (payloadRaw == null || payloadRaw.isEmpty) return;

  final db = AppDatabase.defaults();
  try {
    final map = jsonDecode(payloadRaw) as Map<String, dynamic>;
    final taskId = map['taskId'] as String?;
    if (taskId == null) return;

    await IanaTimeZoneConverter.ensureInitialized();
    final tzConverter = IanaTimeZoneConverter();
    final gateway = FlutterNotificationGateway();
    final reconciler = NotificationReconciler(db: db, gateway: gateway);
    final orchestrator = EvaluationOrchestrator(
      db: db,
      evaluator: RuleEvaluator(timeZoneConverter: tzConverter),
      reconciler: reconciler,
      isIos: Platform.isIOS,
    );
    final tracker = CompletionTracker(
      db: db,
      orchestrator: orchestrator,
      timeZoneConverter: tzConverter,
    );

    if (response.actionId == kActionMarkDone) {
      await tracker.markDone(taskId);
    } else if (response.actionId == kActionSnooze1Day) {
      await tracker.snooze(taskId, const Duration(days: 1));
    }
  } finally {
    await db.close();
  }
}

abstract final class BackgroundScheduler {
  static Future<void> initializeAndRegister() async {
    await Workmanager().initialize(
      donforgetBackgroundDispatcher,
    );
    if (Platform.isAndroid) {
      await Workmanager().registerPeriodicTask(
        kPeriodicEvaluationTaskId,
        kPeriodicEvaluationTaskName,
        frequency: const Duration(hours: 6),
        constraints: Constraints(
          networkType: NetworkType.connected,
          requiresBatteryNotLow: true,
        ),
        existingWorkPolicy: ExistingWorkPolicy.keep,
      );
    } else if (Platform.isIOS) {
      await Workmanager().registerOneOffTask(
        kIosBgRefreshIdentifier,
        kIosBgRefreshIdentifier,
        initialDelay: const Duration(hours: 6),
        constraints: Constraints(networkType: NetworkType.connected),
      );
    }
  }
}
