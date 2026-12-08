import '../time/calendar_date.dart';
import 'trigger_rule.dart';

enum CompletionActionType { completed, skipped, snoozed }

final class CompletionRecord {
  const CompletionRecord({
    required this.id,
    required this.actionType,
    required this.occurredAtUtc,
    required this.localDate,
    this.isVoided = false,
  });

  final String id;
  final CompletionActionType actionType;
  final DateTime occurredAtUtc;
  final CalendarDate localDate;
  final bool isVoided;
}

enum WeatherFreshness { fresh, softStale, degraded, expired, missing }

final class DailyWeatherRecord {
  const DailyWeatherRecord({
    required this.localDate,
    required this.isForecast,
    required this.tempMinC,
    required this.tempMaxC,
    required this.tempAvgC,
    required this.precipSumMm,
    required this.precipProbMaxPct,
    required this.windSpeedMaxKmh,
    required this.windGustMaxKmh,
    required this.humidityMinPct,
    required this.humidityMaxPct,
  });

  final CalendarDate localDate;
  final bool isForecast;
  final double tempMinC;
  final double tempMaxC;
  final double tempAvgC;
  final double precipSumMm;
  final int precipProbMaxPct;
  final double windSpeedMaxKmh;
  final double windGustMaxKmh;
  final int humidityMinPct;
  final int humidityMaxPct;

  double valueForMetric(WeatherMetric metric) => switch (metric) {
        WeatherMetric.minTempC => tempMinC,
        WeatherMetric.maxTempC => tempMaxC,
        WeatherMetric.avgTempC => tempAvgC,
        WeatherMetric.precipitationSumMm => precipSumMm,
        WeatherMetric.precipitationProbMaxPct => precipProbMaxPct.toDouble(),
        WeatherMetric.windSpeedMaxKmh => windSpeedMaxKmh,
        WeatherMetric.windGustMaxKmh => windGustMaxKmh,
        WeatherMetric.humidityMinPct => humidityMinPct.toDouble(),
        WeatherMetric.humidityMaxPct => humidityMaxPct.toDouble(),
      };
}

final class HourlyWeatherRecord {
  const HourlyWeatherRecord({
    required this.timestampUtc,
    required this.localDate,
    required this.localHour,
    required this.isForecast,
    required this.tempC,
    required this.precipMm,
    required this.precipProbPct,
    required this.windSpeedKmh,
    required this.windGustKmh,
    required this.humidityPct,
  });

  final DateTime timestampUtc;
  final CalendarDate localDate;
  final int localHour;
  final bool isForecast;
  final double tempC;
  final double precipMm;
  final int precipProbPct;
  final double windSpeedKmh;
  final double windGustKmh;
  final int humidityPct;

  double valueForMetric(WeatherMetric metric) => switch (metric) {
        WeatherMetric.minTempC => tempC,
        WeatherMetric.maxTempC => tempC,
        WeatherMetric.avgTempC => tempC,
        WeatherMetric.precipitationSumMm => precipMm,
        WeatherMetric.precipitationProbMaxPct => precipProbPct.toDouble(),
        WeatherMetric.windSpeedMaxKmh => windSpeedKmh,
        WeatherMetric.windGustMaxKmh => windGustKmh,
        WeatherMetric.humidityMinPct => humidityPct.toDouble(),
        WeatherMetric.humidityMaxPct => humidityPct.toDouble(),
      };
}

final class WeatherWindow {
  WeatherWindow({
    required this.locationId,
    required this.ianaTimezone,
    required this.hemisphere,
    required this.fetchedAtUtc,
    required List<DailyWeatherRecord> dailyRecords,
    required List<HourlyWeatherRecord> hourlyRecords,
  })  : dailyByDate = {for (final d in dailyRecords) d.localDate: d},
        dailyRecords = List.unmodifiable(
          <DailyWeatherRecord>[...dailyRecords]
            ..sort((a, b) => a.localDate.compareTo(b.localDate)),
        ),
        hourlyRecords = List.unmodifiable(
          <HourlyWeatherRecord>[...hourlyRecords]
            ..sort((a, b) => a.timestampUtc.compareTo(b.timestampUtc)),
        );

  const WeatherWindow.empty({
    this.locationId = '',
    this.ianaTimezone = 'UTC',
    this.hemisphere = Hemisphere.north,
  })  : fetchedAtUtc = null,
        dailyByDate = const {},
        dailyRecords = const [],
        hourlyRecords = const [];

  final String locationId;
  final String ianaTimezone;
  final Hemisphere hemisphere;
  final DateTime? fetchedAtUtc;
  final Map<CalendarDate, DailyWeatherRecord> dailyByDate;
  final List<DailyWeatherRecord> dailyRecords;
  final List<HourlyWeatherRecord> hourlyRecords;

