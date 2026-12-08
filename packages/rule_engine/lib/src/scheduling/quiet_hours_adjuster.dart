import '../models/evaluation_inputs.dart';
import '../time/calendar_date.dart';

/// Adjusts projected or immediate non-urgent triggers so notifications avoid
/// interrupting the user during configured [QuietHoursConfig].
final class QuietHoursAdjuster {
  const QuietHoursAdjuster._();

  static bool isWithinQuietHours(
    LocalDateTimeParts local,
    QuietHoursConfig config,
  ) {
    if (!config.enabled) return false;
    final mins = local.minutesSinceMidnight;
    final start = config.startMinutesSinceMidnight;
    final end = config.endMinutesSinceMidnight;
    if (start == end) return false;
    if (start < end) {
      return mins >= start && mins < end;
    }
    // Wraps midnight (e.g. 21:00 -> 07:30).
    return mins >= start || mins < end;
  }

  /// If [utcInstant] lands inside quiet hours in [ianaTimezone], shifts it
  /// forward to the next quiet-hours exit (or [preferredHour]:[preferredMinute]
  /// if later that morning).
  static DateTime adjust({
    required DateTime utcInstant,
    required String ianaTimezone,
    required QuietHoursConfig config,
    required TimeZoneConverter tz,
    int? preferredHour,
    int? preferredMinute,
  }) {
    if (!config.enabled) return utcInstant;
    final local = tz.toLocal(utcInstant, ianaTimezone);
    if (!isWithinQuietHours(local, config)) {
      return utcInstant;
    }

    final start = config.startMinutesSinceMidnight;
    final end = config.endMinutesSinceMidnight;
    final targetDate = (start > end && local.minutesSinceMidnight >= start)
        ? local.date.addDays(1)
        : local.date;

    var wakeMinutes = end;
    if (preferredHour != null && preferredMinute != null) {
      final pref = preferredHour * 60 + preferredMinute;
      if (pref >= end && (start >= end || pref < start)) {
        wakeMinutes = pref;
      }
    }

    return tz.toUtc(
      targetDate,
      wakeMinutes ~/ 60,
      wakeMinutes % 60,
      ianaTimezone,
    );
  }
}
