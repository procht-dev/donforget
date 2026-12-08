import 'package:rule_engine/rule_engine.dart';
import 'package:test/test.dart';

void main() {
  group('Season, QuietHours, and CalendarDate edge cases', () {
    test('Custom wrap-around season window (Nov 15 to Feb 15) handles year boundary', () {
      const winterRule = SeasonWindowRule(
        seasonPreset: SeasonPreset.custom,
        startMonth: 11,
        startDay: 15,
        endMonth: 2,
        endDay: 15,
      );

      expect(winterRule.validate(), isEmpty);
      expect(
        winterRule.containsDate(CalendarDate(2026, 11, 14), Hemisphere.north),
        isFalse,
      );
      expect(
        winterRule.containsDate(CalendarDate(2026, 11, 15), Hemisphere.north),
        isTrue,
      );
      expect(
        winterRule.containsDate(CalendarDate(2026, 12, 31), Hemisphere.north),
        isTrue,
      );
      expect(
        winterRule.containsDate(CalendarDate(2027, 1, 1), Hemisphere.north),
        isTrue,
      );
      expect(
        winterRule.containsDate(CalendarDate(2027, 2, 15), Hemisphere.north),
        isTrue,
      );
      expect(
        winterRule.containsDate(CalendarDate(2027, 2, 16), Hemisphere.north),
        isFalse,
      );
    });

    test('QuietHoursAdjuster shifts overnight alerts cleanly to morning preference', () {
      final tz = FixedOffsetTimeZoneConverter({
        'America/Los_Angeles': const Duration(hours: -8),
      });
      const quiet = QuietHoursConfig(
        enabled: true,
        startMinutesSinceMidnight: 21 * 60, // 21:00
        endMinutesSinceMidnight: 7 * 60 + 30, // 07:30
      );

      // 22:15 local on Dec 7 -> 06:15 UTC on Dec 8.
      final lateNightUtc = DateTime.utc(2026, 12, 8, 6, 15);
      final shifted = QuietHoursAdjuster.adjust(
        utcInstant: lateNightUtc,
        ianaTimezone: 'America/Los_Angeles',
        config: quiet,
        tz: tz,
        preferredHour: 8,
        preferredMinute: 0,
      );

      // Should shift to Dec 8 08:00 PST (16:00 UTC).
      expect(shifted, DateTime.utc(2026, 12, 8, 16, 0));

      // 14:00 local -> unchanged.
      final daytimeUtc = DateTime.utc(2026, 12, 7, 22, 0);
      expect(
        QuietHoursAdjuster.adjust(
          utcInstant: daytimeUtc,
          ianaTimezone: 'America/Los_Angeles',
          config: quiet,
          tz: tz,
          preferredHour: 8,
          preferredMinute: 0,
        ),
        daytimeUtc,
      );
    });

    test('Cooldown suppression vs completion reset after cooldown', () {
      final clock = FakeClock(DateTime.utc(2026, 12, 7, 10, 0));
      final evaluator = RuleEvaluator(clock: clock);

      const rule = DrySpellStreakRule(
        consecutiveDays: 2,
        resetOnTaskCompletion: false,
      );
      final weather = WeatherWindow(
        locationId: 'home',
        ianaTimezone: 'UTC',
        hemisphere: Hemisphere.north,
        fetchedAtUtc: clock.nowUtc(),
        dailyRecords: [
          DailyWeatherRecord(
            localDate: CalendarDate(2026, 12, 5),
            isForecast: false,
            tempMinC: 10,
            tempMaxC: 20,
            tempAvgC: 15,
            precipSumMm: 0,
            precipProbMaxPct: 0,
            windSpeedMaxKmh: 5,
            windGustMaxKmh: 10,
            humidityMinPct: 40,
            humidityMaxPct: 60,
          ),
          DailyWeatherRecord(
            localDate: CalendarDate(2026, 12, 6),
            isForecast: false,
            tempMinC: 10,
            tempMaxC: 20,
            tempAvgC: 15,
            precipSumMm: 0,
            precipProbMaxPct: 0,
            windSpeedMaxKmh: 5,
            windGustMaxKmh: 10,
            humidityMinPct: 40,
            humidityMaxPct: 60,
          ),
        ],
        hourlyRecords: const [],
      );

      final first = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'd1',
          title: 'Dry task',
          createdAtUtc: DateTime.utc(2026, 12, 1),
          cooldownHours: 24,
          rule: rule,
          weather: weather,
        ),
      );
      expect(first.shouldNotifyNow, isTrue);

      // 4h later with unlatched state simulated but cooldown active -> cooldown suppresses!
      clock.advance(const Duration(hours: 4));
      final cooled = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: 'd1',
          title: 'Dry task',
          createdAtUtc: DateTime.utc(2026, 12, 1),
          cooldownHours: 24,
          rule: rule,
          weather: weather,
          priorState: RuleEvaluationStateSnapshot(
            isConditionLatched: false,
            lastNotifiedAtUtc: first.evaluatedAtUtc,
          ),
        ),
      );
      expect(cooled.shouldNotifyNow, isFalse);
      expect(
        cooled.suppressionReason,
        NotificationSuppressionReason.cooldownActive,
      );
    });
  });
}
