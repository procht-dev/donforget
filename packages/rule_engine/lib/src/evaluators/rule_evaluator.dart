import '../models/evaluation_inputs.dart';
import '../models/evaluation_result.dart';
import '../models/trigger_rule.dart';
import '../scheduling/hysteresis_policy.dart';
import '../scheduling/quiet_hours_adjuster.dart';
import '../time/calendar_date.dart';
import '../time/clock.dart';

/// Pure, deterministic evaluator for all [TriggerRule] ASTs, 7-day lookahead
/// projections, hysteresis latching, and quiet-hours adjustments.
final class RuleEvaluator {
  RuleEvaluator({
    Clock? clock,
    TimeZoneConverter? timeZoneConverter,
  })  : _clock = clock ?? const SystemClock(),
        _tz = timeZoneConverter ?? FixedOffsetTimeZoneConverter();

  final Clock _clock;
  final TimeZoneConverter _tz;

  RuleEvaluationResult evaluate(TaskEvaluationInput input) {
    final nowUtc = _clock.nowUtc();
    final nowLocal = _tz.toLocal(nowUtc, input.ianaTimezone);

    if (input.isPaused) {
      return RuleEvaluationResult(
        taskId: input.taskId,
        status: RuleStatus.paused,
        evaluatedAtUtc: nowUtc,
        shouldNotifyNow: false,
        suppressionReason: NotificationSuppressionReason.paused,
        projectedTriggers: const [],
        clauseDiagnostics: const [],
        explanationText: 'Reminder is paused',
        nextLatchState: input.priorState,
      );
    }

    if (input.snoozedUntilUtc != null &&
        nowUtc.isBefore(input.snoozedUntilUtc!)) {
      final snoozeLocal =
          _tz.toLocal(input.snoozedUntilUtc!, input.ianaTimezone);
      return RuleEvaluationResult(
        taskId: input.taskId,
        status: RuleStatus.snoozed,
        evaluatedAtUtc: nowUtc,
        shouldNotifyNow: false,
        suppressionReason: NotificationSuppressionReason.snoozed,
        nextDueDate: snoozeLocal.date,
        nextTriggerUtc: input.snoozedUntilUtc,
        projectedTriggers: [
          ProjectedTrigger(
            triggerAtUtc: input.snoozedUntilUtc!,
            reason: 'Snooze ends',
          ),
        ],
        clauseDiagnostics: const [],
        explanationText: 'Snoozed until ${snoozeLocal.date.toIsoString()}',
        nextLatchState: input.priorState,
      );
    }

    final eval = _evaluateNode(
      node: input.rule,
      input: input,
      cacheReferenceUtc: nowUtc,
      evalUtc: nowUtc,
      evalLocal: nowLocal,
      negated: false,
    );

    final projections = _projectLookahead(input: input, nowUtc: nowUtc);
    final nextTriggerUtc =
        projections.isNotEmpty ? projections.first.triggerAtUtc : null;

    if (eval.isStale) {
      return RuleEvaluationResult(
        taskId: input.taskId,
        status: RuleStatus.staleWeather,
        evaluatedAtUtc: nowUtc,
        shouldNotifyNow: false,
        suppressionReason: NotificationSuppressionReason.staleWeather,
        nextDueDate: eval.nextDueDate,
        nextTriggerUtc: nextTriggerUtc,
        projectedTriggers: projections,
        clauseDiagnostics: eval.diagnostics,
        explanationText: eval.summaryText,
        nextLatchState: input.priorState,
      );
    }

    final inQuietHours =
        QuietHoursAdjuster.isWithinQuietHours(nowLocal, input.quietHours);

    // Geofence-triggered tasks shouldn't be blocked by normal quiet hours only
    // when quiet hours are disabled; otherwise respect quiet hours uniformly.
    final hyst = HysteresisPolicy.evaluate(
      conditionSatisfied: eval.isMet,
      stillWithinHysteresisBand: eval.inHysteresisBand,
      nowUtc: nowUtc,
      cooldownHours: input.cooldownHours,
      priorState: input.priorState,
      latestResetRecord: input.latestResetRecord,
      isQuietHours: inQuietHours,
    );

    final RuleStatus status;
    if (eval.isMet) {
      status = RuleStatus.dueNow;
    } else if (projections.any((p) => p.isForecastDerived)) {
      status = RuleStatus.upcomingForecast;
    } else {
      status = RuleStatus.watching;
    }

    return RuleEvaluationResult(
      taskId: input.taskId,
      status: status,
      evaluatedAtUtc: nowUtc,
      shouldNotifyNow: hyst.shouldNotify,
      suppressionReason: hyst.suppressionReason,
      nextDueDate: eval.nextDueDate,
      nextTriggerUtc: nextTriggerUtc,
      projectedTriggers: projections,
      clauseDiagnostics: eval.diagnostics,
      explanationText: eval.summaryText,
      nextLatchState: hyst.nextState,
    );
  }