  WeatherFreshness freshnessAt(DateTime nowUtc) {
    final fetched = fetchedAtUtc;
    if (fetched == null || (dailyRecords.isEmpty && hourlyRecords.isEmpty)) {
      return WeatherFreshness.missing;
    }
    final age = nowUtc.toUtc().difference(fetched.toUtc());
    if (age.inHours < 6) return WeatherFreshness.fresh;
    if (age.inHours < 24) return WeatherFreshness.softStale;
    if (age.inHours < 48) return WeatherFreshness.degraded;
    return WeatherFreshness.expired;
  }

  DailyWeatherRecord? dailyFor(CalendarDate date) => dailyByDate[date];
}

enum GeofenceEventType { enter, dwell, exit, none }

final class GeofenceZoneState {
  const GeofenceZoneState({
    required this.zoneId,
    required this.zoneName,
    required this.isInside,
    this.enteredAtUtc,
    this.lastEventType = GeofenceEventType.none,
    this.lastEventAtUtc,
    this.dwellReachedAtUtc,
  });

  final String zoneId;
  final String zoneName;
  final bool isInside;
  final DateTime? enteredAtUtc;
  final GeofenceEventType lastEventType;
  final DateTime? lastEventAtUtc;
  final DateTime? dwellReachedAtUtc;
}

final class GeofenceStateSnapshot {
  GeofenceStateSnapshot([Map<String, GeofenceZoneState>? zones])
      : zonesById = Map.unmodifiable(zones ?? const {});

  const GeofenceStateSnapshot.empty() : zonesById = const {};

  final Map<String, GeofenceZoneState> zonesById;

  GeofenceZoneState? zoneFor(String zoneId) => zonesById[zoneId];
}

final class RuleEvaluationStateSnapshot {
  const RuleEvaluationStateSnapshot({
    this.isConditionLatched = false,
    this.latchedAtUtc,
    this.lastNotifiedAtUtc,
  });

  final bool isConditionLatched;
  final DateTime? latchedAtUtc;
  final DateTime? lastNotifiedAtUtc;
}

final class QuietHoursConfig {
  const QuietHoursConfig({
    this.enabled = true,
    this.startMinutesSinceMidnight = 21 * 60,
    this.endMinutesSinceMidnight = 7 * 60 + 30,
  });

  final bool enabled;
  final int startMinutesSinceMidnight;
  final int endMinutesSinceMidnight;
}

final class TaskEvaluationInput {
  const TaskEvaluationInput({
    required this.taskId,
    required this.title,
    required this.createdAtUtc,
    required this.rule,
    this.ianaTimezone = 'UTC',
    this.hemisphere = Hemisphere.north,
    this.notifyHour = 8,
    this.notifyMinute = 0,
    this.cooldownHours = 24,
    this.isPaused = false,
    this.snoozedUntilUtc,
    this.completions = const [],
    this.priorState = const RuleEvaluationStateSnapshot(),
    this.weather = const WeatherWindow.empty(),
    this.geofences = const GeofenceStateSnapshot.empty(),
    this.quietHours = const QuietHoursConfig(),
  });

  final String taskId;
  final String title;
  final DateTime createdAtUtc;
  final TriggerRule rule;
  final String ianaTimezone;
  final Hemisphere hemisphere;
  final int notifyHour;
  final int notifyMinute;
  final int cooldownHours;
  final bool isPaused;
  final DateTime? snoozedUntilUtc;
  final List<CompletionRecord> completions;
  final RuleEvaluationStateSnapshot priorState;
  final WeatherWindow weather;
  final GeofenceStateSnapshot geofences;
  final QuietHoursConfig quietHours;

  /// Latest non-voided [CompletionActionType.completed] or
  /// [CompletionActionType.skipped] record, which resets intervals/latches.
  CompletionRecord? get latestResetRecord {
    CompletionRecord? latest;
    for (final c in completions) {
      if (c.isVoided) continue;
      if (c.actionType == CompletionActionType.snoozed) continue;
      if (latest == null || c.occurredAtUtc.isAfter(latest.occurredAtUtc)) {
        latest = c;
      }
    }
    return latest;
  }

  /// Latest non-voided actual [CompletionActionType.completed] record.
  CompletionRecord? get latestCompletedRecord {
    CompletionRecord? latest;
    for (final c in completions) {
      if (c.isVoided || c.actionType != CompletionActionType.completed) {
        continue;
      }
      if (latest == null || c.occurredAtUtc.isAfter(latest.occurredAtUtc)) {
        latest = c;
      }
    }
    return latest;
  }
}
