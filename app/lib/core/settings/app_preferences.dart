import 'dart:convert';
import 'package:rule_engine/rule_engine.dart';

enum UnitSystem { metric, imperial }

final class AppPreferences {
  const AppPreferences({
    this.unitSystem = UnitSystem.metric,
    this.quietHoursEnabled = true,
    this.quietStartMinutes = 21 * 60,
    this.quietEndMinutes = 7 * 60 + 30,
    this.defaultNotifyHour = 8,
    this.defaultNotifyMinute = 0,
    this.exactAlarmsEnabled = false,
    this.groupNotifications = true,
    this.lastKnownTimezone = 'UTC',
    this.lastBackgroundRunUtcMs,
    this.lastBackgroundResult,
  });

  factory AppPreferences.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return const AppPreferences();
    final map = jsonDecode(raw) as Map<String, dynamic>;
    return AppPreferences(
      unitSystem: (map['unitSystem'] as String?) == 'imperial'
          ? UnitSystem.imperial
          : UnitSystem.metric,
      quietHoursEnabled: map['quietHoursEnabled'] as bool? ?? true,
      quietStartMinutes: (map['quietStartMinutes'] as num?)?.toInt() ?? 21 * 60,
      quietEndMinutes:
          (map['quietEndMinutes'] as num?)?.toInt() ?? 7 * 60 + 30,
      defaultNotifyHour: (map['defaultNotifyHour'] as num?)?.toInt() ?? 8,
      defaultNotifyMinute: (map['defaultNotifyMinute'] as num?)?.toInt() ?? 0,
      exactAlarmsEnabled: map['exactAlarmsEnabled'] as bool? ?? false,
      groupNotifications: map['groupNotifications'] as bool? ?? true,
      lastKnownTimezone: map['lastKnownTimezone'] as String? ?? 'UTC',
      lastBackgroundRunUtcMs:
          (map['lastBackgroundRunUtcMs'] as num?)?.toInt(),
      lastBackgroundResult: map['lastBackgroundResult'] as String?,
    );
  }

  final UnitSystem unitSystem;
  final bool quietHoursEnabled;
  final int quietStartMinutes;
  final int quietEndMinutes;
  final int defaultNotifyHour;
  final int defaultNotifyMinute;
  final bool exactAlarmsEnabled;
  final bool groupNotifications;
  final String lastKnownTimezone;
  final int? lastBackgroundRunUtcMs;
  final String? lastBackgroundResult;

  QuietHoursConfig toQuietHoursConfig() => QuietHoursConfig(
        enabled: quietHoursEnabled,
        startMinutesSinceMidnight: quietStartMinutes,
        endMinutesSinceMidnight: quietEndMinutes,
      );

  AppPreferences copyWith({
    UnitSystem? unitSystem,
    bool? quietHoursEnabled,
    int? quietStartMinutes,
    int? quietEndMinutes,
    int? defaultNotifyHour,
    int? defaultNotifyMinute,
    bool? exactAlarmsEnabled,
    bool? groupNotifications,
    String? lastKnownTimezone,
    int? lastBackgroundRunUtcMs,
    String? lastBackgroundResult,
  }) {
    return AppPreferences(
      unitSystem: unitSystem ?? this.unitSystem,
      quietHoursEnabled: quietHoursEnabled ?? this.quietHoursEnabled,
      quietStartMinutes: quietStartMinutes ?? this.quietStartMinutes,
      quietEndMinutes: quietEndMinutes ?? this.quietEndMinutes,
      defaultNotifyHour: defaultNotifyHour ?? this.defaultNotifyHour,
      defaultNotifyMinute: defaultNotifyMinute ?? this.defaultNotifyMinute,
      exactAlarmsEnabled: exactAlarmsEnabled ?? this.exactAlarmsEnabled,
      groupNotifications: groupNotifications ?? this.groupNotifications,
      lastKnownTimezone: lastKnownTimezone ?? this.lastKnownTimezone,
      lastBackgroundRunUtcMs:
          lastBackgroundRunUtcMs ?? this.lastBackgroundRunUtcMs,
      lastBackgroundResult:
          lastBackgroundResult ?? this.lastBackgroundResult,
    );
  }

  String toJsonString() => jsonEncode({
        'unitSystem': unitSystem.name,
        'quietHoursEnabled': quietHoursEnabled,
        'quietStartMinutes': quietStartMinutes,
        'quietEndMinutes': quietEndMinutes,
        'defaultNotifyHour': defaultNotifyHour,
        'defaultNotifyMinute': defaultNotifyMinute,
        'exactAlarmsEnabled': exactAlarmsEnabled,
        'groupNotifications': groupNotifications,
        'lastKnownTimezone': lastKnownTimezone,
        if (lastBackgroundRunUtcMs != null)
          'lastBackgroundRunUtcMs': lastBackgroundRunUtcMs,
        if (lastBackgroundResult != null)
          'lastBackgroundResult': lastBackgroundResult,
      });

  String formatTemperature(double tempC) {
    if (unitSystem == UnitSystem.imperial) {
      final f = tempC * 9 / 5 + 32;
      return '${f.round()}°F';
    }
    return '${tempC.toStringAsFixed(tempC == tempC.roundToDouble() ? 0 : 1)}°C';
  }

  String formatPrecipitation(double mm) {
    if (unitSystem == UnitSystem.imperial) {
      final inches = mm / 25.4;
      return '${inches.toStringAsFixed(2)} in';
    }
    return '${mm.toStringAsFixed(1)} mm';
  }

  String formatWind(double kmh) {
    if (unitSystem == UnitSystem.imperial) {
      final mph = kmh * 0.621371;
      return '${mph.round()} mph';
    }
    return '${kmh.round()} km/h';
  }
}