  _NodeEval _evaluateNode({
    required TriggerRule node,
    required TaskEvaluationInput input,
    required DateTime cacheReferenceUtc,
    required DateTime evalUtc,
    required LocalDateTimeParts evalLocal,
    required bool negated,
  }) {
    return switch (node) {
      IntervalRule r => _evalInterval(r, input, evalUtc, evalLocal, negated),
      WeatherThresholdRule r => _evalWeatherThreshold(
          r,
          input,
          cacheReferenceUtc,
          evalUtc,
          evalLocal,
          negated,
        ),
      DrySpellStreakRule r =>
        _evalDrySpell(r, input, cacheReferenceUtc, evalUtc, evalLocal, negated),
      SeasonWindowRule r =>
        _evalSeason(r, input, evalLocal, negated),
      GeofenceProximityRule r =>
        _evalGeofence(r, input, evalUtc, negated),
      TimeContextWindowRule r =>
        _evalTimeWindow(r, evalLocal, negated),
      NotRule r => _evaluateNode(
          node: r.child,
          input: input,
          cacheReferenceUtc: cacheReferenceUtc,
          evalUtc: evalUtc,
          evalLocal: evalLocal,
          negated: !negated,
        ),
      CompoundRule r => _evalCompound(
          r,
          input,
          cacheReferenceUtc,
          evalUtc,
          evalLocal,
          negated,
        ),
    };
  }

  _NodeEval _evalInterval(
    IntervalRule rule,
    TaskEvaluationInput input,
    DateTime evalUtc,
    LocalDateTimeParts evalLocal,
    bool negated,
  ) {
    final anchorUtc =
        input.latestResetRecord?.occurredAtUtc ?? input.createdAtUtc;
    final anchorLocal = _tz.toLocal(anchorUtc, input.ianaTimezone);

    final dueDate = switch (rule.intervalUnit) {
      IntervalUnit.days => anchorLocal.date.addDays(rule.intervalValue),
      IntervalUnit.weeks => anchorLocal.date.addWeeks(rule.intervalValue),
      IntervalUnit.months => anchorLocal.date.addMonths(rule.intervalValue),
      IntervalUnit.years => anchorLocal.date.addYears(rule.intervalValue),
    };

    final dueUtc = _tz.toUtc(
      dueDate,
      input.notifyHour,
      input.notifyMinute,
      input.ianaTimezone,
    );

    final rawMet = !evalUtc.isBefore(dueUtc);
    final isMet = negated ? !rawMet : rawMet;
    final daysRemaining = evalLocal.date.daysUntil(dueDate);
    final elapsedDays = anchorLocal.date.daysUntil(evalLocal.date);

    final summary = rawMet
        ? (elapsedDays == 0
            ? 'Due today'
            : '$elapsedDays ${elapsedDays == 1 ? 'day' : 'days'} since last done (due ${dueDate.toIsoString()})')
        : '$daysRemaining ${daysRemaining == 1 ? 'day' : 'days'} remaining (due ${dueDate.toIsoString()})';

    return _NodeEval(
      isMet: isMet,
      isStale: false,
      inHysteresisBand: false,
      nextDueDate: dueDate,
      summaryText: negated ? 'Not ($summary)' : summary,
      diagnostics: [
        ClauseDiagnostic(
          clauseType: rule.typeKey,
          label: 'Elapsed interval',
          outcome: isMet ? ClauseOutcome.met : ClauseOutcome.waiting,
          summary: summary,
          observedText: '$elapsedDays days elapsed',
          targetText: 'Due ${dueDate.toIsoString()}',
        ),
      ],
    );
  }

