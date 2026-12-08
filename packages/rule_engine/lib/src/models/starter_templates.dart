import '../models/trigger_rule.dart';

enum TaskCategory {
  garden,
  home,
  poolOutdoor,
  auto,
  errands,
  general,
}

final class StarterTemplate {
  const StarterTemplate({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.category,
    required this.defaultTitle,
    required this.rule,
  });

  final String id;
  final String title;
  final String subtitle;
  final TaskCategory category;
  final String defaultTitle;
  final TriggerRule rule;
}

/// Curated starter templates covering everyday real-world scenarios that
/// traditional calendar reminders fail to model.
final class StarterTemplates {
  const StarterTemplates._();

  static const List<StarterTemplate> all = [
    StarterTemplate(
      id: 'garden_dry_spell',
      title: 'Garden dry spell',
      subtitle: 'After 3 consecutive days without rain',
      category: TaskCategory.garden,
      defaultTitle: 'Water the garden',
      rule: DrySpellStreakRule(
        consecutiveDays: 3,
        maxDailyPrecipitationMm: 1.0,
        resetOnTaskCompletion: true,
      ),
    ),
    StarterTemplate(
      id: 'water_filter_interval',
      title: 'Filter replacement',
      subtitle: '2 months after last changed',
      category: TaskCategory.home,
      defaultTitle: 'Change the water filter',
      rule: IntervalRule(
        intervalValue: 2,
        intervalUnit: IntervalUnit.months,
      ),
    ),
    StarterTemplate(
      id: 'pool_winterize',
      title: 'Winterize pool',
      subtitle: 'Once a year when cold for 3 days',
      category: TaskCategory.poolOutdoor,
      defaultTitle: 'Winterize the swimming pool',
      rule: CompoundRule(
        logic: CompoundLogic.all,
        children: [
          IntervalRule(intervalValue: 1, intervalUnit: IntervalUnit.years),
          SeasonWindowRule(seasonPreset: SeasonPreset.autumn),
          WeatherThresholdRule(
            metric: WeatherMetric.minTempC,
            operator: ComparisonOperator.lte,
            threshold: 5.0,
            hysteresisMargin: 2.0,
            windowScope: WeatherWindowScope.pastDays,
            windowDuration: 3,
            aggregation: WeatherAggregation.consecutiveDays,
          ),
        ],
      ),
    ),
    StarterTemplate(
      id: 'car_maintenance',
      title: 'Car air filter / parts',
      subtitle: 'Every 1 year after last service',
      category: TaskCategory.auto,
      defaultTitle: 'Replace car engine air filter',
      rule: IntervalRule(
        intervalValue: 1,
        intervalUnit: IntervalUnit.years,
      ),
    ),
    StarterTemplate(
      id: 'shop_errand_no_commute',
      title: 'Errand near shop',
      subtitle: 'Near saved shop, not during commute',
      category: TaskCategory.errands,
      defaultTitle: 'Pick up hardware supplies',
      rule: CompoundRule(
        logic: CompoundLogic.all,
        children: [
          GeofenceProximityRule(
            zoneId: 'shop-default',
            zoneName: 'Hardware Store',
            triggerMode: GeofenceTriggerMode.insideOrDwell,
            minDwellSeconds: 60,
          ),
          NotRule(
            child: TimeContextWindowRule(
              daysOfWeek: [1, 2, 3, 4, 5],
              startMinutesSinceMidnight: 7 * 60 + 30,
              endMinutesSinceMidnight: 9 * 60 + 30,
              label: 'Way to work',
            ),
          ),
        ],
      ),
    ),
    StarterTemplate(
      id: 'spring_frost_seedlings',
      title: 'Spring frost watch',
      subtitle: 'Overnight frost forecast during spring',
      category: TaskCategory.garden,
      defaultTitle: 'Cover seedlings for frost',
      rule: CompoundRule(
        logic: CompoundLogic.all,
        children: [
          SeasonWindowRule(seasonPreset: SeasonPreset.spring),
          WeatherThresholdRule(
            metric: WeatherMetric.minTempC,
            operator: ComparisonOperator.lte,
            threshold: 1.0,
            hysteresisMargin: 1.5,
            windowScope: WeatherWindowScope.tonightOvernight,
            windowDuration: 1,
            aggregation: WeatherAggregation.min,
            leadTimeHours: 12,
          ),
        ],
      ),
    ),
  ];
}
