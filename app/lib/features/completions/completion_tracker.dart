import 'package:drift/drift.dart';
import 'package:rule_engine/rule_engine.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/orchestration/evaluation_orchestrator.dart';

/// Manages append-only completion, skip, snooze, and 5-second undo operations
/// while keeping rule states and OS notifications synchronized atomically.
final class CompletionTracker {
  CompletionTracker({
    required this._db,
    required this._orchestrator,
    required TimeZoneConverter timeZoneConverter,
    Clock? clock,
  })  : _tz = timeZoneConverter,
        _clock = clock ?? const SystemClock();

  final AppDatabase _db;
  final EvaluationOrchestrator _orchestrator;
  final TimeZoneConverter _tz;
  final Clock _clock;
  static const _uuid = Uuid();

  Future<String> markDone(String taskId, {String? notes}) =>
      _recordAction(taskId: taskId, actionType: 'COMPLETED', notes: notes);

  Future<String> skipCycle(String taskId, {String? notes}) =>
      _recordAction(taskId: taskId, actionType: 'SKIPPED', notes: notes);

  Future<String> _recordAction({
    required String taskId,
    required String actionType,
    String? notes,
  }) async {
    final nowUtc = _clock.nowUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final bundle = await _db.loadTaskBundle(taskId);
    var tzName = 'UTC';
    if (bundle?.task.weatherLocationId != null) {
      final locs = await _db.loadWeatherLocations();
      final loc =
          locs.where((l) => l.id == bundle!.task.weatherLocationId).firstOrNull;
      if (loc != null) tzName = loc.ianaTimezone;
    }
    final local = _tz.toLocal(nowUtc, tzName);
    final logId = _uuid.v4();

    await _db.transaction(() async {
      await _db.insertCompletionLog(
        CompletionLogsCompanion.insert(
          id: logId,
          taskId: taskId,
          actionType: actionType,
          occurredAtUtc: nowMs,
          localDate: local.date.toIsoString(),
          ianaTimezone: tzName,
          notes: Value(notes),
          updatedAtUtc: nowMs,
        ),
      );
      await _db.setTaskSnooze(taskId, null, nowMs);
      // Clear any active condition latch on manual completion/skip so the next
      // real cycle arms cleanly.
      final existingState = bundle?.evaluationState;
      if (existingState != null) {
        await _db.upsertEvaluationState(
          RuleEvaluationStatesCompanion.insert(
            taskId: taskId,
            lastEvaluatedAtUtc: nowMs,
            status: RuleStatus.watching.name,
            isConditionLatched: const Value(false),
            latchedAtUtc: const Value(null),
            lastNotifiedAtUtc: Value(existingState.lastNotifiedAtUtc),
            explanationText: 'Completed',
            diagnosticsJson: '[]',
          ),
        );
      }
    });

    await _orchestrator.evaluateAndReconcile(
      syncWeatherIfNeeded: false,
      emitImmediateAlerts: false,
    );
    return logId;
  }

  Future<void> snooze(String taskId, Duration duration) async {
    final nowUtc = _clock.nowUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final untilUtc = nowUtc.add(duration);

    await _db.transaction(() async {
      await _db.setTaskSnooze(
        taskId,
        untilUtc.millisecondsSinceEpoch,
        nowMs,
      );
      await _db.insertCompletionLog(
        CompletionLogsCompanion.insert(
          id: _uuid.v4(),
          taskId: taskId,
          actionType: 'SNOOZED',
          occurredAtUtc: nowMs,
          localDate: CalendarDate(nowUtc.year, nowUtc.month, nowUtc.day)
              .toIsoString(),
          ianaTimezone: 'UTC',
          notes: Value('Snoozed ${duration.inHours}h'),
          updatedAtUtc: nowMs,
        ),
      );
    });

    await _orchestrator.evaluateAndReconcile(
      syncWeatherIfNeeded: false,
      emitImmediateAlerts: false,
    );
  }

  Future<void> undoAction(String logId) async {
    final nowMs = _clock.nowUtc().millisecondsSinceEpoch;
    await _db.voidCompletionLog(logId, nowMs);
    await _orchestrator.evaluateAndReconcile(
      syncWeatherIfNeeded: false,
      emitImmediateAlerts: false,
    );
  }
}
