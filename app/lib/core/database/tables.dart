import 'package:drift/drift.dart';

/// Weather forecast regions with privacy-rounded coordinates (`roundedLat`,
/// `roundedLon`) and hemisphere metadata for seasonal rule gating.
class WeatherLocations extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();
  RealColumn get roundedLat => real()();
  RealColumn get roundedLon => real()();
  TextColumn get ianaTimezone => text().withDefault(const Constant('UTC'))();
  TextColumn get hemisphere => text().withDefault(const Constant('NORTH'))();
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();
  IntColumn get createdAtUtc => integer()();
  IntColumn get updatedAtUtc => integer()();
  IntColumn get deletedAtUtc => integer().nullable()();
  IntColumn get syncVersion => integer().withDefault(const Constant(1))();
  BoolColumn get dirtyFlag => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Hardware-monitored geofence pins (shops, home, work, errands).
class GeofenceZones extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get zoneType => text().withDefault(const Constant('SHOP'))();
  RealColumn get latitude => real()();
  RealColumn get longitude => real()();
  IntColumn get radiusMeters => integer().withDefault(const Constant(200))();
  IntColumn get dwellSeconds => integer().withDefault(const Constant(60))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get lastEventType =>
      text().withDefault(const Constant('NONE'))();
  IntColumn get lastEventAtUtc => integer().nullable()();
  IntColumn get enteredAtUtc => integer().nullable()();
  IntColumn get createdAtUtc => integer()();
  IntColumn get updatedAtUtc => integer()();
  IntColumn get deletedAtUtc => integer().nullable()();
  IntColumn get syncVersion => integer().withDefault(const Constant(1))();
  BoolColumn get dirtyFlag => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Device-local immutable geofence transition history.
