import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rule_engine/rule_engine.dart';

import '../../core/database/app_database.dart';
import '../../core/notifications/flutter_notification_gateway.dart';
import '../../core/providers/app_providers.dart';
import '../../core/routing/app_router.dart';
import '../../core/settings/app_preferences.dart';
import '../../core/theme/donforget_theme.dart';
import '../../core/widgets/responsive_scaffold.dart';

final _notificationPermStatusProvider =
    FutureProvider<NotificationPermissionStatus>((ref) async {
  final gateway = ref.watch(notificationGatewayProvider);
  if (gateway is FlutterNotificationGateway) {
    return gateway.checkPermissions();
  }
  return const NotificationPermissionStatus(
    notificationsAllowed: true,
    exactAlarmsAllowed: true,
  );
});

final _defaultWeatherSummaryProvider =
    StreamProvider<({WeatherLocation? location, WeatherSnapshot? snapshot})>(
        (ref) {
  final db = ref.watch(appDatabaseProvider);
  return db.watchWeatherLocations().asyncExpand((locs) {
    if (locs.isEmpty) {
      return Stream.value((location: null, snapshot: null));
    }
    final def = locs.firstWhere(
      (l) => l.isDefault,
      orElse: () => locs.first,
    );
    return db
        .watchLatestWeatherSnapshot(def.id)
        .map((snap) => (location: def, snapshot: snap));
  });
});

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    try {
      await ref
          .read(evaluationOrchestratorProvider)
          .evaluateAndReconcile(forceWeatherSync: true, emitImmediateAlerts: false);
      ref.invalidate(_notificationPermStatusProvider);
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _markDone(TaskBundle bundle) async {
    final messenger = ScaffoldMessenger.of(context);
    final tracker = ref.read(completionTrackerProvider);
    final logId = await tracker.markDone(bundle.task.id);
    if (!mounted) return;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 5),
        content: Text('Marked "${bundle.task.title}" done'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            tracker.undoAction(logId);
          },
        ),
      ),
    );
  }

  Future<void> _snooze(TaskBundle bundle, Duration duration) async {
    await ref.read(completionTrackerProvider).snooze(bundle.task.id, duration);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 3),
        content: Text('Snoozed "${bundle.task.title}"'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final bundlesAsync = ref.watch(activeTaskBundlesProvider);
    final prefsAsync = ref.watch(appPreferencesProvider);
    final weatherSummaryAsync = ref.watch(_defaultWeatherSummaryProvider);
    final permsAsync = ref.watch(_notificationPermStatusProvider);
    final geofencesAsync = ref.watch(geofenceZonesProvider);

    final prefs = prefsAsync.valueOrNull ?? const AppPreferences();

    return Scaffold(
      appBar: AppBar(
        title: const Text('donforget'),
        actions: [
          Semantics(
            button: true,
            label: 'Refresh weather and re-evaluate reminders',
            child: IconButton(
              onPressed: _refreshing ? null : _refresh,
              tooltip: 'Refresh conditions',
              icon: _refreshing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_outlined),
            ),
          ),
          Semantics(
            button: true,
            label: 'Open settings',
            child: IconButton(
              onPressed: () => context.push(AppRoutes.settings()),
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: Semantics(
        button: true,
        label: 'Create new reminder',
        child: FloatingActionButton.extended(
          onPressed: () => context.push(AppRoutes.newRule()),
          backgroundColor: c.primary,
          foregroundColor: c.onPrimary,
          icon: const ExcludeSemantics(child: Icon(Icons.add)),
          label: const Text('New Reminder'),
        ),
      ),
      body: AdaptivePageBody(
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: bundlesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => ListView(
              children: [
                const SizedBox(height: AppSpacing.lg),
                Text('Failed to load reminders: $err'),
              ],
            ),
            data: (bundles) {
              final weatherSummary = weatherSummaryAsync.valueOrNull;
              final activeZones = geofencesAsync.valueOrNull
                      ?.where((g) => g.isActive)
                      .length ??
                  0;
              final perms = permsAsync.valueOrNull;

              final dueNow = <TaskBundle>[];
              final watching = <TaskBundle>[];
              final inactive = <TaskBundle>[];

              var hasStaleWeather = false;
              var needsLocationSetup = false;

              for (final b in bundles) {
                final st = _resolveStatus(b);
                if (st == RuleStatus.staleWeather) hasStaleWeather = true;
                if (b.parsedRule.requiresWeather &&
                    weatherSummary?.location == null &&
                    b.task.weatherLocationId == null) {
                  needsLocationSetup = true;
                }
                switch (st) {
                  case RuleStatus.dueNow:
                    dueNow.add(b);
                  case RuleStatus.watching:
                  case RuleStatus.upcomingForecast:
                  case RuleStatus.staleWeather:
                    watching.add(b);
                  case RuleStatus.snoozed:
                  case RuleStatus.paused:
                    inactive.add(b);
                }
              }

              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.sm),
                  ),
                  SliverToBoxAdapter(
                    child: _ContextStatusPill(
                      location: weatherSummary?.location,
                      snapshot: weatherSummary?.snapshot,
                      activeGeofenceCount: activeZones,
                      prefs: prefs,
                      onTap: () => context.push(AppRoutes.settings()),
                    ),
                  ),
                  if (perms != null && !perms.notificationsAllowed ||
                      hasStaleWeather ||
                      needsLocationSetup)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: _HealthBanner(
                          notificationsRevoked:
                              perms != null && !perms.notificationsAllowed,
                          staleWeather: hasStaleWeather,
                          missingLocation: needsLocationSetup,
                          onOpenSettings: () =>
                              context.push(AppRoutes.settings()),
                        ),
                      ),
                    ),
                  if (bundles.isEmpty)
                    SliverToBoxAdapter(
                      child: _EmptyDashboardState(
                        onCreateBlank: () => context.push(AppRoutes.newRule()),
                        onSelectTemplate: (tplId) => context.push(
                          AppRoutes.newRule(templateId: tplId),
                        ),
                      ),
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: AppSpacing.lg,
                          bottom: AppSpacing.sm,
                        ),
                        child: _SectionHeader(
                          title: 'Needs Attention Today',
                          count: dueNow.length,
                          highlight: dueNow.isNotEmpty,
                        ),
                      ),
                    ),
                    if (dueNow.isEmpty)
                      SliverToBoxAdapter(
                        child: Card(
                          color: c.muted,
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.md),
                            child: Row(
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    Icons.check,
                                    color: c.success,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Text(
                                    'Nothing due right now. Conditions are being watched.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyLarge
                                        ?.copyWith(color: c.mutedForeground),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      SliverList.separated(
                        itemCount: dueNow.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, idx) {
                          final b = dueNow[idx];
                          return _DueTaskCard(
                            bundle: b,
                            onTap: () =>
                                context.push(AppRoutes.taskDetail(b.task.id)),
                            onDone: () => _markDone(b),
                            onSnooze: (d) => _snooze(b, d),
                          );
                        },
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(
                          top: AppSpacing.lg,
                          bottom: AppSpacing.sm,
                        ),
                        child: _SectionHeader(
                          title: 'Watching Conditions',
                          count: watching.length,
                          highlight: false,
                        ),
                      ),
                    ),
                    if (watching.isEmpty)
                      SliverToBoxAdapter(
                        child: Text(
                          'No other active conditions right now.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      )
                    else
                      SliverList.separated(
                        itemCount: watching.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppSpacing.sm),
                        itemBuilder: (context, idx) {
                          final b = watching[idx];
                          return _WatchingTaskCard(
                            bundle: b,
                            status: _resolveStatus(b),
                            onTap: () =>
                                context.push(AppRoutes.taskDetail(b.task.id)),
                          );
                        },
                      ),
                    if (inactive.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.lg),
                          child: _SnoozedPausedFooter(
                            bundles: inactive,
                            resolveStatus: _resolveStatus,
                            onTapTask: (id) =>
                                context.push(AppRoutes.taskDetail(id)),
                          ),
                        ),
                      ),
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 104)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  RuleStatus _resolveStatus(TaskBundle b) {
    if (b.task.isPaused) return RuleStatus.paused;
    final raw = b.evaluationState?.status;
    if (raw == null) return RuleStatus.watching;
    for (final s in RuleStatus.values) {
      if (s.name == raw) return s;
    }
    return RuleStatus.watching;
  }
}

