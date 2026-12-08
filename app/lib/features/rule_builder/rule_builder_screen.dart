import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rule_engine/rule_engine.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/providers/app_providers.dart';
import '../../core/settings/app_preferences.dart';
import '../../core/theme/donforget_theme.dart';
import '../../core/widgets/responsive_scaffold.dart';

class _ClauseItem {
  const _ClauseItem({required this.rule, this.negated = false});
  final TriggerRule rule;
  final bool negated;

  TriggerRule toAstNode() => negated ? NotRule(child: rule) : rule;
}

class RuleBuilderScreen extends ConsumerStatefulWidget {
  const RuleBuilderScreen({
    super.key,
    this.taskId,
    this.templateId,
  });

  final String? taskId;
  final String? templateId;

  @override
  ConsumerState<RuleBuilderScreen> createState() => _RuleBuilderScreenState();
}

class _RuleBuilderScreenState extends ConsumerState<RuleBuilderScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();

  String _category = 'GENERAL';
  CompoundLogic _logic = CompoundLogic.all;
  List<_ClauseItem> _clauses = [
    const _ClauseItem(
      rule: IntervalRule(intervalValue: 2, intervalUnit: IntervalUnit.months),
    ),
  ];
  int _notifyHour = 8;
  int _notifyMinute = 0;
  int _cooldownHours = 24;
  String? _selectedLocationId;
  String? _selectedGeofenceId;
  bool _loadedInitial = false;
  bool _isDirty = false;
  bool _saving = false;
  String? _existingRuleId;
  int? _existingCreatedUtc;

  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _initDraft();
  }

  Future<void> _initDraft() async {
    if (widget.taskId != null) {
      final bundle =
          await ref.read(appDatabaseProvider).loadTaskBundle(widget.taskId!);
      if (bundle != null && mounted) {
        _titleController.text = bundle.task.title;
        _notesController.text = bundle.task.notes ?? '';
        _category = bundle.task.category;
        _notifyHour = bundle.task.notifyHour;
        _notifyMinute = bundle.task.notifyMinute;
        _cooldownHours = bundle.task.cooldownHours;
        _selectedLocationId = bundle.task.weatherLocationId;
        _selectedGeofenceId = bundle.task.geofenceZoneId;
        _existingRuleId = bundle.rule.id;
        _existingCreatedUtc = bundle.task.createdAtUtc;
        _unpackAst(bundle.parsedRule);
        setState(() {
          _loadedInitial = true;
          _isDirty = false;
        });
        return;
      }
    }

    if (widget.templateId != null) {
      final tpl = StarterTemplates.all
          .where((t) => t.id == widget.templateId)
          .firstOrNull;
      if (tpl != null) {
        _applyTemplate(tpl, markDirty: false);
      }
    }

    final prefs =
        ref.read(appPreferencesProvider).valueOrNull ?? const AppPreferences();
    _notifyHour = prefs.defaultNotifyHour;
    _notifyMinute = prefs.defaultNotifyMinute;
    if (mounted) setState(() => _loadedInitial = true);
  }

  void _applyTemplate(StarterTemplate tpl, {bool markDirty = true}) {
    _titleController.text = tpl.defaultTitle;
    _category = switch (tpl.category) {
      TaskCategory.garden => 'GARDEN',
      TaskCategory.home => 'HOME',
      TaskCategory.poolOutdoor => 'POOL_OUTDOOR',
      TaskCategory.auto => 'AUTO',
      TaskCategory.errands => 'ERRANDS',
      TaskCategory.general => 'GENERAL',
    };
    _unpackAst(tpl.rule);
    if (markDirty) _isDirty = true;
    setState(() {});
  }

  void _unpackAst(TriggerRule rule) {
    if (rule is CompoundRule) {
      _logic = rule.logic;
      _clauses = [
        for (final c in rule.children)
          c is NotRule
              ? _ClauseItem(rule: c.child, negated: true)
              : _ClauseItem(rule: c, negated: false),
      ];
    } else if (rule is NotRule) {
      _logic = CompoundLogic.all;
      _clauses = [_ClauseItem(rule: rule.child, negated: true)];
    } else {
      _logic = CompoundLogic.all;
      _clauses = [_ClauseItem(rule: rule)];
    }
  }

  TriggerRule _buildRuleAst() {
    final nodes = [for (final c in _clauses) c.toAstNode()];
    if (nodes.length == 1) return nodes.first;
    return CompoundRule(logic: _logic, children: nodes);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final ast = _buildRuleAst();
    final errors = ast.validate();
    if (errors.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errors.first)),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final db = ref.read(appDatabaseProvider);
      final nowMs = ref.read(clockProvider).nowUtc().millisecondsSinceEpoch;
      final taskId = widget.taskId ?? _uuid.v4();
      final ruleId = _existingRuleId ?? _uuid.v4();

      // Auto-bind default weather location or first geofence if user left null.
      var locId = _selectedLocationId;
      if (ast.requiresWeather && locId == null) {
        locId = (await db.getDefaultWeatherLocation())?.id;
      }

      String? geoId = _selectedGeofenceId;
      for (final c in _clauses) {
        if (c.rule case GeofenceProximityRule g) {
          geoId ??= g.zoneId;
        }
      }

      await db.upsertTaskWithRule(
        taskCompanion: TasksCompanion.insert(
          id: taskId,
          title: _titleController.text.trim(),
          notes: Value(
            _notesController.text.trim().isEmpty
                ? null
                : _notesController.text.trim(),
          ),
          category: Value(_category),
          weatherLocationId: Value(locId),
          geofenceZoneId: Value(geoId),
          notifyHour: Value(_notifyHour),
          notifyMinute: Value(_notifyMinute),
          cooldownHours: Value(_cooldownHours),
          createdAtUtc: _existingCreatedUtc ?? nowMs,
          updatedAtUtc: nowMs,
        ),
        ruleCompanion: TriggerRulesCompanion.insert(
          id: ruleId,
          taskId: taskId,
          rootRuleType: ast.typeKey,
          ruleJson: jsonEncode(ast.toJson()),
          summaryText: RuleFormatter.format(ast),
          updatedAtUtc: nowMs,
        ),
      );

      await ref.read(evaluationOrchestratorProvider).evaluateAndReconcile(
            syncWeatherIfNeeded: ast.requiresWeather,
            emitImmediateAlerts: false,
          );

      if (mounted) context.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_isDirty) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard unsaved reminder?'),
        content: const Text('Your rule edits will not be saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final weatherLocations =
        ref.watch(weatherLocationsProvider).valueOrNull ?? const [];
    final geofences = ref.watch(geofenceZonesProvider).valueOrNull ?? const [];
    final weatherWindow =
        ref.watch(liveWeatherWindowProvider).valueOrNull ??
            const WeatherWindow.empty();
    final geofenceSnap =
        ref.watch(liveGeofenceSnapshotProvider).valueOrNull ??
            const GeofenceStateSnapshot.empty();
    final prefs =
        ref.watch(appPreferencesProvider).valueOrNull ?? const AppPreferences();

    final draftAst = _buildRuleAst();
    final previewEval = ref.read(ruleEvaluatorProvider).evaluate(
          TaskEvaluationInput(
            taskId: 'preview',
            title: _titleController.text.trim().isEmpty
                ? 'Draft reminder'
                : _titleController.text.trim(),
            createdAtUtc: ref.read(clockProvider).nowUtc(),
            rule: draftAst,
            ianaTimezone: prefs.lastKnownTimezone,
            notifyHour: _notifyHour,
            notifyMinute: _notifyMinute,
            cooldownHours: _cooldownHours,
            weather: weatherWindow,
            geofences: geofenceSnap,
            quietHours: prefs.toQuietHoursConfig(),
          ),
        );

    return PopScope(
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          context.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.taskId == null ? 'New Reminder' : 'Edit Reminder'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save'),
              ),
            ),
          ],
        ),
        body: !_loadedInitial
            ? const Center(child: CircularProgressIndicator())
            : AdaptivePageBody(
                child: Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.only(bottom: AppSpacing.xl),
                    children: [
                      if (widget.taskId == null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Quick Templates',
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        SizedBox(
                          height: 48,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: StarterTemplates.all.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: AppSpacing.sm),
                            itemBuilder: (_, idx) {
                              final tpl = StarterTemplates.all[idx];
                              return ActionChip(
                                label: Text(tpl.title),
                                onPressed: () => _applyTemplate(tpl),
                              );
                            },
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _titleController,
                        decoration: const InputDecoration(
                          labelText: 'What should we remind you to do? *',
                          hintText: 'e.g. Water the garden',
                        ),
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setState(() => _isDirty = true),
                        validator: (val) => (val == null || val.trim().isEmpty)
                            ? 'Enter a short reminder title'
                            : null,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      TextFormField(
                        controller: _notesController,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                          hintText: 'Part number, store aisle, or care tips',
                        ),
                        maxLines: 2,
                        onChanged: (_) => setState(() => _isDirty = true),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        'Category',
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          for (final key in const [
                            'GARDEN',
                            'HOME',
                            'POOL_OUTDOOR',
                            'AUTO',
                            'ERRANDS',
                            'GENERAL',
                          ])
                            ChoiceChip(
                              avatar: ExcludeSemantics(
                                child: Icon(categoryIcon(key), size: 16),
                              ),
                              label: Text(categoryLabel(key)),
                              selected: _category == key,
                              onSelected: (_) => setState(() {
                                _category = key;
                                _isDirty = true;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            'Trigger Conditions',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (_clauses.length > 1)
                            SegmentedButton<CompoundLogic>(
                              segments: const [
                                ButtonSegment(
                                  value: CompoundLogic.all,
                                  label: Text('ALL (AND)'),
                                ),
                                ButtonSegment(
                                  value: CompoundLogic.any,
                                  label: Text('ANY (OR)'),
                                ),
                              ],
                              selected: {_logic},
                              onSelectionChanged: (sel) => setState(() {
                                _logic = sel.first;
                                _isDirty = true;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Remind me when:',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              for (var i = 0; i < _clauses.length; i++) ...[
                                if (i > 0)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      _logic == CompoundLogic.all
                                          ? 'AND'
                                          : 'OR',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge
                                          ?.copyWith(color: c.primary),
                                    ),
                                  ),
                                _ClauseChipRow(
                                  clause: _clauses[i],
                                  canDelete: _clauses.length > 1,
                                  onEdit: () => _editClauseSheet(i, geofences),
                                  onToggleNot: () => setState(() {
                                    _clauses[i] = _ClauseItem(
                                      rule: _clauses[i].rule,
                                      negated: !_clauses[i].negated,
                                    );
                                    _isDirty = true;
                                  }),
                                  onDelete: () => setState(() {
                                    _clauses.removeAt(i);
                                    _isDirty = true;
                                  }),
                                ),
                              ],
                              if (_clauses.length < 3) ...[
                                const SizedBox(height: AppSpacing.md),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _addClauseSheet(geofences),
                                  icon: const ExcludeSemantics(
                                    child: Icon(Icons.add, size: 18),
                                  ),
                                  label: const Text('Add condition'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Card(
                        color: c.muted,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  ExcludeSemantics(
                                    child: Icon(
                                      Icons.insights_outlined,
                                      size: 16,
                                      color: c.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      'Live Evaluation Preview',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelLarge,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  RuleStatusBadge(status: previewEval.status),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                previewEval.explanationText,
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Card(
                        child: ExpansionTile(
                          title: Text(
                            'Delivery & Location Safeguards',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                          childrenPadding: const EdgeInsets.all(AppSpacing.md),
                          children: [
                            if (draftAst.requiresWeather &&
                                weatherLocations.isNotEmpty) ...[
                              DropdownButtonFormField<String>(
                                initialValue: _selectedLocationId ??
                                    weatherLocations.first.id,
                                decoration: const InputDecoration(
                                  labelText: 'Weather Region',
                                ),
                                items: [
                                  for (final loc in weatherLocations)
                                    DropdownMenuItem(
                                      value: loc.id,
                                      child: Text(loc.name),
                                    ),
                                ],
                                onChanged: (val) => setState(() {
                                  _selectedLocationId = val;
                                  _isDirty = true;
                                }),
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Preferred alert time'),
                              subtitle: Text(
                                '${_notifyHour.toString().padLeft(2, '0')}:${_notifyMinute.toString().padLeft(2, '0')}',
                              ),
                              trailing: TextButton(
                                onPressed: () async {
                                  final picked = await showTimePicker(
                                    context: context,
                                    initialTime: TimeOfDay(
                                      hour: _notifyHour,
                                      minute: _notifyMinute,
                                    ),
                                  );
                                  if (picked != null) {
                                    setState(() {
                                      _notifyHour = picked.hour;
                                      _notifyMinute = picked.minute;
                                      _isDirty = true;
                                    });
                                  }
                                },
                                child: const Text('Change'),
                              ),
                            ),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text('Notification cooldown (hours)'),
                                ),
                                DropdownButton<int>(
                                  value: _cooldownHours,
                                  items: const [
                                    DropdownMenuItem(
                                      value: 0,
                                      child: Text('None'),
                                    ),
                                    DropdownMenuItem(
                                      value: 12,
                                      child: Text('12h'),
                                    ),
                                    DropdownMenuItem(
                                      value: 24,
                                      child: Text('24h'),
                                    ),
                                    DropdownMenuItem(
                                      value: 48,
                                      child: Text('48h'),
                                    ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() {
                                        _cooldownHours = v;
                                        _isDirty = true;
                                      });
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Future<void> _addClauseSheet(List<GeofenceZone> geofences) async {
    final chosen = await showModalBottomSheet<TriggerRule>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppSpacing.md),
          children: [
            Text(
              'Add Condition Type',
              style: Theme.of(ctx).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.schedule_outlined),
              title: const Text('Elapsed Time Since Done'),
              subtitle: const Text('Days, weeks, months, or years'),
              onTap: () => Navigator.of(ctx).pop(
                const IntervalRule(
                  intervalValue: 2,
                  intervalUnit: IntervalUnit.months,
                ),
              ),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.water_drop_outlined),
              title: const Text('Dry Spell Streak'),
              subtitle: const Text('Consecutive days without meaningful rain'),
              onTap: () => Navigator.of(ctx).pop(
                const DrySpellStreakRule(consecutiveDays: 3),
              ),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.thermostat_outlined),
              title: const Text('Weather Threshold'),
              subtitle: const Text('Frost, cold snap, rain total, or wind'),
              onTap: () => Navigator.of(ctx).pop(
                const WeatherThresholdRule(
                  metric: WeatherMetric.minTempC,
                  operator: ComparisonOperator.lte,
                  threshold: 1.0,
                  windowScope: WeatherWindowScope.tonightOvernight,
                  windowDuration: 1,
                  aggregation: WeatherAggregation.min,
                  leadTimeHours: 12,
                ),
              ),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.date_range_outlined),
              title: const Text('Season Window'),
              subtitle: const Text('Only active during spring, autumn, etc.'),
              onTap: () => Navigator.of(ctx).pop(
                const SeasonWindowRule(seasonPreset: SeasonPreset.spring),
              ),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.place_outlined),
              title: const Text('Near Saved Place (Geofence)'),
              subtitle: Text(
                geofences.isEmpty
                    ? 'Add places in Settings first'
                    : 'Trigger near ${geofences.first.name}',
              ),
              onTap: () => Navigator.of(ctx).pop(
                GeofenceProximityRule(
                  zoneId: geofences.isEmpty
                      ? 'shop-default'
                      : geofences.first.id,
                  zoneName: geofences.isEmpty
                      ? 'Saved Shop'
                      : geofences.first.name,
                ),
              ),
            ),
            ListTile(
              minTileHeight: 56,
              leading: const Icon(Icons.work_outline),
              title: const Text('Time / Commute Window'),
              subtitle: const Text('Use with NOT to suppress during commute'),
              onTap: () => Navigator.of(ctx).pop(
                const TimeContextWindowRule(
                  daysOfWeek: [1, 2, 3, 4, 5],
                  startMinutesSinceMidnight: 7 * 60 + 30,
                  endMinutesSinceMidnight: 9 * 60 + 30,
                  label: 'Way to work',
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      setState(() {
        _clauses.add(
          _ClauseItem(
            rule: chosen,
            negated: chosen is TimeContextWindowRule,
          ),
        );
        _isDirty = true;
      });
    }
  }

  Future<void> _editClauseSheet(int index, List<GeofenceZone> geofences) async {
    final current = _clauses[index].rule;
    final updated = await showModalBottomSheet<TriggerRule>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _ClauseEditorSheet(
        initialRule: current,
        geofences: geofences,
      ),
    );
    if (updated != null) {
      setState(() {
        _clauses[index] = _ClauseItem(
          rule: updated,
          negated: _clauses[index].negated,
        );
        _isDirty = true;
      });
    }
  }
}

class _ClauseChipRow extends StatelessWidget {
  const _ClauseChipRow({
    required this.clause,
    required this.canDelete,
    required this.onEdit,
    required this.onToggleNot,
    required this.onDelete,
  });

  final _ClauseItem clause;
  final bool canDelete;
  final VoidCallback onEdit;
  final VoidCallback onToggleNot;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final label = RuleFormatter.format(clause.rule);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          if (clause.negated) ...[
            Semantics(
              button: true,
              label: 'Condition negated (NOT). Tap to remove negation.',
              child: ActionChip(
                onPressed: onToggleNot,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                label: const Text('NOT'),
                backgroundColor: c.warningContainer,
                labelStyle: TextStyle(
                  color: c.onWarningContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Semantics(
              button: true,
              label: 'Edit condition: $label',
              child: InkWell(
                onTap: onEdit,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: c.onPrimaryContainer,
                            ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: clause.negated ? 'Remove NOT' : 'Negate (NOT)',
            onPressed: onToggleNot,
            icon: Icon(
              Icons.block_outlined,
              size: 18,
              color: clause.negated ? c.warning : c.onPrimaryContainer,
            ),
          ),
          IconButton(
            tooltip: 'Edit condition',
            onPressed: onEdit,
            icon: Icon(
              Icons.tune_outlined,
              size: 18,
              color: c.onPrimaryContainer,
            ),
          ),
          if (canDelete)
            IconButton(
              tooltip: 'Remove condition',
              onPressed: onDelete,
              icon: Icon(
                Icons.delete_outline,
                size: 18,
                color: c.destructive,
              ),
            ),
        ],
      ),
    );
  }
}

class _ClauseEditorSheet extends StatefulWidget {
  const _ClauseEditorSheet({
    required this.initialRule,
    required this.geofences,
  });

  final TriggerRule initialRule;
  final List<GeofenceZone> geofences;

  @override
  State<_ClauseEditorSheet> createState() => _ClauseEditorSheetState();
}

class _ClauseEditorSheetState extends State<_ClauseEditorSheet> {
  late int _numValue;
  late double _threshold;
  late IntervalUnit _intervalUnit;
  late WeatherMetric _metric;
  late ComparisonOperator _operator;
  late WeatherWindowScope _scope;
  late WeatherAggregation _aggregation;
  late int _leadHours;
  late SeasonPreset _season;
  late String _zoneId;
  late String _zoneName;
  late int _startMinutes;
  late int _endMinutes;
  late Set<int> _days;

  @override
  void initState() {
    super.initState();
    _numValue = 2;
    _threshold = 1.0;
    _intervalUnit = IntervalUnit.months;
    _metric = WeatherMetric.minTempC;
    _operator = ComparisonOperator.lte;
    _scope = WeatherWindowScope.tonightOvernight;
    _aggregation = WeatherAggregation.min;
    _leadHours = 12;
    _season = SeasonPreset.spring;
    _zoneId = widget.geofences.isNotEmpty
        ? widget.geofences.first.id
        : 'shop-default';
    _zoneName = widget.geofences.isNotEmpty
        ? widget.geofences.first.name
        : 'Saved Shop';
    _startMinutes = 7 * 60 + 30;
    _endMinutes = 9 * 60 + 30;
    _days = {1, 2, 3, 4, 5};

    switch (widget.initialRule) {
      case IntervalRule r:
        _numValue = r.intervalValue;
        _intervalUnit = r.intervalUnit;
      case DrySpellStreakRule r:
        _numValue = r.consecutiveDays;
        _threshold = r.maxDailyPrecipitationMm;
      case WeatherThresholdRule r:
        _metric = r.metric;
        _operator = r.operator;
        _threshold = r.threshold;
        _scope = r.windowScope;
        _numValue = r.windowDuration;
        _aggregation = r.aggregation;
        _leadHours = r.leadTimeHours;
      case SeasonWindowRule r:
        _season = r.seasonPreset;
      case GeofenceProximityRule r:
        _zoneId = r.zoneId;
        _zoneName = r.zoneName;
        _numValue = r.minDwellSeconds;
      case TimeContextWindowRule r:
        _days = r.daysOfWeek.toSet();
        _startMinutes = r.startMinutesSinceMidnight;
        _endMinutes = r.endMinutesSinceMidnight;
      case CompoundRule _:
      case NotRule _:
        break;
    }
  }

  TriggerRule _buildUpdated() => switch (widget.initialRule) {
        IntervalRule _ => IntervalRule(
            intervalValue: _numValue.clamp(1, 365),
            intervalUnit: _intervalUnit,
          ),
        DrySpellStreakRule _ => DrySpellStreakRule(
            consecutiveDays: _numValue.clamp(1, 14),
            maxDailyPrecipitationMm: _threshold,
          ),
        WeatherThresholdRule _ => WeatherThresholdRule(
            metric: _metric,
            operator: _operator,
            threshold: _threshold,
            windowScope: _scope,
            windowDuration: _numValue.clamp(1, 14),
            aggregation: _aggregation,
            leadTimeHours: _leadHours,
          ),
        SeasonWindowRule _ => SeasonWindowRule(seasonPreset: _season),
        GeofenceProximityRule _ => GeofenceProximityRule(
            zoneId: _zoneId,
            zoneName: _zoneName,
            minDwellSeconds: _numValue,
          ),
        TimeContextWindowRule _ => TimeContextWindowRule(
            daysOfWeek: (_days.toList()..sort()),
            startMinutesSinceMidnight: _startMinutes,
            endMinutesSinceMidnight: _endMinutes,
            label: 'Excluded window',
          ),
        _ => widget.initialRule,
      };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.md + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Configure Condition',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.md),
            if (widget.initialRule is IntervalRule) ...[
              Row(
                children: [
                  Expanded(
                    child: Text('Every $_numValue'),
                  ),
                  IconButton(
                    onPressed: _numValue > 1
                        ? () => setState(() => _numValue--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _numValue++),
                    icon: const Icon(Icons.add),
                  ),
                  DropdownButton<IntervalUnit>(
                    value: _intervalUnit,
                    items: const [
                      DropdownMenuItem(
                        value: IntervalUnit.days,
                        child: Text('Days'),
                      ),
                      DropdownMenuItem(
                        value: IntervalUnit.weeks,
                        child: Text('Weeks'),
                      ),
                      DropdownMenuItem(
                        value: IntervalUnit.months,
                        child: Text('Months'),
                      ),
                      DropdownMenuItem(
                        value: IntervalUnit.years,
                        child: Text('Years'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _intervalUnit = v);
                    },
                  ),
                ],
              ),
            ] else if (widget.initialRule is DrySpellStreakRule) ...[
              Row(
                children: [
                  Expanded(child: Text('Consecutive dry days: $_numValue')),
                  IconButton(
                    onPressed: _numValue > 1
                        ? () => setState(() => _numValue--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  IconButton(
                    onPressed: _numValue < 14
                        ? () => setState(() => _numValue++)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              Text(
                'Ignore trace rain up to ${_threshold.toStringAsFixed(1)} mm/day',
              ),
              Slider(
                value: _threshold.clamp(0, 5),
                min: 0,
                max: 5,
                divisions: 10,
                onChanged: (v) => setState(() => _threshold = v),
              ),
            ] else if (widget.initialRule is WeatherThresholdRule) ...[
              DropdownButtonFormField<WeatherMetric>(
                initialValue: _metric,
                decoration: const InputDecoration(labelText: 'Weather metric'),
                items: const [
                  DropdownMenuItem(
                    value: WeatherMetric.minTempC,
                    child: Text('Min temperature (°C)'),
                  ),
                  DropdownMenuItem(
                    value: WeatherMetric.maxTempC,
                    child: Text('Max temperature (°C)'),
                  ),
                  DropdownMenuItem(
                    value: WeatherMetric.precipitationSumMm,
                    child: Text('Total rain (mm)'),
                  ),
                  DropdownMenuItem(
                    value: WeatherMetric.windGustMaxKmh,
                    child: Text('Wind gusts (km/h)'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _metric = v);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  DropdownButton<ComparisonOperator>(
                    value: _operator,
                    items: const [
                      DropdownMenuItem(
                        value: ComparisonOperator.lte,
                        child: Text('≤'),
                      ),
                      DropdownMenuItem(
                        value: ComparisonOperator.lt,
                        child: Text('<'),
                      ),
                      DropdownMenuItem(
                        value: ComparisonOperator.gte,
                        child: Text('≥'),
                      ),
                      DropdownMenuItem(
                        value: ComparisonOperator.gt,
                        child: Text('>'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _operator = v);
                    },
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      'Threshold: ${_threshold.toStringAsFixed(1)}',
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _threshold -= 1.0),
                    icon: const Icon(Icons.remove),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _threshold += 1.0),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              DropdownButtonFormField<WeatherWindowScope>(
                initialValue: _scope,
                decoration: const InputDecoration(labelText: 'Time window'),
                items: const [
                  DropdownMenuItem(
                    value: WeatherWindowScope.tonightOvernight,
                    child: Text('Overnight tonight'),
                  ),
                  DropdownMenuItem(
                    value: WeatherWindowScope.pastDays,
                    child: Text('Past days'),
                  ),
                  DropdownMenuItem(
                    value: WeatherWindowScope.nextHours,
                    child: Text('Next hours'),
                  ),
                  DropdownMenuItem(
                    value: WeatherWindowScope.nextDays,
                    child: Text('Next days'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _scope = v);
                },
              ),
            ] else if (widget.initialRule is SeasonWindowRule) ...[
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final s in const [
                    SeasonPreset.spring,
                    SeasonPreset.summer,
                    SeasonPreset.autumn,
                    SeasonPreset.winter,
                  ])
                    ChoiceChip(
                      label: Text(s.name.toUpperCase()),
                      selected: _season == s,
                      onSelected: (_) => setState(() => _season = s),
                    ),
                ],
              ),
            ] else if (widget.initialRule is GeofenceProximityRule) ...[
              if (widget.geofences.isEmpty)
                const Text(
                  'Create saved places under Settings → Saved Places first.',
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: widget.geofences.any((g) => g.id == _zoneId)
                      ? _zoneId
                      : widget.geofences.first.id,
                  decoration: const InputDecoration(labelText: 'Saved place'),
                  items: [
                    for (final g in widget.geofences)
                      DropdownMenuItem(value: g.id, child: Text(g.name)),
                  ],
                  onChanged: (val) {
                    if (val == null) return;
                    final z =
                        widget.geofences.firstWhere((g) => g.id == val);
                    setState(() {
                      _zoneId = z.id;
                      _zoneName = z.name;
                    });
                  },
                ),
            ] else if (widget.initialRule is TimeContextWindowRule) ...[
              Wrap(
                spacing: 6,
                children: [
                  for (final entry in const {
                    1: 'Mon',
                    2: 'Tue',
                    3: 'Wed',
                    4: 'Thu',
                    5: 'Fri',
                    6: 'Sat',
                    7: 'Sun',
                  }.entries)
                    FilterChip(
                      label: Text(entry.value),
                      selected: _days.contains(entry.key),
                      onSelected: (on) => setState(() {
                        if (on) {
                          _days.add(entry.key);
                        } else if (_days.length > 1) {
                          _days.remove(entry.key);
                        }
                      }),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(
                            hour: _startMinutes ~/ 60,
                            minute: _startMinutes % 60,
                          ),
                        );
                        if (t != null) {
                          setState(
                            () => _startMinutes = t.hour * 60 + t.minute,
                          );
                        }
                      },
                      child: Text(
                        'From ${(_startMinutes ~/ 60).toString().padLeft(2, '0')}:${(_startMinutes % 60).toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        final t = await showTimePicker(
                          context: context,
                          initialTime: TimeOfDay(
                            hour: _endMinutes ~/ 60,
                            minute: _endMinutes % 60,
                          ),
                        );
                        if (t != null) {
                          setState(() => _endMinutes = t.hour * 60 + t.minute);
                        }
                      },
                      child: Text(
                        'To ${(_endMinutes ~/ 60).toString().padLeft(2, '0')}:${(_endMinutes % 60).toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(_buildUpdated()),
                child: const Text('Apply'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
