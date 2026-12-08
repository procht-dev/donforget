import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rule_engine/rule_engine.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/routing/app_router.dart';
import '../../core/settings/app_preferences.dart';
import '../../core/theme/donforget_theme.dart';
import '../../core/widgets/responsive_scaffold.dart';

final _taskDetailProvider =
    Provider.family<AsyncValue<TaskBundle?>, String>((ref, taskId) {
  return ref.watch(activeTaskBundlesProvider).whenData(
        (list) => list.where((b) => b.task.id == taskId).firstOrNull,
      );
});

class TaskDetailScreen extends ConsumerWidget {
  const TaskDetailScreen({super.key, required this.taskId});

  final String taskId;

  Future<void> _markDone(
    BuildContext context,
    WidgetRef ref,
    TaskBundle bundle, {
    bool askForNote = false,
  }) async {
    String? note;
    if (askForNote) {
      note = await _promptNote(context);
      if (note == null) return;
    }
    final tracker = ref.read(completionTrackerProvider);
    final logId = await tracker.markDone(bundle.task.id, notes: note);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text('Completed "${bundle.task.title}"'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => tracker.undoAction(logId),
          ),
        ),
      );
  }

  Future<String?> _promptNote(BuildContext context) async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add completion note'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Note (optional)',
            hintText: 'e.g. Changed cartridge model B-20',
          ),
          maxLines: 2,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _deleteTask(
    BuildContext context,
    WidgetRef ref,
    TaskBundle bundle,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete reminder?'),
        content: Text(
          'This removes "${bundle.task.title}" and cancels pending OS notifications.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: context.dfColors.destructive,
              foregroundColor: context.dfColors.onDestructive,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true || !context.mounted) return;
    final db = ref.read(appDatabaseProvider);
    final nowMs = ref.read(clockProvider).nowUtc().millisecondsSinceEpoch;
    await db.softDeleteTask(bundle.task.id, nowMs);
    await ref.read(evaluationOrchestratorProvider).evaluateAndReconcile(
          syncWeatherIfNeeded: false,
          emitImmediateAlerts: false,
        );
    if (context.mounted) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.dfColors;
    final bundleAsync = ref.watch(_taskDetailProvider(taskId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reminder Detail'),
        actions: [
          if (bundleAsync.valueOrNull != null) ...[
            Semantics(
              button: true,
              label: 'Edit reminder rule',
              child: IconButton(
                onPressed: () => context.push(AppRoutes.editRule(taskId)),
                tooltip: 'Edit rule',
                icon: const Icon(Icons.edit_outlined),
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (value) async {
                final bundle = bundleAsync.valueOrNull!;
                if (value == 'pause') {
                  await ref.read(appDatabaseProvider).setTaskPaused(
                        bundle.task.id,
                        !bundle.task.isPaused,
                        ref
                            .read(clockProvider)
                            .nowUtc()
                            .millisecondsSinceEpoch,
                      );
                  await ref
                      .read(evaluationOrchestratorProvider)
                      .evaluateAndReconcile(
                        syncWeatherIfNeeded: false,
                        emitImmediateAlerts: false,
                      );
                } else if (value == 'note') {
                  await _markDone(context, ref, bundle, askForNote: true);
                } else if (value == 'delete') {
                  await _deleteTask(context, ref, bundle);
                }
              },
              itemBuilder: (_) {
                final paused = bundleAsync.valueOrNull?.task.isPaused ?? false;
                return [
                  const PopupMenuItem(
                    value: 'note',
                    child: Text('Mark Done with note'),
                  ),
                  PopupMenuItem(
                    value: 'pause',
                    child: Text(paused ? 'Resume reminder' : 'Pause reminder'),
                  ),
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Delete reminder'),
                  ),
                ];
              },
            ),
          ],
        ],
      ),
      body: AdaptivePageBody(
        child: bundleAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Error: $e')),
          data: (bundle) {
            if (bundle == null) {
              return const Center(child: Text('Reminder not found.'));
            }

            final records = [
              for (final log in bundle.completions)
                CompletionRecord(
                  id: log.id,
                  actionType: switch (log.actionType) {
                    'SKIPPED' => CompletionActionType.skipped,
                    'SNOOZED' => CompletionActionType.snoozed,
                    _ => CompletionActionType.completed,
                  },
                  occurredAtUtc: DateTime.fromMillisecondsSinceEpoch(
                    log.occurredAtUtc,
                    isUtc: true,
                  ),
                  localDate: CalendarDate.parse(log.localDate),
                  isVoided: log.voidedAtUtc != null,
                ),
            ];
            final stats = CompletionStats.compute(records);
            final status = _parseStatus(bundle);
            final evalResult = _liveEvaluate(ref, bundle, records);

            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              categoryIcon(bundle.task.category),
                              size: 18,
                              color: c.primary,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              categoryLabel(bundle.task.category),
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                          const SizedBox(width: 6),
                          RuleStatusBadge(status: status),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        bundle.task.title,
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        RuleFormatter.format(bundle.parsedRule),
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      if (bundle.task.notes != null &&
                          bundle.task.notes!.trim().isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          bundle.task.notes!,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          FilledButton.icon(
                            onPressed: () => _markDone(context, ref, bundle),
                            style: FilledButton.styleFrom(
                              backgroundColor: c.primary,
                              foregroundColor: c.onPrimary,
                            ),
                            icon: const ExcludeSemantics(
                              child: Icon(Icons.check, size: 18),
                            ),
                            label: const Text('Mark Done'),
                          ),
                          PopupMenuButton<Duration>(
                            onSelected: (d) => ref
                                .read(completionTrackerProvider)
                                .snooze(bundle.task.id, d),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: Duration(days: 1),
                                child: Text('Snooze 1 day'),
                              ),
                              PopupMenuItem(
                                value: Duration(days: 3),
                                child: Text('Snooze 3 days'),
                              ),
                              PopupMenuItem(
                                value: Duration(days: 7),
                                child: Text('Snooze 1 week'),
                              ),
                            ],
                            child: IgnorePointer(
                              child: OutlinedButton.icon(
                                onPressed: () {},
                                icon: const ExcludeSemantics(
                                  child: Icon(Icons.schedule_outlined, size: 18),
                                ),
                                label: const Text('Snooze'),
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await ref
                                  .read(completionTrackerProvider)
                                  .skipCycle(bundle.task.id);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Skipped this cycle'),
                                  ),
                                );
                              }
                            },
                            icon: const ExcludeSemantics(
                              child: Icon(Icons.skip_next_outlined, size: 18),
                            ),
                            label: const Text('Skip cycle'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        'Why this status?',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (evalResult.clauseDiagnostics.isEmpty)
                                Text(
                                  bundle.evaluationState?.explanationText ??
                                      'Evaluating condition...',
                                  style: Theme.of(context).textTheme.bodyLarge,
                                )
                              else
                                for (var i = 0;
                                    i < evalResult.clauseDiagnostics.length;
                                    i++) ...[
                                  if (i > 0) const Divider(height: 20),
                                  _DiagnosticRow(
                                    diagnostic:
                                        evalResult.clauseDiagnostics[i],
                                  ),
                                ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            'Completion History',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (stats.averageIntervalDays != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: c.muted,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.pill),
                              ),
                              child: Text(
                                'Avg every ${stats.averageIntervalDays!.toStringAsFixed(1)}d (${stats.totalCompletions})',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ],
                  ),
                ),
                if (bundle.completions.isEmpty)
                  SliverToBoxAdapter(
                    child: Card(
                      color: c.muted,
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Text(
                          'No completions recorded yet. Tap "Mark Done" when finished to start tracking your actual cadence.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    ),
                  )
                else
                  SliverList.separated(
                    itemCount: bundle.completions.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (context, idx) {
                      final log = bundle.completions[idx];
                      return _CompletionLogTile(log: log);
                    },
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
              ],
            );
          },
        ),
      ),
    );
  }

  RuleStatus _parseStatus(TaskBundle b) {
    if (b.task.isPaused) return RuleStatus.paused;
    final raw = b.evaluationState?.status;
    for (final s in RuleStatus.values) {
      if (s.name == raw) return s;
    }
    return RuleStatus.watching;
  }

  RuleEvaluationResult _liveEvaluate(
    WidgetRef ref,
    TaskBundle bundle,
    List<CompletionRecord> records,
  ) {
    final evaluator = ref.read(ruleEvaluatorProvider);
    final prefs =
        ref.read(appPreferencesProvider).valueOrNull ?? const AppPreferences();
    final weather =
        ref.watch(liveWeatherWindowProvider).valueOrNull ??
            const WeatherWindow.empty();
    final geofences =
        ref.watch(liveGeofenceSnapshotProvider).valueOrNull ??
            const GeofenceStateSnapshot.empty();
    return evaluator.evaluate(
      TaskEvaluationInput(
        taskId: bundle.task.id,
        title: bundle.task.title,
        createdAtUtc: DateTime.fromMillisecondsSinceEpoch(
          bundle.task.createdAtUtc,
          isUtc: true,
        ),
        rule: bundle.parsedRule,
        ianaTimezone: prefs.lastKnownTimezone,
        notifyHour: bundle.task.notifyHour,
        notifyMinute: bundle.task.notifyMinute,
        cooldownHours: bundle.task.cooldownHours,
        isPaused: bundle.task.isPaused,
        snoozedUntilUtc: bundle.task.snoozedUntilUtc == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(
                bundle.task.snoozedUntilUtc!,
                isUtc: true,
              ),
        completions: records,
        weather: weather,
        geofences: geofences,
        quietHours: prefs.toQuietHoursConfig(),
      ),
    );
  }
}

