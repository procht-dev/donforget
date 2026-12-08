import '../time/calendar_date.dart';
import 'evaluation_inputs.dart';

enum RuleStatus {
  dueNow,
  upcomingForecast,
  watching,
  snoozed,
  staleWeather,
  paused,
}

enum ClauseOutcome {
  met,
  waiting,
  suppressed,
  staleData,
  unavailable,
}

final class ClauseDiagnostic {
  const ClauseDiagnostic({
    required this.clauseType,
    required this.label,
    required this.outcome,
    required this.summary,
    this.observedText,
    this.targetText,
  });

  final String clauseType;
  final String label;
  final ClauseOutcome outcome;
  final String summary;
  final String? observedText;
  final String? targetText;
}

final class ProjectedTrigger {
  const ProjectedTrigger({
    required this.triggerAtUtc,
    required this.reason,
    this.isForecastDerived = false,
  });

  final DateTime triggerAtUtc;
  final String reason;
  final bool isForecastDerived;
}

enum NotificationSuppressionReason {
  none,
  paused,
  snoozed,
  cooldownActive,
  hysteresisLatched,
  quietHoursDeferred,
  staleWeather,
  conditionNotMet,
}

final class RuleEvaluationResult {
  const RuleEvaluationResult({
    required this.taskId,
    required this.status,
    required this.evaluatedAtUtc,
    required this.shouldNotifyNow,
    required this.suppressionReason,
    required this.projectedTriggers,
    required this.clauseDiagnostics,
    required this.explanationText,
    required this.nextLatchState,
    this.nextDueDate,
    this.nextTriggerUtc,
  });

  final String taskId;
  final RuleStatus status;
  final DateTime evaluatedAtUtc;
  final bool shouldNotifyNow;
  final NotificationSuppressionReason suppressionReason;
  final CalendarDate? nextDueDate;
  final DateTime? nextTriggerUtc;
  final List<ProjectedTrigger> projectedTriggers;
  final List<ClauseDiagnostic> clauseDiagnostics;
  final String explanationText;
  final RuleEvaluationStateSnapshot nextLatchState;
}
