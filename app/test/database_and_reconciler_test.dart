import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rule_engine/rule_engine.dart';

import 'package:donforget/core/database/app_database.dart';
import 'package:donforget/core/notifications/notification_reconciler.dart';
import 'package:donforget/core/orchestration/evaluation_orchestrator.dart';
import 'package:donforget/features/completions/completion_tracker.dart';
import 'package:donforget/features/weather/weather_provider.dart';
import 'package:donforget/features/weather/weather_sync_coordinator.dart';

class FakeNotificationGateway implements NotificationGateway {
  final Map<int, DateTime> scheduled = {};
  final List<int> shownImmediateIds = [];
  final List<int> cancelledIds = [];

  @override
  Future<void> cancel(int id) async {
    cancelledIds.add(id);
    scheduled.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    scheduled.clear();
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
    scheduled[id] = scheduledForUtc;
  }

  @override
  Future<void> showImmediate({
    required int id,
    required String title,
    required String body,
    required String taskId,
    String? groupKey,
  }) async {
    shownImmediateIds.add(id);
  }
}

class FakeWeatherProvider implements WeatherProvider {
  int fetchCalls = 0;
  bool shouldFail = false;

  @override
  String get attributionText => 'Fake Weather';

  @override
  String get providerId => 'fake_weather';

  @override
  Future<WeatherFetchResult> fetchForecast({
    required double roundedLatitude,
    required double roundedLongitude,
    required String ianaTimezone,
  }) async {
    fetchCalls++;
    if (shouldFail) {
      throw Exception('Simulated offline HTTP failure');
    }
    final now = DateTime.utc(2026, 12, 7, 10, 0);
    return WeatherFetchResult(
      providerName: providerId,
      fetchedAtUtc: now,
      ianaTimezone: ianaTimezone,
      dailyRecords: [
        for (var d = -14; d <= 6; d++)
          DailyWeatherRecord(
            localDate: CalendarDate(2026, 12, 7).addDays(d),
            isForecast: d >= 0,
            tempMinC: 8.0,
            tempMaxC: 16.0,
            tempAvgC: 12.0,
            precipSumMm: 0.0,
            precipProbMaxPct: 10,
            windSpeedMaxKmh: 10,
            windGustMaxKmh: 18,
            humidityMinPct: 45,
            humidityMaxPct: 75,
          ),
      ],
      hourlyRecords: [
        // Include one very old record (>14d ago) to verify pruning!
        HourlyWeatherRecord(
          timestampUtc: now.subtract(const Duration(days: 20)),
          localDate: CalendarDate(2026, 11, 17),
          localHour: 10,
          isForecast: false,
          tempC: 10,
          precipMm: 0,
          precipProbPct: 0,
          windSpeedKmh: 5,
          windGustKmh: 8,
          humidityPct: 50,
        ),
        HourlyWeatherRecord(
          timestampUtc: now.add(const Duration(hours: 2)),
          localDate: CalendarDate(2026, 12, 7),
          localHour: 12,
          isForecast: true,
          tempC: 12,
          precipMm: 0,
          precipProbPct: 0,
          windSpeedKmh: 5,
          windGustKmh: 8,
          humidityPct: 50,
        ),
      ],
    );
  }

