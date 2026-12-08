import 'package:rule_engine/rule_engine.dart';
import 'package:test/test.dart';

DailyWeatherRecord _day(
  CalendarDate date, {
  double minTempC = 12,
  double maxTempC = 22,
  double avgTempC = 17,
  double precipMm = 0,
  bool isForecast = false,
}) {
  return DailyWeatherRecord(
    localDate: date,
    isForecast: isForecast,
    tempMinC: minTempC,
    tempMaxC: maxTempC,
    tempAvgC: avgTempC,
    precipSumMm: precipMm,
    precipProbMaxPct: precipMm > 0 ? 70 : 10,
    windSpeedMaxKmh: 12,
    windGustMaxKmh: 20,
    humidityMinPct: 40,
    humidityMaxPct: 75,
  );
}

void main() {
  group('Weather, Dry Spell & Seasonal Gating scenarios', () {
    test('Scenario 1: Water garden after 3 consecutive dry days (trace rain safe, reset on done)', () {
      final nowUtc = DateTime.utc(2026, 6, 10, 8, 0);
      final clock = FakeClock(nowUtc);
      final evaluator = RuleEvaluator(clock: clock);

      // Jun 7 = 0.0mm, Jun 8 = 0.3mm (trace dew <= 1.0mm), Jun 9 = 0.0mm.
      final weatherDry = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: nowUtc.subtract(const Duration(hours: 2)),
        dailyRecords: [
          _day(CalendarDate(2026, 6, 6), precipMm: 12.0),
          _day(CalendarDate(2026, 6, 7), precipMm: 0.0),
          _day(CalendarDate(2026, 6, 8), precipMm: 0.3),
          _day(CalendarDate(2026, 6, 9), precipMm: 0.0),
          _day(CalendarDate(2026, 6, 10), precipMm: 0.0, isForecast: true),
        ],
        hourlyRecords: const [],
      );

      final task = TaskEvaluationInput(
        taskId: 'garden',
        title: 'Water the garden',
        createdAtUtc: DateTime.utc(2026, 5, 1, 8, 0),
        rule: const DrySpellStreakRule(
          consecutiveDays: 3,
          maxDailyPrecipitationMm: 1.0,
          resetOnTaskCompletion: true,
        ),
        weather: weatherDry,
      );

      final dueRes = evaluator.evaluate(task);
      expect(dueRes.status, RuleStatus.dueNow);
      expect(dueRes.shouldNotifyNow, isTrue);

      // Completing on Jun 10 resets dry spell streak to 0 even though Jun 7-9 were dry.
      final afterWatered = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: task.taskId,
          title: task.title,
          createdAtUtc: task.createdAtUtc,
          rule: task.rule,
          weather: weatherDry,
          completions: [
            CompletionRecord(
              id: 'w1',
              actionType: CompletionActionType.completed,
              occurredAtUtc: DateTime.utc(2026, 6, 10, 9, 0),
              localDate: CalendarDate(2026, 6, 10),
            ),
          ],
          priorState: dueRes.nextLatchState,
        ),
      );
      expect(afterWatered.status, RuleStatus.watching);

      // 3.5 mm rain on Jun 8 breaks the 3-day dry streak.
      final weatherRained = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: nowUtc.subtract(const Duration(hours: 1)),
        dailyRecords: [
          _day(CalendarDate(2026, 6, 7), precipMm: 0.0),
          _day(CalendarDate(2026, 6, 8), precipMm: 3.5),
          _day(CalendarDate(2026, 6, 9), precipMm: 0.0),
        ],
        hourlyRecords: const [],
      );
      final brokenRes = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: task.taskId,
          title: task.title,
          createdAtUtc: task.createdAtUtc,
          rule: task.rule,
          weather: weatherRained,
        ),
      );
      expect(brokenRes.status, RuleStatus.watching);
      expect(brokenRes.explanationText, contains('Day 1 of 3'));
    });

    test('Missing or >48h expired weather yields STALE_WEATHER, never 0 mm', () {
      final nowUtc = DateTime.utc(2026, 6, 10, 8, 0);
      final clock = FakeClock(nowUtc);
      final evaluator = RuleEvaluator(clock: clock);

      // Missing Jun 8 record in cache!
      final gappedWeather = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: nowUtc.subtract(const Duration(hours: 2)),
        dailyRecords: [
          _day(CalendarDate(2026, 6, 7), precipMm: 0.0),
          _day(CalendarDate(2026, 6, 9), precipMm: 0.0),
        ],
        hourlyRecords: const [],
      );

      final res = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'garden',
          title: 'Water the garden',
          createdAtUtc: DateTime.utc(2026, 5, 1, 8, 0),
          rule: const DrySpellStreakRule(consecutiveDays: 3),
          weather: gappedWeather,
        ),
      );
      expect(res.status, RuleStatus.staleWeather);
      expect(res.shouldNotifyNow, isFalse);

      // Cache fetched 60 hours ago (>48h TTL).
      final expiredWeather = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: nowUtc.subtract(const Duration(hours: 60)),
        dailyRecords: [
          _day(CalendarDate(2026, 6, 7), precipMm: 0.0),
          _day(CalendarDate(2026, 6, 8), precipMm: 0.0),
          _day(CalendarDate(2026, 6, 9), precipMm: 0.0),
        ],
        hourlyRecords: const [],
      );
      final expiredRes = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'garden',
          title: 'Water the garden',
          createdAtUtc: DateTime.utc(2026, 5, 1, 8, 0),
          rule: const DrySpellStreakRule(consecutiveDays: 3),
          weather: expiredWeather,
        ),
      );
      expect(expiredRes.status, RuleStatus.staleWeather);
      expect(expiredRes.shouldNotifyNow, isFalse);
    });

    test('Scenario 6: Cover seedlings on overnight frost DURING SPRING (12h lead)', () {
      // April 10 at 10:00 AM -> overnight window starts at 18:00 (8h away <= 12h lead!).
      final springMorning = DateTime.utc(2026, 4, 10, 10, 0);
      final clock = FakeClock(springMorning);
      final evaluator = RuleEvaluator(clock: clock);

      final frostWeather = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: springMorning.subtract(const Duration(hours: 1)),
        dailyRecords: [
          _day(CalendarDate(2026, 4, 10), minTempC: 6, isForecast: true),
          _day(CalendarDate(2026, 4, 11), minTempC: -1.0, isForecast: true),
        ],
        hourlyRecords: [
          HourlyWeatherRecord(
            timestampUtc: DateTime.utc(2026, 4, 10, 20, 0),
            localDate: CalendarDate(2026, 4, 10),
            localHour: 20,
            isForecast: true,
            tempC: 3.0,
            precipMm: 0,
            precipProbPct: 0,
            windSpeedKmh: 5,
            windGustKmh: 8,
            humidityPct: 70,
          ),
          HourlyWeatherRecord(
            timestampUtc: DateTime.utc(2026, 4, 11, 4, 0),
            localDate: CalendarDate(2026, 4, 11),
            localHour: 4,
            isForecast: true,
            tempC: -1.5,
            precipMm: 0,
            precipProbPct: 0,
            windSpeedKmh: 4,
            windGustKmh: 6,
            humidityPct: 85,
          ),
        ],
      );

      const springFrostRule = CompoundRule(
        logic: CompoundLogic.all,
        children: [
          SeasonWindowRule(seasonPreset: SeasonPreset.spring),
          WeatherThresholdRule(
            metric: WeatherMetric.minTempC,
            operator: ComparisonOperator.lte,
            threshold: 1.0,
            hysteresisMargin: 1.5,
            windowScope: WeatherWindowScope.tonightOvernight,
            windowDuration: 1,
            aggregation: WeatherAggregation.min,
            leadTimeHours: 12,
          ),
        ],
      );

      // North hemisphere April -> inside spring -> DUE NOW at 10:00 (8h before 18:00).
      final northSpring = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'seedlings',
          title: 'Cover seedlings',
          createdAtUtc: DateTime.utc(2026, 3, 1, 8, 0),
          hemisphere: Hemisphere.north,
          rule: springFrostRule,
          weather: frostWeather,
        ),
      );
      expect(northSpring.status, RuleStatus.dueNow);
      expect(northSpring.shouldNotifyNow, isTrue);

      // Southern hemisphere in April is autumn -> suppressed!
      final southAutumn = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'seedlings',
          title: 'Cover seedlings',
          createdAtUtc: DateTime.utc(2026, 3, 1, 8, 0),
          hemisphere: Hemisphere.south,
          rule: springFrostRule,
          weather: frostWeather,
        ),
      );
      expect(southAutumn.status, RuleStatus.watching);
      expect(southAutumn.shouldNotifyNow, isFalse);
    });

    test('Scenario 3: Winterize swimming pool once a year when cold for 3 consecutive days', () {
      final novMorning = DateTime.utc(2026, 11, 15, 8, 0);
      final clock = FakeClock(novMorning);
      final evaluator = RuleEvaluator(clock: clock);

      const poolRule = CompoundRule(
        logic: CompoundLogic.all,
        children: [
          IntervalRule(intervalValue: 1, intervalUnit: IntervalUnit.years),
          SeasonWindowRule(seasonPreset: SeasonPreset.autumn),
          WeatherThresholdRule(
            metric: WeatherMetric.minTempC,
            operator: ComparisonOperator.lte,
            threshold: 5.0,
            windowScope: WeatherWindowScope.pastDays,
            windowDuration: 3,
            aggregation: WeatherAggregation.consecutiveDays,
          ),
        ],
      );

      final coldSnap = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: novMorning.subtract(const Duration(hours: 2)),
        dailyRecords: [
          _day(CalendarDate(2026, 11, 13), minTempC: 4.0),
          _day(CalendarDate(2026, 11, 14), minTempC: 2.5),
          _day(CalendarDate(2026, 11, 15), minTempC: 3.0),
        ],
        hourlyRecords: const [],
      );

      final task = TaskEvaluationInput(
        taskId: 'pool',
        title: 'Winterize swimming pool',
        createdAtUtc: DateTime.utc(2024, 10, 1, 8, 0),
        rule: poolRule,
        weather: coldSnap,
        completions: [
          CompletionRecord(
            id: 'p2025',
            actionType: CompletionActionType.completed,
            occurredAtUtc: DateTime.utc(2025, 11, 10, 10, 0),
            localDate: CalendarDate(2025, 11, 10),
          ),
        ],
      );

      final dueRes = evaluator.evaluate(task);
      expect(dueRes.status, RuleStatus.dueNow);
      expect(dueRes.shouldNotifyNow, isTrue);
    });
  });
}
