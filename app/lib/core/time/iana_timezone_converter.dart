import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:rule_engine/rule_engine.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Production [TimeZoneConverter] backed by `package:timezone` IANA database.
final class IanaTimeZoneConverter implements TimeZoneConverter {
  IanaTimeZoneConverter();

  static bool _initialized = false;

  static Future<String> ensureInitialized() async {
    if (!_initialized) {
      tz_data.initializeTimeZones();
      _initialized = true;
    }
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      final loc = tz.getLocation(info);
      tz.setLocalLocation(loc);
      return info;
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
      return 'UTC';
    }
  }

  static void initializeSync() {
    if (!_initialized) {
      tz_data.initializeTimeZones();
      _initialized = true;
    }
  }

  tz.Location _locationFor(String ianaTimezone) {
    initializeSync();
    try {
      return tz.getLocation(ianaTimezone);
    } catch (_) {
      return tz.UTC;
    }
  }

  @override
  LocalDateTimeParts toLocal(DateTime utc, String ianaTimezone) {
    final loc = _locationFor(ianaTimezone);
    final local = tz.TZDateTime.from(utc.toUtc(), loc);
    return LocalDateTimeParts(
      date: CalendarDate(local.year, local.month, local.day),
      hour: local.hour,
      minute: local.minute,
    );
  }

  @override
  DateTime toUtc(
    CalendarDate localDate,
    int hour,
    int minute,
    String ianaTimezone,
  ) {
    final loc = _locationFor(ianaTimezone);
    final localDt = tz.TZDateTime(
      loc,
      localDate.year,
      localDate.month,
      localDate.day,
      hour,
      minute,
    );
    return localDt.toUtc();
  }
}