  _NodeEval _evalWeatherThreshold(
    WeatherThresholdRule rule,
    TaskEvaluationInput input,
    DateTime cacheReferenceUtc,
    DateTime evalUtc,
    LocalDateTimeParts evalLocal,
    bool negated,
  ) {
    final freshness = input.weather.freshnessAt(cacheReferenceUtc);
    if (freshness == WeatherFreshness.missing ||
        freshness == WeatherFreshness.expired) {
      return _NodeEval(
        isMet: false,
        isStale: true,
        inHysteresisBand: false,
        summaryText: 'Weather stale — refresh needed',
        diagnostics: [
          ClauseDiagnostic(
            clauseType: rule.typeKey,
            label: 'Weather condition',
            outcome: ClauseOutcome.staleData,
            summary: freshness == WeatherFreshness.missing
                ? 'No cached weather data available'
                : 'Weather cache expired (>48h old)',
          ),
        ],
      );
    }

    final samples = _extractWeatherSamples(
      rule: rule,
      weather: input.weather,
      evalUtc: evalUtc,
      evalLocal: evalLocal,
      ianaTimezone: input.ianaTimezone,
    );

    if (samples == null || samples.values.isEmpty) {
      return _NodeEval(
        isMet: false,
        isStale: true,
        inHysteresisBand: false,
        summaryText: 'Incomplete weather window — refresh needed',
        diagnostics: [
          ClauseDiagnostic(
            clauseType: rule.typeKey,
            label: 'Weather condition',
            outcome: ClauseOutcome.staleData,
            summary: 'Cached weather does not cover full evaluation window',
          ),
        ],
      );
    }

    // For lead-time forecast scopes (e.g. warn 12h before overnight frost),
    // also require we have entered [windowStartUtc - leadTimeHours].
    final leadStartUtc =
        samples.windowStartUtc.subtract(Duration(hours: rule.leadTimeHours));
    final insideLeadWindow = !evalUtc.isBefore(leadStartUtc);

    bool rawThresholdMet;
    bool inHystBand;
    double aggregateValue;

    if (rule.aggregation == WeatherAggregation.consecutiveDays) {
      rawThresholdMet = samples.values.length >= rule.windowDuration &&
          samples.values
              .every((v) => _compare(v, rule.operator, rule.threshold));
      inHystBand = samples.values.every(
        (v) => _withinHysteresis(
          v,
          rule.operator,
          rule.threshold,
          rule.hysteresisMargin,
        ),
      );
      aggregateValue = samples.values.reduce((a, b) => a + b) /
          samples.values.length;
    } else {
      aggregateValue = switch (rule.aggregation) {
        WeatherAggregation.min =>
          samples.values.reduce((a, b) => a < b ? a : b),
        WeatherAggregation.max =>
          samples.values.reduce((a, b) => a > b ? a : b),
        WeatherAggregation.sum =>
          samples.values.reduce((a, b) => a + b),
        WeatherAggregation.avg ||
        WeatherAggregation.consecutiveDays =>
          samples.values.reduce((a, b) => a + b) / samples.values.length,
      };
      rawThresholdMet =
          _compare(aggregateValue, rule.operator, rule.threshold);
      inHystBand = _withinHysteresis(
        aggregateValue,
        rule.operator,
        rule.threshold,
        rule.hysteresisMargin,
      );
    }

    final rawMet = rawThresholdMet && insideLeadWindow;
    final isMet = negated ? !rawMet : rawMet;
    final unit = _unitForMetric(rule.metric);
    final obsFormatted = '${aggregateValue.toStringAsFixed(1)} $unit';
    final targetFormatted =
        '${_opSymbol(rule.operator)} ${rule.threshold.toStringAsFixed(1)} $unit';

    final summary = rawMet
        ? 'Condition met ($obsFormatted vs $targetFormatted)'
        : (rawThresholdMet && !insideLeadWindow
            ? 'Forecast triggers ${rule.leadTimeHours}h ahead ($obsFormatted)'
            : 'Watching ($obsFormatted, target $targetFormatted)');

    return _NodeEval(
      isMet: isMet,
      isStale: false,
      inHysteresisBand: inHystBand,
      summaryText: negated ? 'Not ($summary)' : summary,
      diagnostics: [
        ClauseDiagnostic(
          clauseType: rule.typeKey,
          label: _metricLabel(rule.metric),
          outcome: isMet ? ClauseOutcome.met : ClauseOutcome.waiting,
          summary: summary,
          observedText: obsFormatted,
          targetText: targetFormatted,
        ),
      ],
    );
  }

