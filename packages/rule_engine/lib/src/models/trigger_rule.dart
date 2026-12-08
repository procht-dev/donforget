import '../time/calendar_date.dart';

enum IntervalUnit { days, weeks, months, years }

enum AnchorStrategy { lastCompletedOrCreated }

enum WeatherMetric {
  minTempC,
  maxTempC,
  avgTempC,
  precipitationSumMm,
  precipitationProbMaxPct,
  windSpeedMaxKmh,
  windGustMaxKmh,
  humidityMinPct,
  humidityMaxPct,
}

enum ComparisonOperator { lt, lte, gt, gte }

enum WeatherWindowScope { pastDays, nextHours, nextDays, tonightOvernight }

enum WeatherAggregation { min, max, avg, sum, consecutiveDays }

enum Hemisphere { north, south }

enum SeasonPreset { spring, summer, autumn, winter, custom }

enum GeofenceTriggerMode { insideOrDwell, onEnter, onExit }

enum CompoundLogic { all, any }

/// Composable, versioned AST describing when a reminder should fire or stay
/// suppressed. Zero UI or database dependencies.
sealed class TriggerRule {
  const TriggerRule();

  String get typeKey;

  /// Validates parameters, returning human-readable error strings if invalid.
  List<String> validate();

  /// Whether any descendant node relies on cached meteorological data.
  bool get requiresWeather;

  /// Whether any descendant node relies on hardware geofence events.
  bool get requiresGeofence;

  Map<String, Object?> toJson();

  static TriggerRule fromJson(Map<String, Object?> json) {
    final type = json['type'] as String?;
    return switch (type) {
      'INTERVAL_SINCE_COMPLETION' => IntervalRule.fromJson(json),
      'WEATHER_THRESHOLD' => WeatherThresholdRule.fromJson(json),
      'DRY_SPELL_STREAK' => DrySpellStreakRule.fromJson(json),
      'SEASON_WINDOW' => SeasonWindowRule.fromJson(json),
      'GEOFENCE_PROXIMITY' => GeofenceProximityRule.fromJson(json),
      'TIME_CONTEXT_WINDOW' => TimeContextWindowRule.fromJson(json),
      'COMPOUND' => CompoundRule.fromJson(json),
      'NOT' => NotRule.fromJson(json),
      _ => throw FormatException('Unknown TriggerRule type: "$type"'),
    };
  }
}

final class IntervalRule extends TriggerRule {
  const IntervalRule({
    required this.intervalValue,
    required this.intervalUnit,
    this.anchorStrategy = AnchorStrategy.lastCompletedOrCreated,
  });

  factory IntervalRule.fromJson(Map<String, Object?> json) {
    return IntervalRule(
      intervalValue: (json['intervalValue'] as num).toInt(),
      intervalUnit: IntervalUnit.values.byName(
        (json['intervalUnit'] as String).toLowerCase(),
      ),
      anchorStrategy: AnchorStrategy.lastCompletedOrCreated,
    );
  }

  final int intervalValue;
  final IntervalUnit intervalUnit;
  final AnchorStrategy anchorStrategy;

  @override
  String get typeKey => 'INTERVAL_SINCE_COMPLETION';

  @override
  bool get requiresWeather => false;

  @override
  bool get requiresGeofence => false;

  @override
  List<String> validate() {
    if (intervalValue <= 0) {
      return ['Interval must be at least 1.'];
    }
    return const [];
  }

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'intervalValue': intervalValue,
        'intervalUnit': intervalUnit.name.toUpperCase(),
        'anchorStrategy': 'LAST_COMPLETED_OR_CREATED',
      };
}

final class WeatherThresholdRule extends TriggerRule {
  const WeatherThresholdRule({
    required this.metric,
    required this.operator,
    required this.threshold,
    required this.windowScope,
    required this.windowDuration,
    required this.aggregation,
    this.hysteresisMargin = 1.0,
    this.leadTimeHours = 0,
  });

  factory WeatherThresholdRule.fromJson(Map<String, Object?> json) {
    return WeatherThresholdRule(
      metric: _enumFromSnake(WeatherMetric.values, json['metric'] as String),
      operator: ComparisonOperator.values
          .byName((json['operator'] as String).toLowerCase()),
      threshold: (json['threshold'] as num).toDouble(),
      hysteresisMargin: (json['hysteresisMargin'] as num?)?.toDouble() ?? 1.0,
      windowScope: _enumFromSnake(
        WeatherWindowScope.values,
        json['windowScope'] as String,
      ),
      windowDuration: (json['windowDuration'] as num).toInt(),
      aggregation: _enumFromSnake(
        WeatherAggregation.values,
        json['aggregation'] as String,
      ),
      leadTimeHours: (json['leadTimeHours'] as num?)?.toInt() ?? 0,
    );
  }

