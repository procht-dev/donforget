import 'package:drift/drift.dart';
import 'package:rule_engine/rule_engine.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import 'weather_provider.dart';

final class WeatherSyncSummary {
  const WeatherSyncSummary({
    required this.syncedCount,
    required this.skippedFreshCount,
    required this.failedCount,
    this.lastError,
  });

  final int syncedCount;
  final int skippedFreshCount;
  final int failedCount;
  final String? lastError;
}

/// Offline-first weather sync coordinator managing 6h soft TTL, 2-decimal
/// privacy rounding, SQLite caching, and historical retention pruning.
final class WeatherSyncCoordinator {
  WeatherSyncCoordinator({
    required this._db,
    required this._provider,
    Clock? clock,
    this.softTtl = const Duration(hours: 6),
  }) : _clock = clock ?? const SystemClock();

  final AppDatabase _db;
  final WeatherProvider _provider;
  final Clock _clock;
  final Duration softTtl;
  static const _uuid = Uuid();

  static double roundCoordinate(double value) =>
      (value * 100).roundToDouble() / 100.0;

  Future<WeatherSyncSummary> syncLocations({
    bool forceRefresh = false,
    Set<String>? limitToLocationIds,
  }) async {
    final locations = await _db.loadWeatherLocations();
    final targetLocations = limitToLocationIds == null
        ? locations
        : locations.where((l) => limitToLocationIds.contains(l.id)).toList();

    var synced = 0;
    var skipped = 0;
    var failed = 0;
    String? lastErr;

    final nowUtc = _clock.nowUtc();
    for (final loc in targetLocations) {
      if (!forceRefresh) {
        final latest = await _db.getLatestWeatherSnapshot(loc.id);
        if (latest != null) {
          final fetched = DateTime.fromMillisecondsSinceEpoch(
            latest.fetchedAtUtc,
            isUtc: true,
          );
          if (nowUtc.difference(fetched) < softTtl) {
            skipped++;
            continue;
          }
        }
      }

      try {
        final result = await _provider.fetchForecast(
          roundedLatitude: loc.roundedLat,
          roundedLongitude: loc.roundedLon,
          ianaTimezone: loc.ianaTimezone,
        );
        await _persistFetchResult(loc.id, result, nowUtc);
        synced++;
      } catch (e) {
        failed++;
        lastErr = e.toString();
        await _db.into(_db.weatherSnapshots).insert(
              WeatherSnapshotsCompanion.insert(
                id: _uuid.v4(),
                locationId: loc.id,
                provider: _provider.providerId,
                fetchedAtUtc: nowUtc.millisecondsSinceEpoch,
                ianaTimezone: loc.ianaTimezone,
                horizonStartDate: '',
                horizonEndDate: '',
                status: 'ERROR',
                errorMessage: Value(lastErr),
              ),
            );
      }
    }

    return WeatherSyncSummary(
      syncedCount: synced,
      skippedFreshCount: skipped,
      failedCount: failed,
      lastError: lastErr,
    );
  }

  Future<void> _persistFetchResult(
    String locationId,
    WeatherFetchResult result,
    DateTime nowUtc,
  ) async {
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final startDate = result.dailyRecords.isNotEmpty
        ? result.dailyRecords.first.localDate.toIsoString()
        : '';
    final endDate = result.dailyRecords.isNotEmpty
        ? result.dailyRecords.last.localDate.toIsoString()
        : '';

    final dailyRows = [
      for (final d in result.dailyRecords)
        WeatherDailyRecordsCompanion.insert(
          locationId: locationId,
          localDate: d.localDate.toIsoString(),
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
          updatedAtUtc: nowMs,
        ),
    ];

    final hourlyRows = [
      for (final h in result.hourlyRecords)
        WeatherHourlyRecordsCompanion.insert(
          locationId: locationId,
          timestampUtc: h.timestampUtc.millisecondsSinceEpoch,
          localDate: h.localDate.toIsoString(),
          localHour: h.localHour,
          isForecast: h.isForecast,
          tempC: h.tempC,
          precipMm: h.precipMm,
          precipProbPct: h.precipProbPct,
          windSpeedKmh: h.windSpeedKmh,
          windGustKmh: h.windGustKmh,
          humidityPct: h.humidityPct,
          updatedAtUtc: nowMs,
        ),
    ];

    final hourlyCutoff =
        nowUtc.subtract(const Duration(days: 14)).millisecondsSinceEpoch;
    final dailyCutoffDate = CalendarDate(nowUtc.year, nowUtc.month, nowUtc.day)
        .addDays(-90)
        .toIsoString();

    await _db.saveWeatherFetch(
      snapshot: WeatherSnapshotsCompanion.insert(
        id: _uuid.v4(),
        locationId: locationId,
        provider: result.providerName,
        fetchedAtUtc: result.fetchedAtUtc.millisecondsSinceEpoch,
        ianaTimezone: result.ianaTimezone,
        horizonStartDate: startDate,
        horizonEndDate: endDate,
        status: 'OK',
      ),
      dailyRows: dailyRows,
      hourlyRows: hourlyRows,
      hourlyCutoffUtcMs: hourlyCutoff,
      dailyCutoffIsoDate: dailyCutoffDate,
      locationId: locationId,
    );
  }
}