class GeofenceEvents extends Table {
  TextColumn get id => text()();
  TextColumn get zoneId =>
      text().references(GeofenceZones, #id, onDelete: KeyAction.cascade)();
  TextColumn get eventType => text()();
  IntColumn get occurredAtUtc => integer()();
  RealColumn get accuracyMeters => real().nullable()();
  TextColumn get source => text().withDefault(const Constant('OS_GEOFENCE'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Core reminder tasks with sync-ready UUID keys and soft-delete tombstones.
class Tasks extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get category => text().withDefault(const Constant('GENERAL'))();
  TextColumn get weatherLocationId => text()
      .nullable()
      .references(WeatherLocations, #id, onDelete: KeyAction.setNull)();
  TextColumn get geofenceZoneId => text()
      .nullable()
      .references(GeofenceZones, #id, onDelete: KeyAction.setNull)();
  BoolColumn get isPaused => boolean().withDefault(const Constant(false))();
  BoolColumn get isArchived => boolean().withDefault(const Constant(false))();
  IntColumn get notifyHour => integer().withDefault(const Constant(8))();
  IntColumn get notifyMinute => integer().withDefault(const Constant(0))();
  IntColumn get cooldownHours => integer().withDefault(const Constant(24))();
  IntColumn get snoozedUntilUtc => integer().nullable()();
  IntColumn get createdAtUtc => integer()();
  IntColumn get updatedAtUtc => integer()();
  IntColumn get deletedAtUtc => integer().nullable()();
  IntColumn get syncVersion => integer().withDefault(const Constant(1))();
  BoolColumn get dirtyFlag => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Versioned TriggerRule AST JSON associated 1:1 with each task.
@DataClassName('StoredTriggerRule')
class TriggerRules extends Table {
  TextColumn get id => text()();
  TextColumn get taskId =>
      text().references(Tasks, #id, onDelete: KeyAction.cascade)();
  IntColumn get schemaVersion => integer().withDefault(const Constant(1))();
  TextColumn get rootRuleType => text()();
  TextColumn get ruleJson => text()();
  TextColumn get summaryText => text()();
  IntColumn get updatedAtUtc => integer()();
  IntColumn get deletedAtUtc => integer().nullable()();
  IntColumn get syncVersion => integer().withDefault(const Constant(1))();
  BoolColumn get dirtyFlag => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Append-only audit log of user completion, skip, and snooze events.
class CompletionLogs extends Table {
  TextColumn get id => text()();
  TextColumn get taskId =>
      text().references(Tasks, #id, onDelete: KeyAction.cascade)();
  TextColumn get actionType => text()();
  IntColumn get occurredAtUtc => integer()();
  TextColumn get localDate => text()();
  TextColumn get ianaTimezone => text()();
  TextColumn get notes => text().nullable()();
  TextColumn get evalSnapshotJson => text().nullable()();
  IntColumn get voidedAtUtc => integer().nullable()();
  IntColumn get updatedAtUtc => integer()();
  IntColumn get syncVersion => integer().withDefault(const Constant(1))();
  BoolColumn get dirtyFlag => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Device-local sync metadata per weather fetch attempt.
class WeatherSnapshots extends Table {
  TextColumn get id => text()();
  TextColumn get locationId => text()
      .references(WeatherLocations, #id, onDelete: KeyAction.cascade)();
  TextColumn get provider => text()();
  IntColumn get fetchedAtUtc => integer()();
  TextColumn get ianaTimezone => text()();
  TextColumn get horizonStartDate => text()();
  TextColumn get horizonEndDate => text()();
  TextColumn get status => text()();
  TextColumn get errorMessage => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Normalized daily weather cache (SI units: °C, mm, km/h, %).
class WeatherDailyRecords extends Table {
  TextColumn get locationId => text()
      .references(WeatherLocations, #id, onDelete: KeyAction.cascade)();
  TextColumn get localDate => text()();
  BoolColumn get isForecast => boolean()();
  RealColumn get tempMinC => real()();
  RealColumn get tempMaxC => real()();
  RealColumn get tempAvgC => real()();
  RealColumn get precipSumMm => real()();
  IntColumn get precipProbMaxPct => integer()();
  RealColumn get windSpeedMaxKmh => real()();
  RealColumn get windGustMaxKmh => real()();
  IntColumn get humidityMinPct => integer()();
  IntColumn get humidityMaxPct => integer()();
  IntColumn get updatedAtUtc => integer()();

  @override
  Set<Column<Object>> get primaryKey => {locationId, localDate};
}

/// Normalized hourly weather cache for overnight frost & short-window alerts.
class WeatherHourlyRecords extends Table {
  TextColumn get locationId => text()
      .references(WeatherLocations, #id, onDelete: KeyAction.cascade)();
  IntColumn get timestampUtc => integer()();
  TextColumn get localDate => text()();
  IntColumn get localHour => integer()();
  BoolColumn get isForecast => boolean()();
  RealColumn get tempC => real()();
  RealColumn get precipMm => real()();
  IntColumn get precipProbPct => integer()();
  RealColumn get windSpeedKmh => real()();
  RealColumn get windGustKmh => real()();
  IntColumn get humidityPct => integer()();
  IntColumn get updatedAtUtc => integer()();

  @override
  Set<Column<Object>> get primaryKey => {locationId, timestampUtc};
}

/// Persisted hysteresis latch, cooldown, and last evaluation diagnostics.
class RuleEvaluationStates extends Table {
  TextColumn get taskId =>
      text().references(Tasks, #id, onDelete: KeyAction.cascade)();
  IntColumn get lastEvaluatedAtUtc => integer()();
  TextColumn get status => text()();
  IntColumn get nextProjectedTriggerUtc => integer().nullable()();
  BoolColumn get isConditionLatched =>
      boolean().withDefault(const Constant(false))();
  IntColumn get latchedAtUtc => integer().nullable()();
  IntColumn get lastNotifiedAtUtc => integer().nullable()();
  TextColumn get explanationText => text()();
  TextColumn get diagnosticsJson => text()();

  @override
  Set<Column<Object>> get primaryKey => {taskId};
}

/// Local projection of currently scheduled OS notifications for idempotent diffing.
class ScheduledNotifications extends Table {
  IntColumn get osNotificationId => integer()();
  TextColumn get taskId =>
      text().references(Tasks, #id, onDelete: KeyAction.cascade)();
  IntColumn get scheduledForUtc => integer()();
  TextColumn get triggerReason => text()();
  TextColumn get payloadHash => text()();
  IntColumn get createdAtUtc => integer()();

  @override
  Set<Column<Object>> get primaryKey => {osNotificationId};
}

/// Key-value preferences (units, quiet hours, default alarm time, worker health).
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get valueJson => text()();
  IntColumn get updatedAtUtc => integer()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Optional Google Account sync status (Phase 5 ready; starts LOCAL_ONLY).
class SyncAccountStates extends Table {
  TextColumn get id => text()();
  TextColumn get googleUid => text().nullable()();
  TextColumn get email => text().nullable()();
  TextColumn get displayName => text().nullable()();
  IntColumn get lastSuccessfulSyncUtc => integer().nullable()();
  TextColumn get lastServerCursor => text().nullable()();
  TextColumn get syncStatus =>
      text().withDefault(const Constant('LOCAL_ONLY'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