  final WeatherMetric metric;
  final ComparisonOperator operator;
  final double threshold;
  final double hysteresisMargin;
  final WeatherWindowScope windowScope;
  final int windowDuration;
  final WeatherAggregation aggregation;
  final int leadTimeHours;

  @override
  String get typeKey => 'WEATHER_THRESHOLD';

  @override
  bool get requiresWeather => true;

  @override
  bool get requiresGeofence => false;

  @override
  List<String> validate() {
    final errors = <String>[];
    if (windowDuration <= 0) {
      errors.add('Weather window duration must be greater than 0.');
    }
    if (hysteresisMargin < 0) {
      errors.add('Hysteresis margin cannot be negative.');
    }
    if (leadTimeHours < 0 || leadTimeHours > 72) {
      errors.add('Lead time must be between 0 and 72 hours.');
    }
    return errors;
  }

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'metric': _enumToSnake(metric),
        'operator': operator.name.toUpperCase(),
        'threshold': threshold,
        'hysteresisMargin': hysteresisMargin,
        'windowScope': _enumToSnake(windowScope),
        'windowDuration': windowDuration,
        'aggregation': _enumToSnake(aggregation),
        'leadTimeHours': leadTimeHours,
      };
}

final class DrySpellStreakRule extends TriggerRule {
  const DrySpellStreakRule({
    required this.consecutiveDays,
    this.maxDailyPrecipitationMm = 1.0,
    this.resetOnTaskCompletion = true,
    this.includeTodayForecast = false,
  });

  factory DrySpellStreakRule.fromJson(Map<String, Object?> json) {
    return DrySpellStreakRule(
      consecutiveDays: (json['consecutiveDays'] as num).toInt(),
      maxDailyPrecipitationMm:
          (json['maxDailyPrecipitationMm'] as num?)?.toDouble() ?? 1.0,
      resetOnTaskCompletion: json['resetOnTaskCompletion'] as bool? ?? true,
      includeTodayForecast: json['includeTodayForecast'] as bool? ?? false,
    );
  }

  final int consecutiveDays;
  final double maxDailyPrecipitationMm;
  final bool resetOnTaskCompletion;
  final bool includeTodayForecast;

  @override
  String get typeKey => 'DRY_SPELL_STREAK';

  @override
  bool get requiresWeather => true;

  @override
  bool get requiresGeofence => false;

  @override
  List<String> validate() {
    final errors = <String>[];
    if (consecutiveDays < 1 || consecutiveDays > 14) {
      errors.add('Dry spell consecutive days must be between 1 and 14.');
    }
    if (maxDailyPrecipitationMm < 0) {
      errors.add('Max daily precipitation threshold cannot be negative.');
    }
    return errors;
  }

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'consecutiveDays': consecutiveDays,
        'maxDailyPrecipitationMm': maxDailyPrecipitationMm,
        'resetOnTaskCompletion': resetOnTaskCompletion,
        'includeTodayForecast': includeTodayForecast,
      };
}

final class SeasonWindowRule extends TriggerRule {
  const SeasonWindowRule({
    required this.seasonPreset,
    this.startMonth,
    this.startDay,
    this.endMonth,
    this.endDay,
  });

  factory SeasonWindowRule.fromJson(Map<String, Object?> json) {
    return SeasonWindowRule(
      seasonPreset: SeasonPreset.values
          .byName((json['seasonPreset'] as String).toLowerCase()),
      startMonth: (json['startMonth'] as num?)?.toInt(),
      startDay: (json['startDay'] as num?)?.toInt(),
      endMonth: (json['endMonth'] as num?)?.toInt(),
      endDay: (json['endDay'] as num?)?.toInt(),
    );
  }

  final SeasonPreset seasonPreset;
  final int? startMonth;
  final int? startDay;
  final int? endMonth;
  final int? endDay;

  @override
  String get typeKey => 'SEASON_WINDOW';

  @override
  bool get requiresWeather => false;

  @override
  bool get requiresGeofence => false;