class _ContextStatusPill extends StatelessWidget {
  const _ContextStatusPill({
    required this.location,
    required this.snapshot,
    required this.activeGeofenceCount,
    required this.prefs,
    required this.onTap,
  });

  final WeatherLocation? location;
  final WeatherSnapshot? snapshot;
  final int activeGeofenceCount;
  final AppPreferences prefs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final String syncLabel;
    if (location == null) {
      syncLabel = 'Set weather location for climate & frost rules';
    } else if (snapshot == null) {
      syncLabel = '${location!.name} · Waiting for initial weather sync';
    } else {
      final fetched = DateTime.fromMillisecondsSinceEpoch(
        snapshot!.fetchedAtUtc,
        isUtc: true,
      );
      final diff = DateTime.now().toUtc().difference(fetched);
      final ago = diff.inMinutes < 60
          ? '${diff.inMinutes}m ago'
          : diff.inHours < 24
              ? '${diff.inHours}h ago'
              : '${diff.inDays}d ago';
      syncLabel = '${location!.name} · Synced $ago';
    }

    final placeSuffix = activeGeofenceCount > 0
        ? ' · $activeGeofenceCount ${activeGeofenceCount == 1 ? 'place' : 'places'}'
        : '';

    return Semantics(
      button: true,
      label: '$syncLabel$placeSuffix. Tap to configure locations.',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: c.muted,
            borderRadius: BorderRadius.circular(AppRadius.pill),
            border: Border.all(color: c.border),
          ),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Icon(
                  location == null
                      ? Icons.place_outlined
                      : Icons.wb_cloudy_outlined,
                  size: 18,
                  color: c.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  '$syncLabel$placeSuffix',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              ExcludeSemantics(
                child: Icon(
                  Icons.chevron_right,
                  size: 18,
                  color: c.mutedForeground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HealthBanner extends StatelessWidget {
  const _HealthBanner({
    required this.notificationsRevoked,
    required this.staleWeather,
    required this.missingLocation,
    required this.onOpenSettings,
  });

  final bool notificationsRevoked;
  final bool staleWeather;
  final bool missingLocation;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final message = notificationsRevoked
        ? 'OS notifications are turned off. Enable them in Settings to receive background alerts.'
        : missingLocation
            ? 'A weather rule needs a region configured before forecasts can evaluate.'
            : 'Weather cache is over 48 hours old. Weather rules are paused until refreshed.';

    return Card(
      color: c.warningContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: c.warning),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Icon(
                Icons.warning_amber_outlined,
                color: c.onWarningContainer,
                size: 20,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: c.onWarningContainer,
                      fontWeight: FontWeight.w500,
                    ),
              ),
            ),
            TextButton(
              onPressed: onOpenSettings,
              child: Text(
                'Fix',
                style: TextStyle(color: c.onWarningContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.count,
    required this.highlight,
  });

  final String title;
  final int count;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: highlight ? c.accentContainer : c.muted,
            borderRadius: BorderRadius.circular(AppRadius.pill),
          ),
          child: Text(
            '$count',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: highlight ? c.onAccentContainer : c.mutedForeground,
                  fontWeight: FontWeight.w700,
                ),
          ),
        ),
      ],
    );
  }
}