  _NodeEval _evalDrySpell(
    DrySpellStreakRule rule,
    TaskEvaluationInput input,
    DateTime cacheReferenceUtc,
    DateTime evalUtc,
    LocalDateTimeParts evalLocal,
    bool negated,
  ) {
    final freshness = input.weather.freshnessAt(cacheReferenceUtc);
    if (freshness == WeatherFreshness.missing ||
        freshness == WeatherFreshness.expired) {
      return _NodeEval(
        isMet: false,
        isStale: true,
        inHysteresisBand: false,
        summaryText: 'Weather stale — dry-spell check paused',
        diagnostics: [
          ClauseDiagnostic(
            clauseType: rule.typeKey,
            label: 'Dry spell streak',
            outcome: ClauseOutcome.staleData,
            summary: 'Missing or expired weather data (>48h)',
          ),
        ],
      );
    }

    final resetDate = rule.resetOnTaskCompletion
        ? input.latestResetRecord?.localDate
        : null;

    var cursor = rule.includeTodayForecast
        ? evalLocal.date
        : evalLocal.date.addDays(-1);

    var streak = 0;
    for (var checked = 0; checked < rule.consecutiveDays; checked++) {
      if (resetDate != null && cursor <= resetDate) {
        break;
      }
      final rec = input.weather.dailyFor(cursor);
      if (rec == null) {
        return _NodeEval(
          isMet: false,
          isStale: true,
          inHysteresisBand: false,
          summaryText:
              'Missing weather record on ${cursor.toIsoString()} — refresh needed',
          diagnostics: [
            ClauseDiagnostic(
              clauseType: rule.typeKey,
              label: 'Dry spell streak',
              outcome: ClauseOutcome.staleData,
              summary: 'Incomplete daily history for ${cursor.toIsoString()}',
            ),
          ],
        );
      }
      if (rec.precipSumMm <= rule.maxDailyPrecipitationMm) {
        streak++;
        cursor = cursor.addDays(-1);
      } else {
        break;
      }
    }

    final rawMet = streak >= rule.consecutiveDays;
    final isMet = negated ? !rawMet : rawMet;
    final summary = rawMet
        ? '$streak consecutive dry days (target ${rule.consecutiveDays})'
        : 'Dry spell: Day $streak of ${rule.consecutiveDays}';

    return _NodeEval(
      isMet: isMet,
      isStale: false,
      inHysteresisBand: false,
      summaryText: negated ? 'Not ($summary)' : summary,
      diagnostics: [
        ClauseDiagnostic(
          clauseType: rule.typeKey,
          label: 'Dry spell streak',
          outcome: isMet ? ClauseOutcome.met : ClauseOutcome.waiting,
          summary: summary,
          observedText: '$streak dry days',
          targetText: '${rule.consecutiveDays} consecutive dry days',
        ),
      ],
    );
  }

