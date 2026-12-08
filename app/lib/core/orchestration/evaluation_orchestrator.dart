import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:rule_engine/rule_engine.dart';

import '../../features/weather/weather_sync_coordinator.dart';
import '../database/app_database.dart';
import '../notifications/notification_reconciler.dart';
import '../settings/app_preferences.dart';

const String kPrefsSettingKey = 'app_preferences';

final class OrchestrationRunReport {
  const OrchestrationRunReport({
    required this.evaluatedTasks,
    required this.dueNowCount,
    required this.scheduledCount,
    required this.weatherSynced,
    required this.ranAtUtc,
  });

  final int evaluatedTasks;
  final int dueNowCount;
  final int scheduledCount;
  final bool weatherSynced;
  final DateTime ranAtUtc;
}

/// Coordinates weather freshness sync, deterministic RuleEvaluator runs over
/// active tasks, evaluation-state persistence, and OS notification diffing.
final class EvaluationOrchestrator {
  EvaluationOrchestrator({
    required this._db,
    required this._evaluator,
    required this._reconciler,
    this._weatherSync,
    Clock? clock,
    this.isIos = false,
  }) : _clock = clock ?? const SystemClock();

  final AppDatabase _db;
  final RuleEvaluator _evaluator;
  final NotificationReconciler _reconciler;
  final WeatherSyncCoordinator? _weatherSync;
  final Clock _clock;
  final bool isIos;

