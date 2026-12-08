import '../models/evaluation_inputs.dart';
import '../models/evaluation_result.dart';

/// Evaluates time cooldowns and condition latches to eliminate repetitive
/// notifications when forecasts jitter near a threshold.
final class HysteresisPolicy {
  const HysteresisPolicy._();

  static ({
    bool shouldNotify,
    NotificationSuppressionReason suppressionReason,
    RuleEvaluationStateSnapshot nextState,
  }) evaluate({
    required bool conditionSatisfied,
    required bool stillWithinHysteresisBand,
    required DateTime nowUtc,
    required int cooldownHours,
    required RuleEvaluationStateSnapshot priorState,
    required CompletionRecord? latestResetRecord,
    required bool isQuietHours,
  }) {
    // A user completion/skip occurring after the prior latch clears the latch
    // and allows the next legitimate cycle to fire cleanly.
    final resetAfterLatch = priorState.latchedAtUtc != null &&
        latestResetRecord != null &&
        latestResetRecord.occurredAtUtc.isAfter(priorState.latchedAtUtc!);

    final wasLatched = priorState.isConditionLatched && !resetAfterLatch;

    if (!conditionSatisfied) {
      // Remain latched only while hovering inside the hysteresis deadband.
      final keepLatch = wasLatched && stillWithinHysteresisBand;
      return (
        shouldNotify: false,
        suppressionReason: NotificationSuppressionReason.conditionNotMet,
        nextState: RuleEvaluationStateSnapshot(
          isConditionLatched: keepLatch,
          latchedAtUtc: keepLatch ? priorState.latchedAtUtc : null,
          lastNotifiedAtUtc: priorState.lastNotifiedAtUtc,
        ),
      );
    }

    if (wasLatched) {
      return (
        shouldNotify: false,
        suppressionReason: NotificationSuppressionReason.hysteresisLatched,
        nextState: priorState,
      );
    }

    if (cooldownHours > 0 && priorState.lastNotifiedAtUtc != null) {
      final elapsed = nowUtc.difference(priorState.lastNotifiedAtUtc!);
      final resetAfterNotif = latestResetRecord != null &&
          latestResetRecord.occurredAtUtc
              .isAfter(priorState.lastNotifiedAtUtc!);
      if (!resetAfterNotif && elapsed.inHours < cooldownHours) {
        return (
          shouldNotify: false,
          suppressionReason: NotificationSuppressionReason.cooldownActive,
          nextState: RuleEvaluationStateSnapshot(
            isConditionLatched: true,
            latchedAtUtc: nowUtc,
            lastNotifiedAtUtc: priorState.lastNotifiedAtUtc,
          ),
        );
      }
    }

    if (isQuietHours) {
      return (
        shouldNotify: false,
        suppressionReason: NotificationSuppressionReason.quietHoursDeferred,
        nextState: priorState,
      );
    }

    return (
      shouldNotify: true,
      suppressionReason: NotificationSuppressionReason.none,
      nextState: RuleEvaluationStateSnapshot(
        isConditionLatched: true,
        latchedAtUtc: nowUtc,
        lastNotifiedAtUtc: nowUtc,
      ),
    );
  }
}