  _NodeEval _evalSeason(
    SeasonWindowRule rule,
    TaskEvaluationInput input,
    LocalDateTimeParts evalLocal,
    bool negated,
  ) {
    final inSeason = rule.containsDate(evalLocal.date, input.hemisphere);
    final isMet = negated ? !inSeason : inSeason;
    final seasonName = rule.seasonPreset.name;
    final summary = inSeason
        ? 'Active season window ($seasonName)'
        : 'Outside $seasonName window';

    return _NodeEval(
      isMet: isMet,
      isStale: false,
      inHysteresisBand: false,
      summaryText: summary,
      diagnostics: [
        ClauseDiagnostic(
          clauseType: rule.typeKey,
          label: 'Season gate',
          outcome: isMet ? ClauseOutcome.met : ClauseOutcome.suppressed,
          summary: summary,
          observedText: evalLocal.date.toIsoString(),
          targetText: seasonName,
        ),
      ],
    );
  }

  _NodeEval _evalGeofence(
    GeofenceProximityRule rule,
    TaskEvaluationInput input,
    DateTime evalUtc,
    bool negated,
  ) {
    final zone = input.geofences.zoneFor(rule.zoneId);
    if (zone == null) {
      return _NodeEval(
        isMet: false,
        isStale: false,
        inHysteresisBand: false,
        summaryText: 'Saved place "${rule.zoneName}" not configured',
        diagnostics: [
          ClauseDiagnostic(
            clauseType: rule.typeKey,
            label: 'Location proximity',
            outcome: ClauseOutcome.unavailable,
            summary: 'Saved place "${rule.zoneName}" missing',
          ),
        ],
      );
    }

    var rawMet = false;
    var summary = 'Watching "${zone.zoneName}"';
    switch (rule.triggerMode) {
      case GeofenceTriggerMode.insideOrDwell:
        if (zone.isInside) {
          final entered = zone.enteredAtUtc ?? zone.lastEventAtUtc;
          final dwellOk = zone.dwellReachedAtUtc != null ||
              (entered != null &&
                  evalUtc.difference(entered).inSeconds >= rule.minDwellSeconds);
          rawMet = dwellOk;
          summary = dwellOk
              ? 'Near ${zone.zoneName}'
              : 'Entered ${zone.zoneName} (waiting ${rule.minDwellSeconds}s dwell)';
        }
      case GeofenceTriggerMode.onEnter:
        final recent = zone.lastEventAtUtc != null &&
            evalUtc.difference(zone.lastEventAtUtc!).inMinutes <=
                rule.recencyWindowMinutes;
        rawMet = zone.isInside &&
            recent &&
            (zone.lastEventType == GeofenceEventType.enter ||
                zone.lastEventType == GeofenceEventType.dwell);
        if (rawMet) summary = 'Arrived at ${zone.zoneName}';
      case GeofenceTriggerMode.onExit:
        final recent = zone.lastEventAtUtc != null &&
            evalUtc.difference(zone.lastEventAtUtc!).inMinutes <=
                rule.recencyWindowMinutes;
        rawMet =
            !zone.isInside && recent && zone.lastEventType == GeofenceEventType.exit;
        if (rawMet) summary = 'Left ${zone.zoneName}';
    }

    final isMet = negated ? !rawMet : rawMet;
    return _NodeEval(
      isMet: isMet,
      isStale: false,
      inHysteresisBand: false,
      summaryText: negated ? 'Not ($summary)' : summary,
      diagnostics: [
        ClauseDiagnostic(
          clauseType: rule.typeKey,
          label: 'Place: ${zone.zoneName}',
          outcome: isMet ? ClauseOutcome.met : ClauseOutcome.waiting,
          summary: summary,
          observedText: zone.isInside ? 'Inside zone' : 'Outside zone',
          targetText: rule.triggerMode.name,
        ),
      ],
    );
  }

