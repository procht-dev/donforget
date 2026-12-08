/// Immutable calendar date (`YYYY-MM-DD`) decoupled from time-of-day and
/// timezone drift for reliable day/week/month/year maintenance math.
final class CalendarDate implements Comparable<CalendarDate> {
  CalendarDate(this.year, this.month, this.day) {
    if (month < 1 || month > 12) {
      throw RangeError.range(month, 1, 12, 'month');
    }
    final maxDays = daysInMonth(year, month);
    if (day < 1 || day > maxDays) {
      throw RangeError.range(day, 1, maxDays, 'day');
    }
  }

  factory CalendarDate.parse(String isoDate) {
    final parts = isoDate.trim().split('-');
    if (parts.length != 3) {
      throw FormatException('Expected YYYY-MM-DD, got "$isoDate"');
    }
    return CalendarDate(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  final int year;
  final int month;
  final int day;

  /// Returns whether [year] is a Gregorian leap year.
  static bool isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);

  /// Returns the number of calendar days in [month] of [year].
  static int daysInMonth(int year, int month) {
    const days = <int>[31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    if (month == 2 && isLeapYear(year)) {
      return 29;
    }
    return days[month - 1];
  }

  /// Returns the ISO weekday (`1` = Monday .. `7` = Sunday).
  int get weekday => DateTime.utc(year, month, day).weekday;

  CalendarDate addDays(int deltaDays) {
    final dt = DateTime.utc(year, month, day + deltaDays);
    return CalendarDate(dt.year, dt.month, dt.day);
  }

  CalendarDate addWeeks(int weeks) => addDays(weeks * 7);

  /// Adds calendar [months], clamping day-of-month to the target month's end
  /// (e.g., Jan 31 + 1 month -> Feb 28 or Feb 29).
  CalendarDate addMonths(int months) {
    final zeroBasedMonth = (year * 12 + (month - 1)) + months;
    final targetYear = zeroBasedMonth >= 0
        ? zeroBasedMonth ~/ 12
        : -((-zeroBasedMonth + 11) ~/ 12);
    final targetMonth = ((zeroBasedMonth % 12) + 12) % 12 + 1;
    final maxDay = daysInMonth(targetYear, targetMonth);
    final clampedDay = day > maxDay ? maxDay : day;
    return CalendarDate(targetYear, targetMonth, clampedDay);
  }

  /// Adds calendar [years], clamping Feb 29 on non-leap target years to Feb 28.
  CalendarDate addYears(int years) {
    final targetYear = year + years;
    final maxDay = daysInMonth(targetYear, month);
    final clampedDay = day > maxDay ? maxDay : day;
    return CalendarDate(targetYear, month, clampedDay);
  }

  /// Signed day difference (`other - this`).
  int daysUntil(CalendarDate other) {
    final a = DateTime.utc(year, month, day);
    final b = DateTime.utc(other.year, other.month, other.day);
    return b.difference(a).inDays;
  }

  String toIsoString() {
    final y = year.toString().padLeft(4, '0');
    final m = month.toString().padLeft(2, '0');
    final d = day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  int compareTo(CalendarDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  bool operator <(CalendarDate other) => compareTo(other) < 0;
  bool operator <=(CalendarDate other) => compareTo(other) <= 0;
  bool operator >(CalendarDate other) => compareTo(other) > 0;
  bool operator >=(CalendarDate other) => compareTo(other) >= 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CalendarDate &&
          year == other.year &&
          month == other.month &&
          day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => toIsoString();
}

/// Represents local wall-clock components in a given IANA timezone.
final class LocalDateTimeParts {
  const LocalDateTimeParts({
    required this.date,
    required this.hour,
    required this.minute,
  });

  final CalendarDate date;
  final int hour;
  final int minute;

  int get minutesSinceMidnight => hour * 60 + minute;
}

/// Port translating between UTC instants and local wall-clock calendar dates
/// for a named IANA timezone (implemented via `package:timezone` in the app
/// and fixed/testable converters in pure unit tests).
abstract interface class TimeZoneConverter {
  LocalDateTimeParts toLocal(DateTime utc, String ianaTimezone);

  /// Converts a local calendar date and wall-clock hour/minute into UTC.
  /// Implementations should handle DST gaps cleanly (advancing to the next
  /// valid instant rather than skipping the day).
  DateTime toUtc(
    CalendarDate localDate,
    int hour,
    int minute,
    String ianaTimezone,
  );
}

/// Pure fixed-offset converter (defaults to UTC) for deterministic domain tests.
final class FixedOffsetTimeZoneConverter implements TimeZoneConverter {
  FixedOffsetTimeZoneConverter([Map<String, Duration>? offsetsByZone])
      : _offsetsByZone = Map.unmodifiable(offsetsByZone ?? const {});

  final Map<String, Duration> _offsetsByZone;

  Duration _offsetFor(String ianaTimezone) =>
      _offsetsByZone[ianaTimezone] ?? Duration.zero;

  @override
  LocalDateTimeParts toLocal(DateTime utc, String ianaTimezone) {
    final shifted = utc.toUtc().add(_offsetFor(ianaTimezone));
    return LocalDateTimeParts(
      date: CalendarDate(shifted.year, shifted.month, shifted.day),
      hour: shifted.hour,
      minute: shifted.minute,
    );
  }

  @override
  DateTime toUtc(
    CalendarDate localDate,
    int hour,
    int minute,
    String ianaTimezone,
  ) {
    final wall = DateTime.utc(
      localDate.year,
      localDate.month,
      localDate.day,
      hour,
      minute,
    );
    return wall.subtract(_offsetFor(ianaTimezone));
  }
}