class _DiagnosticRow extends StatelessWidget {
  const _DiagnosticRow({required this.diagnostic});

  final ClauseDiagnostic diagnostic;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final (icon, color, badge) = switch (diagnostic.outcome) {
      ClauseOutcome.met => (Icons.check_circle_outline, c.success, 'Met'),
      ClauseOutcome.waiting => (Icons.schedule_outlined, c.primary, 'Waiting'),
      ClauseOutcome.suppressed => (
          Icons.block_outlined,
          c.mutedForeground,
          'Suppressed',
        ),
      ClauseOutcome.staleData => (
          Icons.cloud_off_outlined,
          c.warning,
          'Stale data',
        ),
      ClauseOutcome.unavailable => (
          Icons.error_outline,
          c.warning,
          'Setup needed',
        ),
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 18, color: color)),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      diagnostic.label,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  Text(
                    badge,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: color, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                diagnostic.summary,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (diagnostic.observedText != null ||
                  diagnostic.targetText != null) ...[
                const SizedBox(height: 4),
                Text(
                  [
                    if (diagnostic.observedText != null)
                      'Observed: ${diagnostic.observedText}',
                    if (diagnostic.targetText != null)
                      'Target: ${diagnostic.targetText}',
                  ].join('  ·  '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _CompletionLogTile extends StatelessWidget {
  const _CompletionLogTile({required this.log});

  final CompletionLog log;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final voided = log.voidedAtUtc != null;
    final (label, icon, color) = switch (log.actionType) {
      'SKIPPED' => ('Skipped', Icons.skip_next_outlined, c.mutedForeground),
      'SNOOZED' => ('Snoozed', Icons.schedule_outlined, c.mutedForeground),
      _ => ('Completed', Icons.check, c.success),
    };

    return Card(
      color: voided ? c.muted : c.card,
      child: ListTile(
        minTileHeight: 56,
        leading: ExcludeSemantics(child: Icon(icon, color: color, size: 20)),
        title: Text(
          voided ? '$label (Undone)' : label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                decoration: voided ? TextDecoration.lineThrough : null,
              ),
        ),
        subtitle: Text(
          [
            log.localDate,
            if (log.notes != null && log.notes!.isNotEmpty) log.notes!,
          ].join(' · '),
        ),
      ),
    );
  }
}