class _DueTaskCard extends StatelessWidget {
  const _DueTaskCard({
    required this.bundle,
    required this.onTap,
    required this.onDone,
    required this.onSnooze,
  });

  final TaskBundle bundle;
  final VoidCallback onTap;
  final VoidCallback onDone;
  final ValueChanged<Duration> onSnooze;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final reason = bundle.evaluationState?.explanationText ??
        RuleFormatter.format(bundle.parsedRule);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: c.accent, width: 4),
            ),
          ),
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      categoryIcon(bundle.task.category),
                      size: 16,
                      color: c.mutedForeground,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    categoryLabel(bundle.task.category),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Spacer(),
                  const RuleStatusBadge(status: RuleStatus.dueNow),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                bundle.task.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                reason,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: onDone,
                    style: FilledButton.styleFrom(
                      backgroundColor: c.accent,
                      foregroundColor: c.onAccent,
                    ),
                    icon: const ExcludeSemantics(
                      child: Icon(Icons.check, size: 18),
                    ),
                    label: const Text('Done'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  PopupMenuButton<Duration>(
                    tooltip: 'Snooze reminder',
                    onSelected: onSnooze,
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
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WatchingTaskCard extends StatelessWidget {
  const _WatchingTaskCard({
    required this.bundle,
    required this.status,
    required this.onTap,
  });

  final TaskBundle bundle;
  final RuleStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final subtitle = bundle.evaluationState?.explanationText ??
        RuleFormatter.format(bundle.parsedRule);

    return Card(
      color: c.card,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: c.muted,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: ExcludeSemantics(
                  child: Icon(
                    categoryIcon(bundle.task.category),
                    size: 20,
                    color: c.primary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bundle.task.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              RuleStatusBadge(status: status),
            ],
          ),
        ),
      ),
    );
  }
}