  _NodeEval _evalTimeWindow(
    TimeContextWindowRule rule,
    LocalDateTimeParts evalLocal,
    bool negated,
  ) {
    final inWindow = rule.contains(evalLocal.date, evalLocal.minutesSinceMidnight);
    final isMet = negated ? !inWindow : inWindow;
    final summary = negated
        ? (inWindow
            ? 'Suppressed during ${rule.label}'
            : 'Outside ${rule.label} suppression')
        : (inWindow
            ? 'Inside ${rule.label}'
            : 'Outside ${rule.label}');

    return _NodeEval(
      isMet: isMet,
      isStale: false,
      inHysteresisBand: false,
      summaryText: summary,
      diagnostics: [
        ClauseDiagnostic(
          clauseType: rule.typeKey,
          label: rule.label,
          outcome: isMet ? ClauseOutcome.met : ClauseOutcome.suppressed,
          summary: summary,
        ),
      ],
    );
  }

  _NodeEval _evalCompound(
    CompoundRule rule,
    TaskEvaluationInput input,
    DateTime cacheReferenceUtc,
    DateTime evalUtc,
    LocalDateTimeParts evalLocal,
    bool negated,
  ) {
    final childResults = [
      for (final c in rule.children)
        _evaluateNode(
          node: c,
          input: input,
          cacheReferenceUtc: cacheReferenceUtc,
          evalUtc: evalUtc,
          evalLocal: evalLocal,
          negated: false,
        ),
    ];

    final allDiagnostics = [
      for (final r in childResults) ...r.diagnostics,
    ];
    final nextDueDates = childResults
        .map((r) => r.nextDueDate)
        .whereType<CalendarDate>()
        .toList();
    nextDueDates.sort();
    final primaryDue = nextDueDates.isEmpty
        ? null
        : (rule.logic == CompoundLogic.all
            ? nextDueDates.last
            : nextDueDates.first);

    bool rawMet;
    bool isStale;
    if (rule.logic == CompoundLogic.all) {
      final hasDefiniteFalse =
          childResults.any((r) => !r.isMet && !r.isStale);
      isStale = !hasDefiniteFalse && childResults.any((r) => r.isStale);
      rawMet = !isStale && childResults.every((r) => r.isMet);
    } else {
      final hasTrue = childResults.any((r) => r.isMet);
      isStale = !hasTrue && childResults.any((r) => r.isStale);
      rawMet = hasTrue;
    }

    final isMet = isStale ? false : (negated ? !rawMet : rawMet);
    final inHyst = childResults.any((r) => r.inHysteresisBand);

    final summaryParts = childResults
        .where((r) => isMet ? r.isMet : !r.isMet)
        .map((r) => r.summaryText)
        .toList();
    final summary = summaryParts.isNotEmpty
        ? summaryParts.join(' · ')
        : childResults.map((r) => r.summaryText).join(' · ');

    return _NodeEval(
      isMet: isMet,
      isStale: isStale,
      inHysteresisBand: inHyst,
      nextDueDate: primaryDue,
      summaryText: summary,
      diagnostics: allDiagnostics,
    );
  }