  /// Resolves concrete `(startMonth, startDay, endMonth, endDay)` accounting
  /// for northern vs southern meteorological seasons when [seasonPreset] != custom.
  ({int startMonth, int startDay, int endMonth, int endDay}) resolveBounds(
    Hemisphere hemisphere,
  ) {
    if (seasonPreset == SeasonPreset.custom) {
      return (
        startMonth: startMonth ?? 1,
        startDay: startDay ?? 1,
        endMonth: endMonth ?? 12,
        endDay: endDay ?? 31,
      );
    }
    final isNorth = hemisphere == Hemisphere.north;
    return switch (seasonPreset) {
      SeasonPreset.spring => isNorth
          ? (startMonth: 3, startDay: 1, endMonth: 5, endDay: 31)
          : (startMonth: 9, startDay: 1, endMonth: 11, endDay: 30),
      SeasonPreset.summer => isNorth
          ? (startMonth: 6, startDay: 1, endMonth: 8, endDay: 31)
          : (startMonth: 12, startDay: 1, endMonth: 2, endDay: 29),
      SeasonPreset.autumn => isNorth
          ? (startMonth: 9, startDay: 1, endMonth: 11, endDay: 30)
          : (startMonth: 3, startDay: 1, endMonth: 5, endDay: 31),
      SeasonPreset.winter => isNorth
          ? (startMonth: 12, startDay: 1, endMonth: 2, endDay: 29)
          : (startMonth: 6, startDay: 1, endMonth: 8, endDay: 31),
      SeasonPreset.custom => (
          startMonth: 1,
          startDay: 1,
          endMonth: 12,
          endDay: 31,
        ),
    };
  }

  /// Checks whether [date] falls within this annual window (supports ranges
  /// wrapping across Dec -> Jan such as winter).
  bool containsDate(CalendarDate date, Hemisphere hemisphere) {
    final bounds = resolveBounds(hemisphere);
    final current = date.month * 100 + date.day;
    final start = bounds.startMonth * 100 + bounds.startDay;
    final end = bounds.endMonth * 100 + bounds.endDay;
    if (start <= end) {
      return current >= start && current <= end;
    }
    return current >= start || current <= end;
  }

  @override
  List<String> validate() {
    if (seasonPreset == SeasonPreset.custom) {
      if (startMonth == null ||
          startDay == null ||
          endMonth == null ||
          endDay == null) {
        return ['Custom season window requires start and end month/day.'];
      }
      if (startMonth! < 1 ||
          startMonth! > 12 ||
          endMonth! < 1 ||
          endMonth! > 12 ||
          startDay! < 1 ||
          startDay! > 31 ||
          endDay! < 1 ||
          endDay! > 31) {
        return ['Invalid custom season month/day bounds.'];
      }
    }
    return const [];
  }

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'seasonPreset': seasonPreset.name.toUpperCase(),
        if (startMonth != null) 'startMonth': startMonth,
        if (startDay != null) 'startDay': startDay,
        if (endMonth != null) 'endMonth': endMonth,
        if (endDay != null) 'endDay': endDay,
      };
}

final class GeofenceProximityRule extends TriggerRule {
  const GeofenceProximityRule({
    required this.zoneId,
    required this.zoneName,
    this.triggerMode = GeofenceTriggerMode.insideOrDwell,
    this.minDwellSeconds = 60,
    this.recencyWindowMinutes = 30,
  });

  factory GeofenceProximityRule.fromJson(Map<String, Object?> json) {
    return GeofenceProximityRule(
      zoneId: json['zoneId'] as String,
      zoneName: json['zoneName'] as String? ?? 'Saved place',
      triggerMode: _enumFromSnake(
        GeofenceTriggerMode.values,
        json['triggerMode'] as String? ?? 'INSIDE_OR_DWELL',
      ),
      minDwellSeconds: (json['minDwellSeconds'] as num?)?.toInt() ?? 60,
      recencyWindowMinutes:
          (json['recencyWindowMinutes'] as num?)?.toInt() ?? 30,
    );
  }

  final String zoneId;
  final String zoneName;
  final GeofenceTriggerMode triggerMode;
  final int minDwellSeconds;
  final int recencyWindowMinutes;

  @override
  String get typeKey => 'GEOFENCE_PROXIMITY';

  @override
  bool get requiresWeather => false;

  @override
  bool get requiresGeofence => true;

  @override
  List<String> validate() {
    final errors = <String>[];
    if (zoneId.trim().isEmpty) {
      errors.add('Geofence rule must reference a saved place.');
    }
    if (minDwellSeconds < 0) {
      errors.add('Minimum dwell seconds cannot be negative.');
    }
    return errors;
  }

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'zoneId': zoneId,
        'zoneName': zoneName,
        'triggerMode': _enumToSnake(triggerMode),
        'minDwellSeconds': minDwellSeconds,
        'recencyWindowMinutes': recencyWindowMinutes,
      };
}

final class TimeContextWindowRule extends TriggerRule {
  const TimeContextWindowRule({
    required this.daysOfWeek,
    required this.startMinutesSinceMidnight,
    required this.endMinutesSinceMidnight,
    this.label = 'Time window',
  });