class _SnoozedPausedFooter extends StatelessWidget {
  const _SnoozedPausedFooter({
    required this.bundles,
    required this.resolveStatus,
    required this.onTapTask,
  });

  final List<TaskBundle> bundles;
  final RuleStatus Function(TaskBundle) resolveStatus;
  final ValueChanged<String> onTapTask;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        title: Text(
          'Snoozed & Paused (${bundles.length})',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        children: [
          for (final b in bundles)
            ListTile(
              minTileHeight: 56,
              onTap: () => onTapTask(b.task.id),
              title: Text(b.task.title),
              subtitle: Text(
                b.evaluationState?.explanationText ??
                    RuleFormatter.format(b.parsedRule),
              ),
              trailing: RuleStatusBadge(status: resolveStatus(b)),
            ),
        ],
      ),
    );
  }
}

class _EmptyDashboardState extends StatelessWidget {
  const _EmptyDashboardState({
    required this.onCreateBlank,
    required this.onSelectTemplate,
  });

  final VoidCallback onCreateBlank;
  final ValueChanged<String> onSelectTemplate;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.auto_awesome_outlined,
                      size: 28,
                      color: c.primary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Reminders that follow real conditions',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Create reminders driven by elapsed maintenance intervals, dry spells, seasonal weather, or places with commute suppression.',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  FilledButton.icon(
                    onPressed: onCreateBlank,
                    icon: const ExcludeSemantics(
                      child: Icon(Icons.add, size: 18),
                    ),
                    label: const Text('Build custom reminder'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Starter templates',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final tpl in StarterTemplates.all) ...[
            Card(
              child: ListTile(
                minTileHeight: 64,
                onTap: () => onSelectTemplate(tpl.id),
                leading: ExcludeSemantics(
                  child: Icon(
                    categoryIcon(tpl.category.name.toUpperCase()),
                    color: c.primary,
                  ),
                ),
                title: Text(tpl.defaultTitle),
                subtitle: Text(tpl.subtitle),
                trailing: const ExcludeSemantics(
                  child: Icon(Icons.chevron_right, size: 18),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
        ],
      ),
    );
  }
}
