import 'package:material_ui/material_ui.dart';
import 'package:rule_engine/rule_engine.dart';

import '../theme/donforget_theme.dart';

/// Constrains page content width cleanly on tablets/landscape while preserving
/// crisp 16dp horizontal gutters and safe areas on 375px+ phones.
class AdaptivePageBody extends StatelessWidget {
  const AdaptivePageBody({
    super.key,
    required this.child,
    this.maxWidth = 680,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final horizontalInset = width >= 600 ? AppSpacing.lg : AppSpacing.md;
    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalInset),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Accessible semantic status pill combining icon + text label (never color alone).
class RuleStatusBadge extends StatelessWidget {
  const RuleStatusBadge({super.key, required this.status});

  final RuleStatus status;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final (label, icon, bg, fg) = switch (status) {
      RuleStatus.dueNow => (
          'Due now',
          Icons.notifications_active_outlined,
          c.accentContainer,
          c.onAccentContainer,
        ),
      RuleStatus.upcomingForecast => (
          'Forecast soon',
          Icons.schedule_outlined,
          c.primaryContainer,
          c.onPrimaryContainer,
        ),
      RuleStatus.watching => (
          'Watching',
          Icons.visibility_outlined,
          c.muted,
          c.mutedForeground,
        ),
      RuleStatus.snoozed => (
          'Snoozed',
          Icons.schedule_outlined,
          c.muted,
          c.mutedForeground,
        ),
      RuleStatus.staleWeather => (
          'Weather stale',
          Icons.cloud_off_outlined,
          c.warningContainer,
          c.onWarningContainer,
        ),
      RuleStatus.paused => (
          'Paused',
          Icons.pause_circle_outline,
          c.muted,
          c.mutedForeground,
        ),
    };

    return Semantics(
      label: 'Status: $label',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(child: Icon(icon, size: 14, color: fg)),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

String categoryLabel(String categoryKey) => switch (categoryKey) {
      'GARDEN' => 'Garden',
      'HOME' => 'Home',
      'POOL_OUTDOOR' => 'Pool & Outdoor',
      'AUTO' => 'Auto',
      'ERRANDS' => 'Errands',
      _ => 'General',
    };

IconData categoryIcon(String categoryKey) => switch (categoryKey) {
      'GARDEN' => Icons.eco_outlined,
      'HOME' => Icons.home_outlined,
      'POOL_OUTDOOR' => Icons.pool_outlined,
      'AUTO' => Icons.directions_car_outlined,
      'ERRANDS' => Icons.shopping_bag_outlined,
      _ => Icons.notifications_outlined,
    };