  List<ProjectedTrigger> _projectLookahead({
    required TaskEvaluationInput input,
    required DateTime nowUtc,
  }) {
    if (input.rule.requiresGeofence) {
      // Geofence arrival times cannot be predicted on a calendar timeline.
      return const [];
    }

    // Fast exact projection when root is a standalone IntervalRule.
    if (input.rule case IntervalRule interval) {
      final anchorUtc =
          input.latestResetRecord?.occurredAtUtc ?? input.createdAtUtc;
      final anchorLocal = _tz.toLocal(anchorUtc, input.ianaTimezone);
      final dueDate = switch (interval.intervalUnit) {
        IntervalUnit.days => anchorLocal.date.addDays(interval.intervalValue),
        IntervalUnit.weeks => anchorLocal.date.addWeeks(interval.intervalValue),
        IntervalUnit.months => anchorLocal.date.addMonths(interval.intervalValue),
        IntervalUnit.years => anchorLocal.date.addYears(interval.intervalValue),
      };
      final rawDueUtc = _tz.toUtc(
        dueDate,
        input.notifyHour,
        input.notifyMinute,
        input.ianaTimezone,
      );
      final adjustedUtc = QuietHoursAdjuster.adjust(
        utcInstant: rawDueUtc.isBefore(nowUtc) ? nowUtc : rawDueUtc,
        ianaTimezone: input.ianaTimezone,
        config: input.quietHours,
        tz: _tz,
        preferredHour: input.notifyHour,
        preferredMinute: input.notifyMinute,
      );
      return [
        ProjectedTrigger(
          triggerAtUtc: adjustedUtc,
          reason: 'Interval due (${dueDate.toIsoString()})',
          isForecastDerived: false,
        ),
      ];
    }

    // For weather/compound/season rules, scan candidate slots across the next
    // 7 days (every 3 hours) against cached forecasts so iOS/Android
    // pre-schedule forecast-derived triggers reliably.
    final projections = <ProjectedTrigger>[];
    final maxHorizon = nowUtc.add(const Duration(days: 7));

    // Step across 3h intervals for 7 days to locate the first future breach.
    var scan = nowUtc;
    while (!scan.isAfter(maxHorizon)) {
      final scanLocal = _tz.toLocal(scan, input.ianaTimezone);
      final res = _evaluateNode(
        node: input.rule,
        input: input,
        cacheReferenceUtc: nowUtc,
        evalUtc: scan,
        evalLocal: scanLocal,
        negated: false,
      );
      if (res.isMet && !res.isStale) {
        final adjusted = QuietHoursAdjuster.adjust(
          utcInstant: scan,
          ianaTimezone: input.ianaTimezone,
          config: input.quietHours,
          tz: _tz,
          preferredHour: input.notifyHour,
          preferredMinute: input.notifyMinute,
        );
        projections.add(
          ProjectedTrigger(
            triggerAtUtc: adjusted,
            reason: res.summaryText,
            isForecastDerived: input.rule.requiresWeather,
          ),
        );
        break;
      }
      scan = scan.add(const Duration(hours: 3));
    }

    return projections;
  }

  ({List<double> values, DateTime windowStartUtc})? _extractWeatherSamples({
    required WeatherThresholdRule rule,
    required WeatherWindow weather,
    required DateTime evalUtc,
    required LocalDateTimeParts evalLocal,
    required String ianaTimezone,
  }) {
    switch (rule.windowScope) {
      case WeatherWindowScope.pastDays:
        final values = <double>[];
        for (var i = rule.windowDuration - 1; i >= 0; i--) {
          final date = evalLocal.date.addDays(-i);
          final rec = weather.dailyFor(date);
          if (rec == null) return null;
          values.add(rec.valueForMetric(rule.metric));
        }
        return (
          values: values,
          windowStartUtc: _tz.toUtc(
            evalLocal.date,
            0,
            0,
            ianaTimezone,
          ),
        );

      case WeatherWindowScope.nextDays:
        final values = <double>[];
        for (var i = 0; i < rule.windowDuration; i++) {
          final date = evalLocal.date.addDays(i);
          final rec = weather.dailyFor(date);
          if (rec == null) return null;
          values.add(rec.valueForMetric(rule.metric));
        }
        return (
          values: values,
          windowStartUtc: _tz.toUtc(evalLocal.date, 0, 0, ianaTimezone),
        );

      case WeatherWindowScope.nextHours:
        final horizon = evalUtc.add(Duration(hours: rule.windowDuration));
        final hours = weather.hourlyRecords
            .where((h) =>
                !h.timestampUtc.isBefore(evalUtc) &&
                !h.timestampUtc.isAfter(horizon))
            .toList();
        if (hours.isEmpty) return null;
        return (
          values: hours.map((h) => h.valueForMetric(rule.metric)).toList(),
          windowStartUtc: evalUtc,
        );

      case WeatherWindowScope.tonightOvernight:
        // Overnight starts at 18:00 on evalLocal.date (or previous day if
        // currently 00:00..07:59) through 08:00 the following morning.
        final anchorNightDate = evalLocal.hour < 8
            ? evalLocal.date.addDays(-1)
            : evalLocal.date;
        final morningDate = anchorNightDate.addDays(1);
        final windowStartUtc = _tz.toUtc(anchorNightDate, 18, 0, ianaTimezone);
        final windowEndUtc = _tz.toUtc(morningDate, 8, 0, ianaTimezone);

        final overnightHours = weather.hourlyRecords
            .where((h) =>
                !h.timestampUtc.isBefore(windowStartUtc) &&
                !h.timestampUtc.isAfter(windowEndUtc))
            .toList();

        if (overnightHours.isNotEmpty) {
          return (
            values: overnightHours
                .map((h) => h.valueForMetric(rule.metric))
                .toList(),
            windowStartUtc: windowStartUtc,
          );
        }

        final morningDaily = weather.dailyFor(morningDate);
        if (morningDaily == null) return null;
        return (
          values: [morningDaily.valueForMetric(rule.metric)],
          windowStartUtc: windowStartUtc,
        );
    }
  }

