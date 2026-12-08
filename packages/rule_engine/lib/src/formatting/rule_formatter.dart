import '../models/trigger_rule.dart';

/// Produces plain-English descriptions of any [TriggerRule] AST for Dashboard
/// cards, Rule Builder chips, and accessibility summaries.
final class RuleFormatter {
  const RuleFormatter._();

  static String format(TriggerRule rule) => switch (rule) {
        IntervalRule r => _formatInterval(r),
        WeatherThresholdRule r => _formatWeather(r),
        DrySpellStreakRule r => _formatDrySpell(r),
        SeasonWindowRule r => _formatSeason(r),
        GeofenceProximityRule r => _formatGeofence(r),
        TimeContextWindowRule r => _formatTimeWindow(r),
        NotRule r => 'not (${format(r.child)})',
        CompoundRule r => _formatCompound(r),
      };

  static String _formatInterval(IntervalRule rule) {
    final unit = switch (rule.intervalUnit) {
      IntervalUnit.days => rule.intervalValue == 1 ? 'day' : 'days',
      IntervalUnit.weeks => rule.intervalValue == 1 ? 'week' : 'weeks',
      IntervalUnit.months => rule.intervalValue == 1 ? 'month' : 'months',
      IntervalUnit.years => rule.intervalValue == 1 ? 'year' : 'years',
    };
    return 'at least ${rule.intervalValue} $unit since last done';
  }

  static String _formatWeather(WeatherThresholdRule rule) {
    final op = switch (rule.operator) {
      ComparisonOperator.lt => '<',
      ComparisonOperator.lte => '≤',
      ComparisonOperator.gt => '>',
      ComparisonOperator.gte => '≥',
    };
    final (metricLabel, unit) = switch (rule.metric) {
      WeatherMetric.minTempC => ('min temp', '°C'),
      WeatherMetric.maxTempC => ('max temp', '°C'),
      WeatherMetric.avgTempC => ('avg temp', '°C'),
      WeatherMetric.precipitationSumMm => ('total rain', 'mm'),
      WeatherMetric.precipitationProbMaxPct => ('rain chance', '%'),
      WeatherMetric.windSpeedMaxKmh => ('wind speed', 'km/h'),
      WeatherMetric.windGustMaxKmh => ('wind gusts', 'km/h'),
      WeatherMetric.humidityMinPct => ('min humidity', '%'),
      WeatherMetric.humidityMaxPct => ('max humidity', '%'),
    };
    final val = rule.threshold == rule.threshold.roundToDouble()
        ? rule.threshold.toInt().toString()
        : rule.threshold.toStringAsFixed(1);
    final scope = switch (rule.windowScope) {
      WeatherWindowScope.pastDays =>
        'in last ${rule.windowDuration} ${rule.windowDuration == 1 ? 'day' : 'days'}',
      WeatherWindowScope.nextHours => 'in next ${rule.windowDuration}h',
      WeatherWindowScope.nextDays =>
        'over next ${rule.windowDuration} ${rule.windowDuration == 1 ? 'day' : 'days'}',
      WeatherWindowScope.tonightOvernight => 'overnight',
    };
    final aggPrefix = rule.aggregation == WeatherAggregation.consecutiveDays
        ? 'for ${rule.windowDuration} consecutive days '
        : '';
    final leadSuffix =
        rule.leadTimeHours > 0 ? ' (${rule.leadTimeHours}h notice)' : '';
    return '$metricLabel $op $val$unit $aggPrefix$scope$leadSuffix';
  }

  static String _formatDrySpell(DrySpellStreakRule rule) {
    final days = rule.consecutiveDays == 1 ? '1 day' : '${rule.consecutiveDays} consecutive days';
    return '$days without rain (< ${_fmtNum(rule.maxDailyPrecipitationMm)} mm/day)';
  }

  static String _formatSeason(SeasonWindowRule rule) {
    return switch (rule.seasonPreset) {
      SeasonPreset.spring => 'during spring',
      SeasonPreset.summer => 'during summer',
      SeasonPreset.autumn => 'during autumn',
      SeasonPreset.winter => 'during winter',
      SeasonPreset.custom =>
        'between ${_monthName(rule.startMonth ?? 1)} ${rule.startDay ?? 1} and ${_monthName(rule.endMonth ?? 12)} ${rule.endDay ?? 31}',
    };
  }

  static String _formatGeofence(GeofenceProximityRule rule) {
    return switch (rule.triggerMode) {
      GeofenceTriggerMode.insideOrDwell => 'near ${rule.zoneName}',
      GeofenceTriggerMode.onEnter => 'arriving at ${rule.zoneName}',
      GeofenceTriggerMode.onExit => 'leaving ${rule.zoneName}',
    };
  }

  static String _formatTimeWindow(TimeContextWindowRule rule) {
    final days = _formatDays(rule.daysOfWeek);
    final start = _formatMinutes(rule.startMinutesSinceMidnight);
    final end = _formatMinutes(rule.endMinutesSinceMidnight);
    return '${rule.label} ($days $start–$end)';
  }

  static String _formatCompound(CompoundRule rule) {
    final joiner = rule.logic == CompoundLogic.all ? ' AND ' : ' OR ';
    return rule.children.map(format).join(joiner);
  }

  static String _formatDays(List<int> days) {
    final sorted = [...days]..sort();
    if (sorted.length == 7) return 'Daily';
    if (sorted.length == 5 &&
        sorted[0] == 1 &&
        sorted[1] == 2 &&
        sorted[2] == 3 &&
        sorted[3] == 4 &&
        sorted[4] == 5) {
      return 'Mon–Fri';
    }
    if (sorted.length == 2 && sorted[0] == 6 && sorted[1] == 7) {
      return 'Sat–Sun';
    }
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return sorted.map((d) => names[d - 1]).join(', ');
  }

  static String _formatMinutes(int minutes) {
    final h = (minutes ~/ 60).toString().padLeft(2, '0');
    final m = (minutes % 60).toString().padLeft(2, '0');
    return '$h:$m';
  }

  static String _monthName(int m) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return months[(m - 1).clamp(0, 11)];
  }

  static String _fmtNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
}