  factory TimeContextWindowRule.fromJson(Map<String, Object?> json) {
    return TimeContextWindowRule(
      daysOfWeek: (json['daysOfWeek'] as List<dynamic>)
          .map((e) => (e as num).toInt())
          .toList(),
      startMinutesSinceMidnight:
          (json['startMinutesSinceMidnight'] as num).toInt(),
      endMinutesSinceMidnight:
          (json['endMinutesSinceMidnight'] as num).toInt(),
      label: json['label'] as String? ?? 'Time window',
    );
  }

  /// ISO weekday integers: `1` (Mon) .. `7` (Sun).
  final List<int> daysOfWeek;
  final int startMinutesSinceMidnight;
  final int endMinutesSinceMidnight;
  final String label;

  @override
  String get typeKey => 'TIME_CONTEXT_WINDOW';

  @override
  bool get requiresWeather => false;

  @override
  bool get requiresGeofence => false;

  bool contains(CalendarDate localDate, int minutesSinceMidnight) {
    if (!daysOfWeek.contains(localDate.weekday)) {
      return false;
    }
    if (startMinutesSinceMidnight <= endMinutesSinceMidnight) {
      return minutesSinceMidnight >= startMinutesSinceMidnight &&
          minutesSinceMidnight < endMinutesSinceMidnight;
    }
    // Overnight window (e.g. 22:00 -> 06:00).
    return minutesSinceMidnight >= startMinutesSinceMidnight ||
        minutesSinceMidnight < endMinutesSinceMidnight;
  }

  @override
  List<String> validate() {
    final errors = <String>[];
    if (daysOfWeek.isEmpty || daysOfWeek.any((d) => d < 1 || d > 7)) {
      errors.add('Time window requires valid weekdays (1..7).');
    }
    if (startMinutesSinceMidnight < 0 ||
        startMinutesSinceMidnight >= 1440 ||
        endMinutesSinceMidnight < 0 ||
        endMinutesSinceMidnight > 1440) {
      errors.add('Time window minutes must be within 0..1440.');
    }
    return errors;
  }

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'daysOfWeek': daysOfWeek,
        'startMinutesSinceMidnight': startMinutesSinceMidnight,
        'endMinutesSinceMidnight': endMinutesSinceMidnight,
        'label': label,
      };
}

final class CompoundRule extends TriggerRule {
  const CompoundRule({
    required this.logic,
    required this.children,
  });

  factory CompoundRule.fromJson(Map<String, Object?> json) {
    return CompoundRule(
      logic: CompoundLogic.values
          .byName((json['logic'] as String).toLowerCase()),
      children: (json['children'] as List<dynamic>)
          .map((e) => TriggerRule.fromJson(e as Map<String, Object?>))
          .toList(),
    );
  }

  final CompoundLogic logic;
  final List<TriggerRule> children;

  @override
  String get typeKey => 'COMPOUND';

  @override
  bool get requiresWeather => children.any((c) => c.requiresWeather);

  @override
  bool get requiresGeofence => children.any((c) => c.requiresGeofence);

  @override
  List<String> validate() {
    if (children.isEmpty) {
      return ['Compound rule must contain at least one condition.'];
    }
    return [for (final c in children) ...c.validate()];
  }

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'logic': logic.name.toUpperCase(),
        'children': children.map((c) => c.toJson()).toList(),
      };
}

final class NotRule extends TriggerRule {
  const NotRule({required this.child});

  factory NotRule.fromJson(Map<String, Object?> json) {
    return NotRule(
      child: TriggerRule.fromJson(json['child'] as Map<String, Object?>),
    );
  }

  final TriggerRule child;

  @override
  String get typeKey => 'NOT';

  @override
  bool get requiresWeather => child.requiresWeather;

  @override
  bool get requiresGeofence => child.requiresGeofence;

  @override
  List<String> validate() => child.validate();

  @override
  Map<String, Object?> toJson() => {
        'type': typeKey,
        'child': child.toJson(),
      };
}

String _enumToSnake(Enum value) {
  final buffer = StringBuffer();
  for (var i = 0; i < value.name.length; i++) {
    final ch = value.name[i];
    if (ch.toUpperCase() == ch && ch.toLowerCase() != ch && i > 0) {
      buffer.write('_');
    }
    buffer.write(ch.toUpperCase());
  }
  return buffer.toString();
}

T _enumFromSnake<T extends Enum>(List<T> values, String wire) {
  final normalized = wire.replaceAll('_', '').toLowerCase();
  for (final v in values) {
    if (v.name.toLowerCase() == normalized) {
      return v;
    }
  }
  throw FormatException('Unknown enum wire value "$wire" for $T');
}
