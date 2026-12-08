import 'dart:convert';
import 'package:rule_engine/rule_engine.dart';
import 'package:test/test.dart';

void main() {
  group('Compound truth table & 7-day offline simulation', () {
    test('Compound ALL: >=5 days since watered AND <2 mm rain in last 3 days', () {
      final nowUtc = DateTime.utc(2026, 7, 10, 8, 0);
      final clock = FakeClock(nowUtc);
      final evaluator = RuleEvaluator(clock: clock);

      const rule = CompoundRule(
        logic: CompoundLogic.all,
        children: [
          IntervalRule(intervalValue: 5, intervalUnit: IntervalUnit.days),
          WeatherThresholdRule(
            metric: WeatherMetric.precipitationSumMm,
            operator: ComparisonOperator.lt,
            threshold: 2.0,
            windowScope: WeatherWindowScope.pastDays,
            windowDuration: 3,
            aggregation: WeatherAggregation.sum,
          ),
        ],
      );

      WeatherWindow makeRain(double day1, double day2, double day3) =>
          WeatherWindow(
            locationId: 'home',
            ianaTimezone: 'UTC',
            hemisphere: Hemisphere.north,
            fetchedAtUtc: clock.nowUtc().subtract(const Duration(hours: 2)),
            dailyRecords: [
              DailyWeatherRecord(
                localDate: CalendarDate(2026, 7, 8),
                isForecast: false,
                tempMinC: 16,
                tempMaxC: 26,
                tempAvgC: 21,
                precipSumMm: day1,
                precipProbMaxPct: 10,
                windSpeedMaxKmh: 10,
                windGustMaxKmh: 16,
                humidityMinPct: 40,
                humidityMaxPct: 75,
              ),
              DailyWeatherRecord(
                localDate: CalendarDate(2026, 7, 9),
                isForecast: false,
                tempMinC: 16,
                tempMaxC: 26,
                tempAvgC: 21,
                precipSumMm: day2,
                precipProbMaxPct: 10,
                windSpeedMaxKmh: 10,
                windGustMaxKmh: 16,
                humidityMinPct: 40,
                humidityMaxPct: 75,
              ),
              DailyWeatherRecord(
                localDate: CalendarDate(2026, 7, 10),
                isForecast: true,
                tempMinC: 16,
                tempMaxC: 26,
                tempAvgC: 21,
                precipSumMm: day3,
                precipProbMaxPct: 10,
                windSpeedMaxKmh: 10,
                windGustMaxKmh: 16,
                humidityMinPct: 40,
                humidityMaxPct: 75,
              ),
            ],
            hourlyRecords: const [],
          );

      // Case 1: Only 3 days since watered (interval false) + weather missing -> WATCHING (not alarming stale!)
      final earlyRes = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'tomatoes',
          title: 'Water tomatoes',
          createdAtUtc: DateTime.utc(2026, 6, 1),
          rule: rule,
          completions: [
            CompletionRecord(
              id: 'c1',
              actionType: CompletionActionType.completed,
              occurredAtUtc: DateTime.utc(2026, 7, 7, 8, 0),
              localDate: CalendarDate(2026, 7, 7),
            ),
          ],
          weather: const WeatherWindow.empty(),
        ),
      );
      expect(earlyRes.status, RuleStatus.watching);

      // Case 2: 6 days since watered + 4.5 mm rain -> WATCHING (rain kept garden wet)
      final rainedRes = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'tomatoes',
          title: 'Water tomatoes',
          createdAtUtc: DateTime.utc(2026, 6, 1),
          rule: rule,
          completions: [
            CompletionRecord(
              id: 'c1',
              actionType: CompletionActionType.completed,
              occurredAtUtc: DateTime.utc(2026, 7, 4, 8, 0),
              localDate: CalendarDate(2026, 7, 4),
            ),
          ],
          weather: makeRain(0.0, 4.5, 0.0),
        ),
      );
      expect(rainedRes.status, RuleStatus.watching);

      // Case 3: 6 days since watered + 0.8 mm total rain -> DUE NOW!
      final dueRes = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'tomatoes',
          title: 'Water tomatoes',
          createdAtUtc: DateTime.utc(2026, 6, 1),
          rule: rule,
          completions: [
            CompletionRecord(
              id: 'c1',
              actionType: CompletionActionType.completed,
              occurredAtUtc: DateTime.utc(2026, 7, 4, 8, 0),
              localDate: CalendarDate(2026, 7, 4),
            ),
          ],
          weather: makeRain(0.4, 0.4, 0.0),
        ),
      );
      expect(dueRes.status, RuleStatus.dueNow);
      expect(dueRes.shouldNotifyNow, isTrue);
      expect(dueRes.clauseDiagnostics, hasLength(2));

      // Case 4: Interval met + 7-day offline weather -> STALE_WEATHER!
      clock.advance(const Duration(days: 7));
      final staleRes = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'tomatoes',
          title: 'Water tomatoes',
          createdAtUtc: DateTime.utc(2026, 6, 1),
          rule: rule,
          completions: [
            CompletionRecord(
              id: 'c1',
              actionType: CompletionActionType.completed,
              occurredAtUtc: DateTime.utc(2026, 7, 4, 8, 0),
              localDate: CalendarDate(2026, 7, 4),
            ),
          ],
          weather: makeRain(0.4, 0.4, 0.0),
        ),
      );
      expect(staleRes.status, RuleStatus.staleWeather);
      expect(staleRes.shouldNotifyNow, isFalse);

      // Interval-only car task on the same 7-day offline clock STILL fires!
      final carRes = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'car-oil',
          title: 'Change car cabin filter',
          createdAtUtc: DateTime.utc(2025, 7, 15, 8, 0),
          rule: const IntervalRule(
            intervalValue: 1,
            intervalUnit: IntervalUnit.years,
          ),
        ),
      );
      expect(carRes.status, RuleStatus.dueNow);
      expect(carRes.shouldNotifyNow, isTrue);

      // JSON wire serialization check
      final raw = jsonDecode(jsonEncode(rule.toJson())) as Map<String, Object?>;
      expect(TriggerRule.fromJson(raw).toJson(), equals(rule.toJson()));
    });

    test('All 6 StarterTemplates validate, serialize, and compute CompletionStats', () {
      expect(StarterTemplates.all, hasLength(6));
      for (final tpl in StarterTemplates.all) {
        expect(tpl.rule.validate(), isEmpty, reason: tpl.id);
        final roundtrip = TriggerRule.fromJson(tpl.rule.toJson());
        expect(roundtrip.toJson(), equals(tpl.rule.toJson()), reason: tpl.id);
        expect(RuleFormatter.format(roundtrip), isNotEmpty, reason: tpl.id);
      }

      final stats = CompletionStats.compute([
        CompletionRecord(
          id: '1',
          actionType: CompletionActionType.completed,
          occurredAtUtc: DateTime.utc(2026, 6, 1, 8, 0),
          localDate: CalendarDate(2026, 6, 1),
        ),
        CompletionRecord(
          id: '2',
          actionType: CompletionActionType.skipped,
          occurredAtUtc: DateTime.utc(2026, 6, 4, 8, 0),
          localDate: CalendarDate(2026, 6, 4),
        ),
        CompletionRecord(
          id: '3',
          actionType: CompletionActionType.completed,
          occurredAtUtc: DateTime.utc(2026, 6, 11, 8, 0),
          localDate: CalendarDate(2026, 6, 11),
        ),
      ]);
      expect(stats.totalCompletions, 2);
      expect(stats.totalSkips, 1);
      expect(stats.averageIntervalDays, closeTo(10.0, 0.01));
      expect(stats.lastCompletedDate, CalendarDate(2026, 6, 11));
    });
  });
}
