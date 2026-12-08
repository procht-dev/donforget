import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:rule_engine/rule_engine.dart';

import 'tables.dart';

part 'app_database.g.dart';

/// Combined persisted view of a task alongside its TriggerRule and cached
/// evaluation state for UI lists and background orchestration.
class TaskBundle {
  const TaskBundle({
    required this.task,
    required this.rule,
    required this.parsedRule,
    this.evaluationState,
    this.completions = const [],
  });

  final Task task;
  final StoredTriggerRule rule;
  final TriggerRule parsedRule;
  final RuleEvaluationState? evaluationState;
  final List<CompletionLog> completions;
}

@DriftDatabase(
  tables: [
    WeatherLocations,
    GeofenceZones,
    GeofenceEvents,
    Tasks,
    TriggerRules,
    CompletionLogs,
    WeatherSnapshots,
    WeatherDailyRecords,
    WeatherHourlyRecords,
    RuleEvaluationStates,
    ScheduledNotifications,
    AppSettings,
    SyncAccountStates,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  AppDatabase.defaults()
      : super(
          driftDatabase(
            name: 'donforget_local',
            native: const DriftNativeOptions(
              shareAcrossIsolates: true,
            ),
          ),
        );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_tasks_active '
            'ON tasks(is_archived, is_paused, deleted_at_utc)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_completion_logs_task_time '
            'ON completion_logs(task_id, occurred_at_utc DESC)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_weather_hourly_loc_date '
            'ON weather_hourly_records(location_id, local_date)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_geofence_events_zone_time '
            'ON geofence_events(zone_id, occurred_at_utc DESC)',
          );
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await customStatement('PRAGMA journal_mode = WAL');
        },
      );

  // ---------------------------------------------------------------------------
  // Tasks & Rules
  // ---------------------------------------------------------------------------

  Stream<List<TaskBundle>> watchActiveTaskBundles() async* {
    yield await loadActiveTaskBundles();
    await for (final _ in tableUpdates(
      TableUpdateQuery.onAllTables([
        tasks,
        triggerRules,
        ruleEvaluationStates,
        completionLogs,
      ]),
    )) {
      yield await loadActiveTaskBundles();
    }
  }

  Future<List<TaskBundle>> loadActiveTaskBundles() async {
    final taskRows = await (select(tasks)
          ..where((t) => t.isArchived.equals(false) & t.deletedAtUtc.isNull()))
        .get();
    if (taskRows.isEmpty) return const [];
    final ids = taskRows.map((t) => t.id).toList();
    final rules = await (select(triggerRules)
          ..where((r) => r.taskId.isIn(ids) & r.deletedAtUtc.isNull()))
        .get();
    final states = await (select(ruleEvaluationStates)
          ..where((s) => s.taskId.isIn(ids)))
        .get();
    final logs = await (select(completionLogs)
          ..where((c) => c.taskId.isIn(ids))
          ..orderBy([(c) => OrderingTerm.desc(c.occurredAtUtc)]))
        .get();

    final ruleByTask = {for (final r in rules) r.taskId: r};
    final stateByTask = {for (final s in states) s.taskId: s};
    final logsByTask = <String, List<CompletionLog>>{};
    for (final log in logs) {
      logsByTask.putIfAbsent(log.taskId, () => []).add(log);
    }

    return [
      for (final t in taskRows)
        if (ruleByTask[t.id] != null)
          TaskBundle(
            task: t,
            rule: ruleByTask[t.id]!,
            parsedRule: TriggerRule.fromJson(
              jsonDecode(ruleByTask[t.id]!.ruleJson) as Map<String, dynamic>,
            ),
            evaluationState: stateByTask[t.id],
            completions: logsByTask[t.id] ?? const [],
          ),
    ];
  }

  Future<TaskBundle?> loadTaskBundle(String taskId) async {
    final task = await (select(tasks)
          ..where((t) => t.id.equals(taskId) & t.deletedAtUtc.isNull()))
        .getSingleOrNull();
    if (task == null) return null;
    final rule = await (select(triggerRules)
          ..where((r) => r.taskId.equals(taskId) & r.deletedAtUtc.isNull()))
        .getSingleOrNull();
    if (rule == null) return null;
    final state = await (select(ruleEvaluationStates)
          ..where((s) => s.taskId.equals(taskId)))
        .getSingleOrNull();
    final logs = await (select(completionLogs)
          ..where((c) => c.taskId.equals(taskId))
          ..orderBy([(c) => OrderingTerm.desc(c.occurredAtUtc)]))
        .get();
    return TaskBundle(
      task: task,
      rule: rule,
      parsedRule: TriggerRule.fromJson(
        jsonDecode(rule.ruleJson) as Map<String, dynamic>,
      ),
      evaluationState: state,
      completions: logs,
    );
  }

  Future<void> upsertTaskWithRule({
    required TasksCompanion taskCompanion,
    required TriggerRulesCompanion ruleCompanion,
  }) async {
    await transaction(() async {
      await into(tasks).insertOnConflictUpdate(taskCompanion);
      await into(triggerRules).insertOnConflictUpdate(ruleCompanion);
    });
  }

  Future<void> softDeleteTask(String taskId, int nowUtcMs) async {
    await transaction(() async {
      await (update(tasks)..where((t) => t.id.equals(taskId))).write(
        TasksCompanion(
          isArchived: const Value(true),
          deletedAtUtc: Value(nowUtcMs),
          updatedAtUtc: Value(nowUtcMs),
          dirtyFlag: const Value(true),
        ),
      );
      await (delete(scheduledNotifications)
            ..where((n) => n.taskId.equals(taskId)))
          .go();
    });
  }

  // ---------------------------------------------------------------------------
  // Completions, Snooze & Evaluation State
  // ---------------------------------------------------------------------------

  Future<void> insertCompletionLog(CompletionLogsCompanion log) =>
      into(completionLogs).insert(log);

  Future<void> voidCompletionLog(String logId, int nowUtcMs) async {
    await (update(completionLogs)..where((c) => c.id.equals(logId))).write(
      CompletionLogsCompanion(
        voidedAtUtc: Value(nowUtcMs),
        updatedAtUtc: Value(nowUtcMs),
        dirtyFlag: const Value(true),
      ),
    );
  }

  Future<void> setTaskSnooze(String taskId, int? snoozedUntilUtc, int nowMs) =>
      (update(tasks)..where((t) => t.id.equals(taskId))).write(
        TasksCompanion(
          snoozedUntilUtc: Value(snoozedUntilUtc),
          updatedAtUtc: Value(nowMs),
          dirtyFlag: const Value(true),
        ),
      );

  Future<void> setTaskPaused(String taskId, bool isPaused, int nowMs) =>
      (update(tasks)..where((t) => t.id.equals(taskId))).write(
        TasksCompanion(
          isPaused: Value(isPaused),
          updatedAtUtc: Value(nowMs),
          dirtyFlag: const Value(true),
        ),
      );

  Future<void> upsertEvaluationState(RuleEvaluationStatesCompanion state) =>
      into(ruleEvaluationStates).insertOnConflictUpdate(state);

  // ---------------------------------------------------------------------------
  // Weather Locations & Cache
  // ---------------------------------------------------------------------------

  Stream<List<WeatherLocation>> watchWeatherLocations() =>
      (select(weatherLocations)..where((w) => w.deletedAtUtc.isNull())).watch();

  Future<List<WeatherLocation>> loadWeatherLocations() =>
      (select(weatherLocations)..where((w) => w.deletedAtUtc.isNull())).get();

  Future<WeatherLocation?> getDefaultWeatherLocation() async {
    final all = await loadWeatherLocations();
    if (all.isEmpty) return null;
    for (final loc in all) {
      if (loc.isDefault) return loc;
    }
    return all.first;
  }

  Future<void> upsertWeatherLocation(WeatherLocationsCompanion loc) async {
    await transaction(() async {
      if (loc.isDefault.present && loc.isDefault.value) {
        await (update(weatherLocations)).write(
          const WeatherLocationsCompanion(isDefault: Value(false)),
        );
      }
      await into(weatherLocations).insertOnConflictUpdate(loc);
    });
  }

  Future<WeatherSnapshot?> getLatestWeatherSnapshot(String locationId) =>
      (select(weatherSnapshots)
            ..where((s) =>
                s.locationId.equals(locationId) & s.status.equals('OK'))
            ..orderBy([(s) => OrderingTerm.desc(s.fetchedAtUtc)])
            ..limit(1))
          .getSingleOrNull();

  Stream<WeatherSnapshot?> watchLatestWeatherSnapshot(String locationId) =>
      (select(weatherSnapshots)
            ..where((s) =>
                s.locationId.equals(locationId) & s.status.equals('OK'))
            ..orderBy([(s) => OrderingTerm.desc(s.fetchedAtUtc)])
            ..limit(1))
          .watchSingleOrNull();

  Future<void> saveWeatherFetch({
    required WeatherSnapshotsCompanion snapshot,
    required List<WeatherDailyRecordsCompanion> dailyRows,
    required List<WeatherHourlyRecordsCompanion> hourlyRows,
    required int hourlyCutoffUtcMs,
    required String dailyCutoffIsoDate,
    required String locationId,
  }) async {
    await transaction(() async {
      await into(weatherSnapshots).insert(snapshot);
      await batch((b) {
        b.insertAllOnConflictUpdate(weatherDailyRecords, dailyRows);
        b.insertAllOnConflictUpdate(weatherHourlyRecords, hourlyRows);
      });
      await (delete(weatherHourlyRecords)
            ..where((h) =>
                h.locationId.equals(locationId) &
                h.timestampUtc.isSmallerThanValue(hourlyCutoffUtcMs)))
          .go();
      await (delete(weatherDailyRecords)
            ..where((d) =>
                d.locationId.equals(locationId) &
                d.localDate.isSmallerThanValue(dailyCutoffIsoDate)))
          .go();
    });
  }

  Future<WeatherWindow> loadWeatherWindow(WeatherLocation loc) async {
    final snapshot = await getLatestWeatherSnapshot(loc.id);
    if (snapshot == null) {
      return WeatherWindow.empty(
        locationId: loc.id,
        ianaTimezone: loc.ianaTimezone,
        hemisphere: loc.hemisphere == 'SOUTH'
            ? Hemisphere.south
            : Hemisphere.north,
      );
    }

    final dailyRows = await (select(weatherDailyRecords)
          ..where((d) => d.locationId.equals(loc.id)))
        .get();
    final hourlyRows = await (select(weatherHourlyRecords)
          ..where((h) => h.locationId.equals(loc.id)))
        .get();

    return WeatherWindow(
      locationId: loc.id,
      ianaTimezone: loc.ianaTimezone,
      hemisphere:
          loc.hemisphere == 'SOUTH' ? Hemisphere.south : Hemisphere.north,
      fetchedAtUtc:
          DateTime.fromMillisecondsSinceEpoch(snapshot.fetchedAtUtc, isUtc: true),
      dailyRecords: [
        for (final d in dailyRows)
          DailyWeatherRecord(
            localDate: CalendarDate.parse(d.localDate),
            isForecast: d.isForecast,
            tempMinC: d.tempMinC,
            tempMaxC: d.tempMaxC,
            tempAvgC: d.tempAvgC,
            precipSumMm: d.precipSumMm,
            precipProbMaxPct: d.precipProbMaxPct,
            windSpeedMaxKmh: d.windSpeedMaxKmh,
            windGustMaxKmh: d.windGustMaxKmh,
            humidityMinPct: d.humidityMinPct,
            humidityMaxPct: d.humidityMaxPct,
          ),
      ],
      hourlyRecords: [
        for (final h in hourlyRows)
          HourlyWeatherRecord(
            timestampUtc: DateTime.fromMillisecondsSinceEpoch(
              h.timestampUtc,
              isUtc: true,
            ),
            localDate: CalendarDate.parse(h.localDate),
            localHour: h.localHour,
            isForecast: h.isForecast,
            tempC: h.tempC,
            precipMm: h.precipMm,
            precipProbPct: h.precipProbPct,
            windSpeedKmh: h.windSpeedKmh,
            windGustKmh: h.windGustKmh,
            humidityPct: h.humidityPct,
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Geofence Zones & Events
  // ---------------------------------------------------------------------------

  Stream<List<GeofenceZone>> watchGeofenceZones() =>
      (select(geofenceZones)..where((g) => g.deletedAtUtc.isNull())).watch();

  Future<List<GeofenceZone>> loadGeofenceZones() =>
      (select(geofenceZones)..where((g) => g.deletedAtUtc.isNull())).get();

  Future<void> upsertGeofenceZone(GeofenceZonesCompanion zone) =>
      into(geofenceZones).insertOnConflictUpdate(zone);

  Future<void> recordGeofenceEvent({
    required GeofenceEventsCompanion event,
    required String zoneId,
    required String eventType,
    required int occurredAtUtcMs,
  }) async {
    await transaction(() async {
      await into(geofenceEvents).insert(event);
      final current = await (select(geofenceZones)
            ..where((z) => z.id.equals(zoneId)))
          .getSingleOrNull();
      final enteredAt = switch (eventType) {
        'ENTER' => occurredAtUtcMs,
        'DWELL' => current?.enteredAtUtc ?? occurredAtUtcMs,
        'EXIT' => null,
        _ => current?.enteredAtUtc,
      };
      await (update(geofenceZones)..where((z) => z.id.equals(zoneId))).write(
        GeofenceZonesCompanion(
          lastEventType: Value(eventType),
          lastEventAtUtc: Value(occurredAtUtcMs),
          enteredAtUtc: Value(enteredAt),
          updatedAtUtc: Value(occurredAtUtcMs),
        ),
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Scheduled Notifications & Settings
  // ---------------------------------------------------------------------------

  Future<List<ScheduledNotification>> loadScheduledNotifications() =>
      select(scheduledNotifications).get();

  Future<void> replaceScheduledNotifications(
    List<ScheduledNotificationsCompanion> rows,
  ) async {
    await transaction(() async {
      await delete(scheduledNotifications).go();
      if (rows.isNotEmpty) {
        await batch((b) {
          b.insertAll(scheduledNotifications, rows);
        });
      }
    });
  }

  Future<String?> getSetting(String key) async {
    final row = await (select(appSettings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    return row?.valueJson;
  }

  Stream<String?> watchSetting(String key) =>
      (select(appSettings)..where((s) => s.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => row?.valueJson);

  Future<void> setSetting(String key, String valueJson, int nowUtcMs) =>
      into(appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          key: key,
          valueJson: valueJson,
          updatedAtUtc: nowUtcMs,
        ),
      );
}