  Future<OrchestrationRunReport> evaluateAndReconcile({
    bool syncWeatherIfNeeded = true,
    bool forceWeatherSync = false,
    bool emitImmediateAlerts = true,
    String? currentDeviceTimezone,
  }) async {
    final nowUtc = _clock.nowUtc();
    final prefsRaw = await _db.getSetting(kPrefsSettingKey);
    var prefs = AppPreferences.fromJsonString(prefsRaw);
    if (currentDeviceTimezone != null &&
        currentDeviceTimezone.isNotEmpty &&
        currentDeviceTimezone != prefs.lastKnownTimezone) {
      prefs = prefs.copyWith(lastKnownTimezone: currentDeviceTimezone);
      await _db.setSetting(
        kPrefsSettingKey,
        prefs.toJsonString(),
        nowUtc.millisecondsSinceEpoch,
      );
    }

    final bundles = await _db.loadActiveTaskBundles();
    final weatherLocations = await _db.loadWeatherLocations();
    final defaultLocation = weatherLocations.isEmpty
        ? null
        : weatherLocations.firstWhere(
            (l) => l.isDefault,
            orElse: () => weatherLocations.first,
          );

    // Only hit network if active non-paused tasks need weather data.
    var weatherSynced = false;
    final neededLocationIds = <String>{};
    for (final b in bundles) {
      if (!b.task.isPaused && b.parsedRule.requiresWeather) {
        final locId = b.task.weatherLocationId ?? defaultLocation?.id;
        if (locId != null) neededLocationIds.add(locId);
      }
    }

    if (_weatherSync != null &&
        (forceWeatherSync ||
            (syncWeatherIfNeeded && neededLocationIds.isNotEmpty))) {
      final summary = await _weatherSync.syncLocations(
        forceRefresh: forceWeatherSync,
        limitToLocationIds:
            forceWeatherSync ? null : neededLocationIds,
      );
      weatherSynced = summary.syncedCount > 0;
    }

    final weatherByLocId = <String, WeatherWindow>{};
    for (final loc in weatherLocations) {
      if (neededLocationIds.contains(loc.id) || bundles.isNotEmpty) {
        weatherByLocId[loc.id] = await _db.loadWeatherWindow(loc);
      }
    }

    final geofenceRows = await _db.loadGeofenceZones();
    final geofenceSnapshot = GeofenceStateSnapshot({
      for (final g in geofenceRows)
        g.id: GeofenceZoneState(
          zoneId: g.id,
          zoneName: g.name,
          isInside: g.lastEventType == 'ENTER' || g.lastEventType == 'DWELL',
          enteredAtUtc: g.enteredAtUtc == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  g.enteredAtUtc!,
                  isUtc: true,
                ),
          lastEventType: switch (g.lastEventType) {
            'ENTER' => GeofenceEventType.enter,
            'DWELL' => GeofenceEventType.dwell,
            'EXIT' => GeofenceEventType.exit,
            _ => GeofenceEventType.none,
          },
          lastEventAtUtc: g.lastEventAtUtc == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  g.lastEventAtUtc!,
                  isUtc: true,
                ),
          dwellReachedAtUtc: g.lastEventType == 'DWELL' && g.lastEventAtUtc != null
              ? DateTime.fromMillisecondsSinceEpoch(
                  g.lastEventAtUtc!,
                  isUtc: true,
                )
              : null,
        ),
    });

    final desiredNotifications = <DesiredNotification>[];
    var dueCount = 0;

    for (final b in bundles) {
      final locId = b.task.weatherLocationId ?? defaultLocation?.id;
      final loc = locId == null
          ? null
          : weatherLocations.where((l) => l.id == locId).firstOrNull;
      final weatherWindow = locId == null
          ? const WeatherWindow.empty()
          : (weatherByLocId[locId] ?? const WeatherWindow.empty());

      final tzName = loc?.ianaTimezone ??
          (prefs.lastKnownTimezone.isNotEmpty
              ? prefs.lastKnownTimezone
              : 'UTC');
      final hemisphere = loc?.hemisphere == 'SOUTH'
          ? Hemisphere.south
          : Hemisphere.north;

      final prior = b.evaluationState;
      final input = TaskEvaluationInput(
        taskId: b.task.id,
        title: b.task.title,
        createdAtUtc: DateTime.fromMillisecondsSinceEpoch(
          b.task.createdAtUtc,
          isUtc: true,
        ),
        rule: b.parsedRule,
        ianaTimezone: tzName,
        hemisphere: hemisphere,
        notifyHour: b.task.notifyHour,
        notifyMinute: b.task.notifyMinute,
        cooldownHours: b.task.cooldownHours,
        isPaused: b.task.isPaused,
        snoozedUntilUtc: b.task.snoozedUntilUtc == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                b.task.snoozedUntilUtc!,
                isUtc: true,
              ),
        completions: [
          for (final c in b.completions)
            CompletionRecord(
              id: c.id,
              actionType: switch (c.actionType) {
                'SKIPPED' => CompletionActionType.skipped,
                'SNOOZED' => CompletionActionType.snoozed,
                _ => CompletionActionType.completed,
              },
              occurredAtUtc: DateTime.fromMillisecondsSinceEpoch(
                c.occurredAtUtc,
                isUtc: true,
              ),
              localDate: CalendarDate.parse(c.localDate),
              isVoided: c.voidedAtUtc != null,
            ),
        ],
        priorState: RuleEvaluationStateSnapshot(
          isConditionLatched: prior?.isConditionLatched ?? false,
          latchedAtUtc: prior?.latchedAtUtc == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  prior!.latchedAtUtc!,
                  isUtc: true,
                ),
          lastNotifiedAtUtc: prior?.lastNotifiedAtUtc == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(
                  prior!.lastNotifiedAtUtc!,
                  isUtc: true,
                ),
        ),
        weather: weatherWindow,
        geofences: geofenceSnapshot,
        quietHours: prefs.toQuietHoursConfig(),
      );

      final result = _evaluator.evaluate(input);
      if (result.status == RuleStatus.dueNow) {
        dueCount++;
      }

      await _db.upsertEvaluationState(
        RuleEvaluationStatesCompanion.insert(
          taskId: b.task.id,
          lastEvaluatedAtUtc: nowUtc.millisecondsSinceEpoch,
          status: result.status.name,
          nextProjectedTriggerUtc: Value(
            result.nextTriggerUtc?.millisecondsSinceEpoch,
          ),
          isConditionLatched: Value(result.nextLatchState.isConditionLatched),
          latchedAtUtc: Value(
            result.nextLatchState.latchedAtUtc?.millisecondsSinceEpoch,
          ),
          lastNotifiedAtUtc: Value(
            result.nextLatchState.lastNotifiedAtUtc?.millisecondsSinceEpoch,
          ),
          explanationText: result.explanationText,
          diagnosticsJson: jsonEncode([
            for (final d in result.clauseDiagnostics)
              {
                'clauseType': d.clauseType,
                'label': d.label,
                'outcome': d.outcome.name,
                'summary': d.summary,
                'observedText': d.observedText,
                'targetText': d.targetText,
              },
          ]),
        ),
      );

      if (emitImmediateAlerts && result.shouldNotifyNow) {
        desiredNotifications.add(
          DesiredNotification(
            taskId: b.task.id,
            title: b.task.title,
            body: result.explanationText,
            scheduledForUtc: nowUtc,
            triggerReason: result.explanationText,
            isImmediate: true,
          ),
        );
      }

      for (final p in result.projectedTriggers) {
        if (p.triggerAtUtc.isAfter(nowUtc)) {
          desiredNotifications.add(
            DesiredNotification(
              taskId: b.task.id,
              title: b.task.title,
              body: p.reason,
              scheduledForUtc: p.triggerAtUtc,
              triggerReason: p.reason,
              isImmediate: false,
            ),
          );
        }
      }
    }

    final scheduledCount = await _reconciler.reconcile(
      desired: desiredNotifications,
      nowUtc: nowUtc,
      isIos: isIos,
      useExactAlarms: prefs.exactAlarmsEnabled,
      groupSameMinute: prefs.groupNotifications,
    );

    return OrchestrationRunReport(
      evaluatedTasks: bundles.length,
      dueNowCount: dueCount,
      scheduledCount: scheduledCount,
      weatherSynced: weatherSynced,
      ranAtUtc: nowUtc,
    );
  }
}