  @override
  Future<List<GeocodedPlace>> searchPlaces(String query) async => const [];
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late AppDatabase db;
  late FakeClock clock;
  late FakeNotificationGateway gateway;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    clock = FakeClock(DateTime.utc(2026, 12, 7, 10, 0));
    gateway = FakeNotificationGateway();
  });

  tearDown(() async {
    await db.close();
  });

  test('NotificationReconciler enforces iOS 60-slot sliding window & diffs cancellations', () async {
    final reconciler = NotificationReconciler(db: db, gateway: gateway);
    final nowUtc = clock.nowUtc();

    final desired75 = [
      for (var i = 1; i <= 75; i++)
        DesiredNotification(
          taskId: 'task-$i',
          title: 'Task $i',
          body: 'Due',
          scheduledForUtc: nowUtc.add(Duration(hours: i)),
          triggerReason: 'Reason $i',
        ),
    ];

    // Need matching task rows for foreign key constraints.
    for (var i = 1; i <= 75; i++) {
      await db.into(db.tasks).insert(
            TasksCompanion.insert(
              id: 'task-$i',
              title: 'Task $i',
              createdAtUtc: nowUtc.millisecondsSinceEpoch,
              updatedAtUtc: nowUtc.millisecondsSinceEpoch,
            ),
          );
    }

    final registeredCount = await reconciler.reconcile(
      desired: desired75,
      nowUtc: nowUtc,
      isIos: true,
      useExactAlarms: false,
      groupSameMinute: true,
    );

    expect(registeredCount, 60);
    expect(gateway.scheduled.length, 60);

    // Next reconcile drops task-1 (e.g. completed); it must be cancelled cleanly.
    final reduced = desired75.sublist(1);
    final nextCount = await reconciler.reconcile(
      desired: reduced,
      nowUtc: nowUtc,
      isIos: true,
      useExactAlarms: false,
      groupSameMinute: true,
    );
    expect(nextCount, 60);
    expect(gateway.cancelledIds, contains(desired75.first.stableNotificationId));
  });

  test('Mark Done recalculates next 2-month due date & Undo restores prior date', () async {
    final tz = FixedOffsetTimeZoneConverter();
    final reconciler = NotificationReconciler(db: db, gateway: gateway);
    final orchestrator = EvaluationOrchestrator(
      db: db,
      evaluator: RuleEvaluator(clock: clock, timeZoneConverter: tz),
      reconciler: reconciler,
      clock: clock,
    );
    final tracker = CompletionTracker(
      db: db,
      orchestrator: orchestrator,
      timeZoneConverter: tz,
      clock: clock,
    );

    final createdTwoMonthsAgo = DateTime.utc(2026, 10, 7, 8, 0);
    const rule = IntervalRule(
      intervalValue: 2,
      intervalUnit: IntervalUnit.months,
    );

    await db.upsertTaskWithRule(
      taskCompanion: TasksCompanion.insert(
        id: 'filter-task',
        title: 'Change water filter',
        createdAtUtc: createdTwoMonthsAgo.millisecondsSinceEpoch,
        updatedAtUtc: createdTwoMonthsAgo.millisecondsSinceEpoch,
      ),
      ruleCompanion: TriggerRulesCompanion.insert(
        id: 'rule-1',
        taskId: 'filter-task',
        rootRuleType: rule.typeKey,
        ruleJson: jsonEncode(rule.toJson()),
        summaryText: RuleFormatter.format(rule),
        updatedAtUtc: createdTwoMonthsAgo.millisecondsSinceEpoch,
      ),
    );

    // Initial evaluation on Dec 7 -> due now!
    final initialReport = await orchestrator.evaluateAndReconcile(
      syncWeatherIfNeeded: false,
      emitImmediateAlerts: true,
    );
    expect(initialReport.dueNowCount, 1);
    expect(gateway.shownImmediateIds, hasLength(1));

    // Mark done on Dec 7 -> schedules next due date Feb 7, 2027 08:00 UTC!
    final logId = await tracker.markDone('filter-task');
    var bundle = await db.loadTaskBundle('filter-task');
    expect(bundle!.evaluationState!.status, RuleStatus.watching.name);
    expect(
      bundle.evaluationState!.nextProjectedTriggerUtc,
      DateTime.utc(2027, 2, 7, 8, 0).millisecondsSinceEpoch,
    );

    // 5-second Undo -> voids log and restores dueNow!
    await tracker.undoAction(logId);
    bundle = await db.loadTaskBundle('filter-task');
    expect(bundle!.evaluationState!.status, RuleStatus.dueNow.name);
  });

  test('WeatherSyncCoordinator caches, skips when fresh, prunes old hourly, & survives offline failure', () async {
    final provider = FakeWeatherProvider();
    final sync = WeatherSyncCoordinator(
      db: db,
      provider: provider,
      clock: clock,
    );

    final nowMs = clock.nowUtc().millisecondsSinceEpoch;
    await db.upsertWeatherLocation(
      WeatherLocationsCompanion.insert(
        id: 'home-loc',
        name: 'Home',
        latitude: 45.5231,
        longitude: -122.6765,
        roundedLat: 45.52,
        roundedLon: -122.68,
        isDefault: const Value(true),
        createdAtUtc: nowMs,
        updatedAtUtc: nowMs,
      ),
    );

    // First sync hits network once.
    final first = await sync.syncLocations();
    expect(first.syncedCount, 1);
    expect(provider.fetchCalls, 1);

    // Verify >14d old hourly row was pruned while current hourly remained.
    final loc = (await db.loadWeatherLocations()).first;
    final window = await db.loadWeatherWindow(loc);
    expect(window.hourlyRecords, hasLength(1));

    // Sync 2 hours later skips fresh cache without hitting network.
    clock.advance(const Duration(hours: 2));
    final second = await sync.syncLocations();
    expect(second.skippedFreshCount, 1);
    expect(provider.fetchCalls, 1);

    // Force refresh while offline records ERROR snapshot without deleting cached records.
    provider.shouldFail = true;
    final offlineErr = await sync.syncLocations(forceRefresh: true);
    expect(offlineErr.failedCount, 1);
    final preserved = await db.loadWeatherWindow(loc);
    expect(preserved.dailyRecords, isNotEmpty);
  });
}
