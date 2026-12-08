import '../models/evaluation_inputs.dart';
import '../time/calendar_date.dart';

final class CompletionStats {
  const CompletionStats({
    required this.totalCompletions,
    required this.totalSkips,
    this.averageIntervalDays,
    this.lastCompletedDate,
  });

  final int totalCompletions;
  final int totalSkips;
  final double? averageIntervalDays;
  final CalendarDate? lastCompletedDate;

  static CompletionStats compute(List<CompletionRecord> records) {
    final active = records.where((r) => !r.isVoided).toList()
      ..sort((a, b) => a.occurredAtUtc.compareTo(b.occurredAtUtc));

    final completed = active
        .where((r) => r.actionType == CompletionActionType.completed)
        .toList();
    final skips =
        active.where((r) => r.actionType == CompletionActionType.skipped).length;

    double? avgDays;
    if (completed.length >= 2) {
      var totalHours = 0;
      for (var i = 1; i < completed.length; i++) {
        totalHours += completed[i]
            .occurredAtUtc
            .difference(completed[i - 1].occurredAtUtc)
            .inHours;
      }
      avgDays = (totalHours / 24.0) / (completed.length - 1);
    }

    return CompletionStats(
      totalCompletions: completed.length,
      totalSkips: skips,
      averageIntervalDays: avgDays,
      lastCompletedDate: completed.isNotEmpty ? completed.last.localDate : null,
    );
  }
}
