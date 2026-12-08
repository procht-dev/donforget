import 'package:rule_engine/rule_engine.dart';
import 'package:test/test.dart';

void main() {
  group('Geofence, Commute Suppression, Hysteresis & Lookahead', () {
    test('Scenario 5: Buy hardware item near shop, suppressed on way to work', () {
      // Monday morning 08:15 UTC -> inside Mon-Fri 07:30-09:30 commute!
      final clock = FakeClock(DateTime.utc(2026, 12, 7, 8, 15));
      final evaluator = RuleEvaluator(clock: clock);

      const shopErrandRule = CompoundRule(
        logic: CompoundLogic.all,
        children: [
          GeofenceProximityRule(
            zoneId: 'hardware-1',
            zoneName: 'Hardware Store',
            triggerMode: GeofenceTriggerMode.insideOrDwell,
            minDwellSeconds: 60,
          ),
          NotRule(
            child: TimeContextWindowRule(
              daysOfWeek: [1, 2, 3, 4, 5],
              startMinutesSinceMidnight: 7 * 60 + 30,
              endMinutesSinceMidnight: 9 * 60 + 30,
              label: 'Morning commute',
            ),
          ),
        ],
      );

      final nearShopWithDwell = GeofenceStateSnapshot({
        'hardware-1': GeofenceZoneState(
          zoneId: 'hardware-1',
          zoneName: 'Hardware Store',
          isInside: true,
          enteredAtUtc: DateTime.utc(2026, 12, 7, 8, 12),
          lastEventType: GeofenceEventType.dwell,
          lastEventAtUtc: DateTime.utc(2026, 12, 7, 8, 13),
          dwellReachedAtUtc: DateTime.utc(2026, 12, 7, 8, 13),
        ),
      });

      final commuteResult = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'buy-bolts',
          title: 'Buy M6 stainless bolts',
          createdAtUtc: DateTime.utc(2026, 12, 1, 8, 0),
          rule: shopErrandRule,
          geofences: nearShopWithDwell,
        ),
      );
      expect(commuteResult.status, RuleStatus.watching);
      expect(commuteResult.shouldNotifyNow, isFalse);

      // Same shop at 17:45 on Monday (outside commute window) -> DUE NOW!
      clock.setNowUtc(DateTime.utc(2026, 12, 7, 17, 45));
      final eveningNearShop = GeofenceStateSnapshot({
        'hardware-1': GeofenceZoneState(
          zoneId: 'hardware-1',
          zoneName: 'Hardware Store',
          isInside: true,
          enteredAtUtc: DateTime.utc(2026, 12, 7, 17, 43),
          lastEventType: GeofenceEventType.dwell,
          lastEventAtUtc: DateTime.utc(2026, 12, 7, 17, 44),
          dwellReachedAtUtc: DateTime.utc(2026, 12, 7, 17, 44),
        ),
      });
      final eveningResult = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'buy-bolts',
          title: 'Buy M6 stainless bolts',
          createdAtUtc: DateTime.utc(2026, 12, 1, 8, 0),
          rule: shopErrandRule,
          geofences: eveningNearShop,
        ),
      );
      expect(eveningResult.status, RuleStatus.dueNow);
      expect(eveningResult.shouldNotifyNow, isTrue);

      // Entering shop for only 20s (<60s dwell) does NOT trigger drive-by false alarm.
      final briefPass = GeofenceStateSnapshot({
        'hardware-1': GeofenceZoneState(
          zoneId: 'hardware-1',
          zoneName: 'Hardware Store',
          isInside: true,
          enteredAtUtc: DateTime.utc(2026, 12, 7, 17, 44, 40),
          lastEventType: GeofenceEventType.enter,
          lastEventAtUtc: DateTime.utc(2026, 12, 7, 17, 44, 40),
        ),
      });
      final driveByResult = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'buy-bolts',
          title: 'Buy M6 stainless bolts',
          createdAtUtc: DateTime.utc(2026, 12, 1, 8, 0),
          rule: shopErrandRule,
          geofences: briefPass,
        ),
      );
      expect(driveByResult.status, RuleStatus.watching);
    });

    test('Hysteresis prevents re-alerting when forecast oscillates inside deadband', () {
      final clock = FakeClock(DateTime.utc(2026, 4, 10, 10, 0));
      final evaluator = RuleEvaluator(clock: clock);

      const frostRule = WeatherThresholdRule(
        metric: WeatherMetric.minTempC,
        operator: ComparisonOperator.lte,
        threshold: 1.0,
        hysteresisMargin: 1.5, // Must warm > 2.5°C to unlatch!
        windowScope: WeatherWindowScope.nextHours,
        windowDuration: 12,
        aggregation: WeatherAggregation.min,
      );

      WeatherWindow w(double tempC) => WeatherWindow(
            locationId: 'home',
            ianaTimezone: 'UTC',
            hemisphere: Hemisphere.north,
            fetchedAtUtc: clock.nowUtc(),
            dailyRecords: const [],
            hourlyRecords: [
              HourlyWeatherRecord(
                timestampUtc: clock.nowUtc().add(const Duration(hours: 3)),
                localDate: CalendarDate(2026, 4, 10),
                localHour: 13,
                isForecast: true,
                tempC: tempC,
                precipMm: 0,
                precipProbPct: 0,
                windSpeedKmh: 5,
                windGustKmh: 8,
                humidityPct: 70,
              ),
            ],
          );

      // First breach at 0.5°C -> triggers notification & latches.
      final first = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'frost',
          title: 'Frost alert',
          createdAtUtc: DateTime.utc(2026, 3, 1),
          cooldownHours: 24,
          rule: frostRule,
          weather: w(0.5),
        ),
      );
      expect(first.shouldNotifyNow, isTrue);
      expect(first.nextLatchState.isConditionLatched, isTrue);

      // 6h later, temp rises slightly to 1.8°C (above 1.0°C, still <= 2.5°C deadband) -> remains latched!
      clock.advance(const Duration(hours: 6));
      final wobbleUp = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'frost',
          title: 'Frost alert',
          createdAtUtc: DateTime.utc(2026, 3, 1),
          cooldownHours: 24,
          rule: frostRule,
          weather: w(1.8),
          priorState: first.nextLatchState,
        ),
      );
      expect(wobbleUp.status, RuleStatus.watching);
      expect(wobbleUp.nextLatchState.isConditionLatched, isTrue);

      // 30h later (past cooldown), temp dips back to 0.8°C without ever exceeding 2.5°C -> STILL latched!
      clock.advance(const Duration(hours: 24));
      final wobbleDown = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'frost',
          title: 'Frost alert',
          createdAtUtc: DateTime.utc(2026, 3, 1),
          cooldownHours: 24,
          rule: frostRule,
          weather: w(0.8),
          priorState: wobbleUp.nextLatchState,
        ),
      );
      expect(wobbleDown.shouldNotifyNow, isFalse);
      expect(
        wobbleDown.suppressionReason,
        NotificationSuppressionReason.hysteresisLatched,
      );

      // Temp warms to 4.0°C (> 2.5°C release) -> unlatches!
      clock.advance(const Duration(hours: 6));
      final warmed = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'frost',
          title: 'Frost alert',
          createdAtUtc: DateTime.utc(2026, 3, 1),
          cooldownHours: 24,
          rule: frostRule,
          weather: w(4.0),
          priorState: wobbleDown.nextLatchState,
        ),
      );
      expect(warmed.nextLatchState.isConditionLatched, isFalse);

      // Subsequent frost drop during daytime (14:00) triggers cleanly again!
      clock.advance(const Duration(hours: 10));
      final rearmed = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'frost',
          title: 'Frost alert',
          createdAtUtc: DateTime.utc(2026, 3, 1),
          cooldownHours: 24,
          rule: frostRule,
          weather: w(0.5),
          priorState: warmed.nextLatchState,
        ),
      );
      expect(rearmed.shouldNotifyNow, isTrue);
    });

    test('7-day lookahead projects upcoming forecast trigger & respects quiet hours', () {
      final nowUtc = DateTime.utc(2026, 4, 10, 10, 0);
      final clock = FakeClock(nowUtc);
      final evaluator = RuleEvaluator(clock: clock);

      // Build contiguous hourly series from Apr 10 10:00 through Apr 14 12:00,
      // warm (10°C) until frost (0.0°C) hits on Apr 14 02:00 (inside quiet hours).
      final hourly = <HourlyWeatherRecord>[];
      for (var h = 0; h <= 98; h++) {
        final ts = nowUtc.add(Duration(hours: h));
        final isFrostSlot = ts.year == 2026 &&
            ts.month == 4 &&
            ts.day == 14 &&
            ts.hour == 2;
        hourly.add(
          HourlyWeatherRecord(
            timestampUtc: ts,
            localDate: CalendarDate(ts.year, ts.month, ts.day),
            localHour: ts.hour,
            isForecast: true,
            tempC: isFrostSlot ? 0.0 : 10.0,
            precipMm: 0,
            precipProbPct: 0,
            windSpeedKmh: 5,
            windGustKmh: 8,
            humidityPct: 70,
          ),
        );
      }

      final forecast = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: nowUtc,
        dailyRecords: const [],
        hourlyRecords: hourly,
      );

      final res = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'future-frost',
          title: 'Cover plants',
          createdAtUtc: DateTime.utc(2026, 3, 1),
          notifyHour: 8,
          notifyMinute: 0,
          rule: const WeatherThresholdRule(
            metric: WeatherMetric.minTempC,
            operator: ComparisonOperator.lte,
            threshold: 1.0,
            windowScope: WeatherWindowScope.nextHours,
            windowDuration: 6,
            aggregation: WeatherAggregation.min,
          ),
          weather: forecast,
        ),
      );

      expect(res.status, RuleStatus.upcomingForecast);
      expect(res.projectedTriggers, hasLength(1));
      expect(res.projectedTriggers.first.isForecastDerived, isTrue);
      // 02:00 quiet hours trigger shifts forward to 08:00 morning preference.
      expect(
        res.projectedTriggers.first.triggerAtUtc,
        DateTime.utc(2026, 4, 14, 8, 0),
      );
    });
  });
}
