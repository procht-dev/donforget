import 'package:rule_engine/rule_engine.dart';
import 'package:test/test.dart';

void main() {
  group('IntervalEvaluator & CalendarDate', () {
    test('Change water filter 2 months after last changed + month clamping', () {
      final createdUtc = DateTime.utc(2026, 12, 31, 10, 0);
      final tz = FixedOffsetTimeZoneConverter();
      final clock = FakeClock(DateTime.utc(2027, 2, 27, 8, 0));
      final evaluator = RuleEvaluator(clock: clock, timeZoneConverter: tz);

      final task = TaskEvaluationInput(
        taskId: 'filter-1',
        title: 'Change water filter',
        createdAtUtc: createdUtc,
        notifyHour: 8,
        notifyMinute: 0,
        rule: const IntervalRule(
          intervalValue: 2,
          intervalUnit: IntervalUnit.months,
        ),
      );

      // Dec 31 + 2 months -> Feb 28 (2027 non-leap year). Not due on Feb 27.
      final feb27 = evaluator.evaluate(task);
      expect(feb27.status, RuleStatus.watching);
      expect(feb27.nextDueDate, CalendarDate(2027, 2, 28));
      expect(feb27.shouldNotifyNow, isFalse);

      // Advance to Feb 28 08:00 UTC -> due today!
      clock.setNowUtc(DateTime.utc(2027, 2, 28, 8, 0));
      final feb28 = evaluator.evaluate(task);
      expect(feb28.status, RuleStatus.dueNow);
      expect(feb28.shouldNotifyNow, isTrue);

      // Mark done on Feb 28 -> next due becomes Apr 28!
      final afterDone = evaluator.evaluate(
        TaskEvaluationInput(
          taskId: task.taskId,
          title: task.title,
          createdAtUtc: createdUtc,
          notifyHour: 8,
          notifyMinute: 0,
          rule: task.rule,
          completions: [
            CompletionRecord(
              id: 'c1',
              actionType: CompletionActionType.completed,
              occurredAtUtc: DateTime.utc(2027, 2, 28, 9, 30),
              localDate: CalendarDate(2027, 2, 28),
            ),
          ],
          priorState: feb28.nextLatchState,
        ),
      );
      expect(afterDone.status, RuleStatus.watching);
      expect(afterDone.nextDueDate, CalendarDate(2027, 4, 28));
    });

    test('Change car air filter every 2 years handles leap day clamping', () {
      final tz = FixedOffsetTimeZoneConverter();
      final clock = FakeClock(DateTime.utc(2026, 2, 27, 9, 0));
      final evaluator = RuleEvaluator(clock: clock, timeZoneConverter: tz);

      final task = TaskEvaluationInput(
        taskId: 'car-filter',
        title: 'Change car engine air filter',
        createdAtUtc: DateTime.utc(2024, 1, 1, 8, 0),
        rule: const IntervalRule(
          intervalValue: 2,
          intervalUnit: IntervalUnit.years,
        ),
        completions: [
          CompletionRecord(
            id: 'leap-done',
            actionType: CompletionActionType.completed,
            occurredAtUtc: DateTime.utc(2024, 2, 29, 14, 0),
            localDate: CalendarDate(2024, 2, 29),
          ),
        ],
      );

      // 2024-02-29 + 2 years -> 2026-02-28 (2026 is non-leap).
      final beforeDue = evaluator.evaluate(task);
      expect(beforeDue.status, RuleStatus.watching);
      expect(beforeDue.nextDueDate, CalendarDate(2026, 2, 28));

      clock.setNowUtc(DateTime.utc(2026, 2, 28, 8, 0));
      final onDue = evaluator.evaluate(task);
      expect(onDue.status, RuleStatus.dueNow);
    });

    test('Voided undo completion restores prior due status; snooze defers', () {
      final tz = FixedOffsetTimeZoneConverter();
      final clock = FakeClock(DateTime.utc(2026, 12, 10, 9, 0));
      final evaluator = RuleEvaluator(clock: clock, timeZoneConverter: tz);

      final taskVoided = TaskEvaluationInput(
        taskId: 't-undo',
        title: 'Check tire pressure',
        createdAtUtc: DateTime.utc(2026, 12, 1, 8, 0),
        rule: const IntervalRule(
          intervalValue: 7,
          intervalUnit: IntervalUnit.days,
        ),
        completions: [
          CompletionRecord(
            id: 'c-undo',
            actionType: CompletionActionType.completed,
            occurredAtUtc: DateTime.utc(2026, 12, 10, 8, 30),
            localDate: CalendarDate(2026, 12, 10),
            isVoided: true,
          ),
        ],
      );
      expect(evaluator.evaluate(taskVoided).status, RuleStatus.dueNow);

      final snoozed = TaskEvaluationInput(
        taskId: 't-undo',
        title: 'Check tire pressure',
        createdAtUtc: DateTime.utc(2026, 12, 1, 8, 0),
        rule: taskVoided.rule,
        snoozedUntilUtc: DateTime.utc(2026, 12, 11, 8, 0),
      );
      final snoozeRes = evaluator.evaluate(snoozed);
      expect(snoozeRes.status, RuleStatus.snoozed);
      expect(snoozeRes.shouldNotifyNow, isFalse);
    });

    test('Timezone shift re-anchors local calendar due date accurately', () {
      final tz = FixedOffsetTimeZoneConverter({
        'America/New_York': const Duration(hours: -5),
        'Asia/Singapore': const Duration(hours: 8),
      });
      final clock = FakeClock(DateTime.utc(2026, 12, 8, 0, 30));
      final evaluator = RuleEvaluator(clock: clock, timeZoneConverter: tz);

      // Completed Dec 7 09:00 NY (14:00 UTC); 1-day interval -> Dec 8 08:00 local.
      final nyTask = TaskEvaluationInput(
        taskId: 'tz-1',
        title: 'Daily task',
        createdAtUtc: DateTime.utc(2026, 12, 1, 14, 0),
        ianaTimezone: 'America/New_York',
        rule: const IntervalRule(
          intervalValue: 1,
          intervalUnit: IntervalUnit.days,
        ),
        completions: [
          CompletionRecord(
            id: 'c1',
            actionType: CompletionActionType.completed,
            occurredAtUtc: DateTime.utc(2026, 12, 7, 14, 0),
            localDate: CalendarDate(2026, 12, 7),
          ),
        ],
      );

      // At 2026-12-08 00:30 UTC: it is Dec 7 19:30 in NY (not due),
      // but Dec 8 08:30 in Singapore (already due!).
      expect(evaluator.evaluate(nyTask).status, RuleStatus.watching);

      final sgTask = TaskEvaluationInput(
        taskId: nyTask.taskId,
        title: nyTask.title,
        createdAtUtc: nyTask.createdAtUtc,
        ianaTimezone: 'Asia/Singapore',
        rule: nyTask.rule,
        completions: nyTask.completions,
      );
      expect(evaluator.evaluate(sgTask).status, RuleStatus.dueNow);
    });
  });

  group('TriggerRule JSON AST roundtrip & validation', () {
    test('Roundtrips complex compound AST with NOT, season, geofence & weather', () {
      const rule = CompoundRule(
        logic: CompoundLogic.all,
        children: [
          GeofenceProximityRule(
            zoneId: 'shop-1',
            zoneName: 'Hardware Store',
            triggerMode: GeofenceTriggerMode.insideOrDwell,
            minDwellSeconds: 90,
          ),
          NotRule(
            child: TimeContextWindowRule(
              daysOfWeek: [1, 2, 3, 4, 5],
              startMinutesSinceMidnight: 450,
              endMinutesSinceMidnight: 570,
              label: 'Way to work',
            ),
          ),
          SeasonWindowRule(seasonPreset: SeasonPreset.spring),
        ],
      );

      expect(rule.validate(), isEmpty);
      expect(rule.requiresGeofence, isTrue);
      expect(rule.requiresWeather, isFalse);

      final encoded = rule.toJson();
      final decoded = TriggerRule.fromJson(encoded);
      expect(decoded.toJson(), equals(encoded));
      expect(RuleFormatter.format(decoded), contains('Hardware Store'));
      expect(RuleFormatter.format(decoded), contains('Way to work'));
    });

    test('Rejects invalid rule configurations', () {
      const badInterval = IntervalRule(
        intervalValue: 0,
        intervalUnit: IntervalUnit.days,
      );
      expect(badInterval.validate(), isNotEmpty);

      const badDrySpell = DrySpellStreakRule(consecutiveDays: 20);
      expect(badDrySpell.validate(), isNotEmpty);
    });
  });
}