  bool _compare(double value, ComparisonOperator op, double threshold) =>
      switch (op) {
        ComparisonOperator.lt => value < threshold,
        ComparisonOperator.lte => value <= threshold,
        ComparisonOperator.gt => value > threshold,
        ComparisonOperator.gte => value >= threshold,
      };

  bool _withinHysteresis(
    double value,
    ComparisonOperator op,
    double threshold,
    double margin,
  ) =>
      switch (op) {
        ComparisonOperator.lt ||
        ComparisonOperator.lte =>
          value <= threshold + margin,
        ComparisonOperator.gt ||
        ComparisonOperator.gte =>
          value >= threshold - margin,
      };

  String _opSymbol(ComparisonOperator op) => switch (op) {
        ComparisonOperator.lt => '<',
        ComparisonOperator.lte => '≤',
        ComparisonOperator.gt => '>',
        ComparisonOperator.gte => '≥',
      };

  String _unitForMetric(WeatherMetric m) => switch (m) {
        WeatherMetric.minTempC ||
        WeatherMetric.maxTempC ||
        WeatherMetric.avgTempC =>
          '°C',
        WeatherMetric.precipitationSumMm => 'mm',
        WeatherMetric.precipitationProbMaxPct ||
        WeatherMetric.humidityMinPct ||
        WeatherMetric.humidityMaxPct =>
          '%',
        WeatherMetric.windSpeedMaxKmh || WeatherMetric.windGustMaxKmh => 'km/h',
      };

  String _metricLabel(WeatherMetric m) => switch (m) {
        WeatherMetric.minTempC => 'Minimum temperature',
        WeatherMetric.maxTempC => 'Maximum temperature',
        WeatherMetric.avgTempC => 'Average temperature',
        WeatherMetric.precipitationSumMm => 'Total precipitation',
        WeatherMetric.precipitationProbMaxPct => 'Rain probability',
        WeatherMetric.windSpeedMaxKmh => 'Wind speed',
        WeatherMetric.windGustMaxKmh => 'Wind gusts',
        WeatherMetric.humidityMinPct => 'Minimum humidity',
        WeatherMetric.humidityMaxPct => 'Maximum humidity',
      };
}

final class _NodeEval {
  const _NodeEval({
    required this.isMet,
    required this.isStale,
    required this.inHysteresisBand,
    required this.summaryText,
    required this.diagnostics,
    this.nextDueDate,
  });

  final bool isMet;
  final bool isStale;
  final bool inHysteresisBand;
  final CalendarDate? nextDueDate;
  final String summaryText;
  final List<ClauseDiagnostic> diagnostics;
}
