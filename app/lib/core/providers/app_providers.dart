import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rule_engine/rule_engine.dart';

import '../../features/completions/completion_tracker.dart';
import '../../features/weather/weather_provider.dart';
import '../../features/weather/weather_sync_coordinator.dart';
import '../database/app_database.dart';
import '../notifications/flutter_notification_gateway.dart';
import '../notifications/notification_reconciler.dart';
import '../orchestration/evaluation_orchestrator.dart';
import '../settings/app_preferences.dart';
import '../time/iana_timezone_converter.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.defaults();
  ref.onDispose(db.close);
  return db;
});

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final timeZoneConverterProvider =
    Provider<TimeZoneConverter>((ref) => IanaTimeZoneConverter());

final notificationGatewayProvider = Provider<NotificationGateway>((ref) {
  return FlutterNotificationGateway();
});

final weatherProvider = Provider<WeatherProvider>((ref) {
  const weatherApiKey = String.fromEnvironment('WEATHERAPI_KEY');
  if (weatherApiKey.isNotEmpty) {
    return WeatherApiCommercialProvider();
  }
  return OpenMeteoWeatherProvider();
});

final weatherSyncCoordinatorProvider = Provider<WeatherSyncCoordinator>((ref) {
  return WeatherSyncCoordinator(
    db: ref.watch(appDatabaseProvider),
    provider: ref.watch(weatherProvider),
    clock: ref.watch(clockProvider),
  );
});

final notificationReconcilerProvider = Provider<NotificationReconciler>((ref) {
  return NotificationReconciler(
    db: ref.watch(appDatabaseProvider),
    gateway: ref.watch(notificationGatewayProvider),
  );
});

final ruleEvaluatorProvider = Provider<RuleEvaluator>((ref) {
  return RuleEvaluator(
    clock: ref.watch(clockProvider),
    timeZoneConverter: ref.watch(timeZoneConverterProvider),
  );
});

final evaluationOrchestratorProvider = Provider<EvaluationOrchestrator>((ref) {
  final isIos = !kIsWeb && Platform.isIOS;
  return EvaluationOrchestrator(
    db: ref.watch(appDatabaseProvider),
    evaluator: ref.watch(ruleEvaluatorProvider),
    reconciler: ref.watch(notificationReconcilerProvider),
    weatherSync: ref.watch(weatherSyncCoordinatorProvider),
    clock: ref.watch(clockProvider),
    isIos: isIos,
  );
});

final completionTrackerProvider = Provider<CompletionTracker>((ref) {
  return CompletionTracker(
    db: ref.watch(appDatabaseProvider),
    orchestrator: ref.watch(evaluationOrchestratorProvider),
    timeZoneConverter: ref.watch(timeZoneConverterProvider),
    clock: ref.watch(clockProvider),
  );
});

final activeTaskBundlesProvider = StreamProvider<List<TaskBundle>>((ref) {
  return ref.watch(appDatabaseProvider).watchActiveTaskBundles();
});

final weatherLocationsProvider =
    StreamProvider<List<WeatherLocation>>((ref) {
  return ref.watch(appDatabaseProvider).watchWeatherLocations();
});

final geofenceZonesProvider = StreamProvider<List<GeofenceZone>>((ref) {
  return ref.watch(appDatabaseProvider).watchGeofenceZones();
});

final appPreferencesProvider = StreamProvider<AppPreferences>((ref) {
  return ref
      .watch(appDatabaseProvider)
      .watchSetting(kPrefsSettingKey)
      .map(AppPreferences.fromJsonString);
});

final scheduledNotificationCountProvider = FutureProvider<int>((ref) async {
  ref.watch(activeTaskBundlesProvider);
  final rows =
      await ref.watch(appDatabaseProvider).loadScheduledNotifications();
  return rows.length;
});

final liveWeatherWindowProvider = FutureProvider<WeatherWindow>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  final def = await db.getDefaultWeatherLocation();
  if (def == null) return const WeatherWindow.empty();
  return db.loadWeatherWindow(def);
});

final liveGeofenceSnapshotProvider =
    FutureProvider<GeofenceStateSnapshot>((ref) async {
  final zones = await ref.watch(geofenceZonesProvider.future);
  return GeofenceStateSnapshot({
    for (final g in zones)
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
});
