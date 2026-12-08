import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/database/app_database.dart';
import '../../core/notifications/flutter_notification_gateway.dart';
import '../../core/orchestration/evaluation_orchestrator.dart';
import '../../core/providers/app_providers.dart';
import '../../core/settings/app_preferences.dart';
import '../../core/theme/donforget_theme.dart';
import '../../core/widgets/responsive_scaffold.dart';
import '../weather/weather_provider.dart';
import '../weather/weather_sync_coordinator.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _cityQueryController = TextEditingController();
  List<GeocodedPlace> _searchResults = const [];
  bool _searching = false;
  bool _detectingGps = false;
  bool _runningEval = false;
  NotificationPermissionStatus? _permStatus;

  static const _uuid = Uuid();

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  Future<void> _loadPermissions() async {
    final gateway = ref.read(notificationGatewayProvider);
    if (gateway is FlutterNotificationGateway) {
      final status = await gateway.checkPermissions();
      if (mounted) setState(() => _permStatus = status);
    }
  }

  @override
  void dispose() {
    _cityQueryController.dispose();
    super.dispose();
  }

  Future<void> _searchCities() async {
    final query = _cityQueryController.text.trim();
    if (query.length < 2) return;
    setState(() => _searching = true);
    try {
      final results = await ref.read(weatherProvider).searchPlaces(query);
      if (mounted) setState(() => _searchResults = results);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Search failed (offline?): $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _saveWeatherLocation({
    required String name,
    required double lat,
    required double lon,
    required String ianaTz,
  }) async {
    final db = ref.read(appDatabaseProvider);
    final nowMs = ref.read(clockProvider).nowUtc().millisecondsSinceEpoch;
    final roundedLat = WeatherSyncCoordinator.roundCoordinate(lat);
    final roundedLon = WeatherSyncCoordinator.roundCoordinate(lon);
    await db.upsertWeatherLocation(
      WeatherLocationsCompanion.insert(
        id: _uuid.v4(),
        name: name,
        latitude: lat,
        longitude: lon,
        roundedLat: roundedLat,
        roundedLon: roundedLon,
        ianaTimezone: Value(ianaTz),
        hemisphere: Value(lat < 0 ? 'SOUTH' : 'NORTH'),
        isDefault: const Value(true),
        createdAtUtc: nowMs,
        updatedAtUtc: nowMs,
      ),
    );
    await ref
        .read(evaluationOrchestratorProvider)
        .evaluateAndReconcile(forceWeatherSync: true, emitImmediateAlerts: false);
    if (mounted) {
      setState(() => _searchResults = const []);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved "$name" ($roundedLat, $roundedLon)')),
      );
    }
  }

  Future<void> _detectOneShotGps() async {
    setState(() => _detectingGps = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Location permission denied. Search by city name instead.'),
            ),
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 10),
        ),
      );
      final prefs =
          ref.read(appPreferencesProvider).valueOrNull ?? const AppPreferences();
      await _saveWeatherLocation(
        name: 'Current Region',
        lat: pos.latitude,
        lon: pos.longitude,
        ianaTz: prefs.lastKnownTimezone,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not detect GPS: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _detectingGps = false);
    }
  }

  Future<void> _updatePrefs(AppPreferences updated) async {
    final nowMs = ref.read(clockProvider).nowUtc().millisecondsSinceEpoch;
    await ref.read(appDatabaseProvider).setSetting(
          kPrefsSettingKey,
          updated.toJsonString(),
          nowMs,
        );
    await ref.read(evaluationOrchestratorProvider).evaluateAndReconcile(
          syncWeatherIfNeeded: false,
          emitImmediateAlerts: false,
        );
  }

  Future<void> _addPlaceDialog() async {
    final nameCtrl = TextEditingController();
    var zoneType = 'SHOP';
    var radius = 200;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Add Saved Place'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Place name',
                  hintText: 'e.g. Hardware Store',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<String>(
                initialValue: zoneType,
                decoration: const InputDecoration(labelText: 'Type'),
                items: const [
                  DropdownMenuItem(value: 'SHOP', child: Text('Shop / Errand')),
                  DropdownMenuItem(value: 'WORK', child: Text('Work')),
                  DropdownMenuItem(value: 'HOME', child: Text('Home')),
                ],
                onChanged: (v) {
                  if (v != null) setModalState(() => zoneType = v);
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('Radius: ${radius}m (min 150m for battery)'),
              Slider(
                value: radius.toDouble(),
                min: 150,
                max: 1000,
                divisions: 17,
                onChanged: (v) => setModalState(() => radius = v.round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (saved != true || name.isEmpty) return;

    final db = ref.read(appDatabaseProvider);
    final nowMs = ref.read(clockProvider).nowUtc().millisecondsSinceEpoch;
    final defLoc = await db.getDefaultWeatherLocation();
    await db.upsertGeofenceZone(
      GeofenceZonesCompanion.insert(
        id: _uuid.v4(),
        name: name,
        zoneType: Value(zoneType),
        latitude: defLoc?.latitude ?? 0.0,
        longitude: defLoc?.longitude ?? 0.0,
        radiusMeters: Value(radius),
        createdAtUtc: nowMs,
        updatedAtUtc: nowMs,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.dfColors;
    final prefs =
        ref.watch(appPreferencesProvider).valueOrNull ?? const AppPreferences();
    final locations =
        ref.watch(weatherLocationsProvider).valueOrNull ?? const [];
    final zones = ref.watch(geofenceZonesProvider).valueOrNull ?? const [];
    final pendingCount =
        ref.watch(scheduledNotificationCountProvider).valueOrNull ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings & Diagnostics')),
      body: AdaptivePageBody(
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          children: [
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Weather Region (Privacy Rounded)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _cityQueryController,
                            decoration: const InputDecoration(
                              labelText: 'Search city or town',
                              hintText: 'e.g. Portland, Seattle, Austin',
                            ),
                            onSubmitted: (_) => _searchCities(),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        FilledButton(
                          onPressed: _searching ? null : _searchCities,
                          child: _searching
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Search'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    OutlinedButton.icon(
                      onPressed: _detectingGps ? null : _detectOneShotGps,
                      icon: const ExcludeSemantics(
                        child: Icon(Icons.my_location_outlined, size: 18),
                      ),
                      label: Text(
                        _detectingGps
                            ? 'Detecting once...'
                            : 'Use Current Location Once',
                      ),
                    ),
                    for (final place in _searchResults)
                      ListTile(
                        title: Text(place.displayLabel),
                        subtitle: Text(
                          '${place.ianaTimezone} · (${place.latitude.toStringAsFixed(2)}, ${place.longitude.toStringAsFixed(2)})',
                        ),
                        trailing: const Text('Select'),
                        onTap: () => _saveWeatherLocation(
                          name: place.name,
                          lat: place.latitude,
                          lon: place.longitude,
                          ianaTz: place.ianaTimezone,
                        ),
                      ),
                    if (locations.isNotEmpty) ...[
                      const Divider(height: 24),
                      for (final loc in locations)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: ExcludeSemantics(
                            child: Icon(
                              Icons.place_outlined,
                              color: loc.isDefault ? c.primary : null,
                            ),
                          ),
                          title: Text(loc.name),
                          subtitle: Text(
                            'Rounded (${loc.roundedLat}, ${loc.roundedLon}) · ${loc.ianaTimezone}',
                          ),
                          trailing: loc.isDefault
                              ? const Chip(label: Text('Default'))
                              : null,
                        ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      ref.read(weatherProvider).attributionText,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Saved Places (Geofencing)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: _addPlaceDialog,
                  icon: const ExcludeSemantics(
                    child: Icon(Icons.add, size: 18),
                  ),
                  label: const Text('Add place'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: zones.isEmpty
                    ? Text(
                        'No saved places yet. Add a shop or work location for proximity + commute rules.',
                        style: Theme.of(context).textTheme.bodyMedium,
                      )
                    : Column(
                        children: [
                          for (final z in zones)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    z.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${z.zoneType} · ${z.radiusMeters}m · Last: ${z.lastEventType}',
                                    style:
                                        Theme.of(context).textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  SegmentedButton<String>(
                                    segments: const [
                                      ButtonSegment(
                                        value: 'DWELL',
                                        label: Text('Arrive'),
                                      ),
                                      ButtonSegment(
                                        value: 'EXIT',
                                        label: Text('Leave'),
                                      ),
                                    ],
                                    selected: {
                                      z.lastEventType == 'DWELL' ||
                                              z.lastEventType == 'ENTER'
                                          ? 'DWELL'
                                          : 'EXIT',
                                    },
                                    onSelectionChanged: (sel) async {
                                      final ev = sel.first;
                                      final db = ref.read(appDatabaseProvider);
                                      final nowMs = ref
                                          .read(clockProvider)
                                          .nowUtc()
                                          .millisecondsSinceEpoch;
                                      await db.recordGeofenceEvent(
                                        event: GeofenceEventsCompanion.insert(
                                          id: _uuid.v4(),
                                          zoneId: z.id,
                                          eventType: ev,
                                          occurredAtUtc: nowMs,
                                          source: const Value('MANUAL_TEST'),
                                        ),
                                        zoneId: z.id,
                                        eventType: ev,
                                        occurredAtUtcMs: nowMs,
                                      );
                                      await ref
                                          .read(evaluationOrchestratorProvider)
                                          .evaluateAndReconcile(
                                            syncWeatherIfNeeded: false,
                                            emitImmediateAlerts: true,
                                          );
                                    },
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Units & Quiet Hours',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Card(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Measurement units',
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        SegmentedButton<UnitSystem>(
                          segments: const [
                            ButtonSegment(
                              value: UnitSystem.metric,
                              label: Text('°C / mm'),
                            ),
                            ButtonSegment(
                              value: UnitSystem.imperial,
                              label: Text('°F / in'),
                            ),
                          ],
                          selected: {prefs.unitSystem},
                          onSelectionChanged: (s) => _updatePrefs(
                            prefs.copyWith(unitSystem: s.first),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Quiet Hours'),
                    subtitle: Text(
                      '${(prefs.quietStartMinutes ~/ 60).toString().padLeft(2, '0')}:${(prefs.quietStartMinutes % 60).toString().padLeft(2, '0')} – ${(prefs.quietEndMinutes ~/ 60).toString().padLeft(2, '0')}:${(prefs.quietEndMinutes % 60).toString().padLeft(2, '0')}',
                    ),
                    value: prefs.quietHoursEnabled,
                    onChanged: (v) => _updatePrefs(
                      prefs.copyWith(quietHoursEnabled: v),
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Group same-minute notifications'),
                    value: prefs.groupNotifications,
                    onChanged: (v) => _updatePrefs(
                      prefs.copyWith(groupNotifications: v),
                    ),
                  ),
                  const Divider(height: 1),
                  SwitchListTile(
                    title: const Text('Exact alarm delivery (Android opt-in)'),
                    subtitle: const Text(
                      'Default inexact alarms save battery without special permissions',
                    ),
                    value: prefs.exactAlarmsEnabled,
                    onChanged: (v) async {
                      if (v) {
                        final gw = ref.read(notificationGatewayProvider);
                        if (gw is FlutterNotificationGateway) {
                          await gw.requestExactAlarmPermission();
                        }
                      }
                      await _updatePrefs(
                        prefs.copyWith(exactAlarmsEnabled: v),
                      );
                      await _loadPermissions();
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'System Health & Diagnostics',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Notification permission: ${_permStatus?.notificationsAllowed == false ? 'Disabled' : 'Enabled'}',
                          ),
                        ),
                        if (_permStatus?.notificationsAllowed == false)
                          TextButton(
                            onPressed: () async {
                              final gw = ref.read(notificationGatewayProvider);
                              if (gw is FlutterNotificationGateway) {
                                await gw.requestNotificationPermissions();
                                await _loadPermissions();
                              }
                            },
                            child: const Text('Enable'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('Device timezone: ${prefs.lastKnownTimezone}'),
                    const SizedBox(height: 4),
                    Text('Scheduled OS alerts: $pendingCount (iOS cap 60)'),
                    const SizedBox(height: 4),
                    Text(
                      'Last background sync: ${prefs.lastBackgroundResult ?? 'Pending OS schedule'}',
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        FilledButton.icon(
                          onPressed: _runningEval
                              ? null
                              : () async {
                                  setState(() => _runningEval = true);
                                  try {
                                    final report = await ref
                                        .read(evaluationOrchestratorProvider)
                                        .evaluateAndReconcile(
                                          forceWeatherSync: true,
                                          emitImmediateAlerts: true,
                                        );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Evaluated ${report.evaluatedTasks} tasks (${report.dueNowCount} due, ${report.scheduledCount} queued)',
                                          ),
                                        ),
                                      );
                                    }
                                  } finally {
                                    if (mounted) {
                                      setState(() => _runningEval = false);
                                    }
                                  }
                                },
                          icon: const ExcludeSemantics(
                            child: Icon(Icons.play_arrow_outlined, size: 18),
                          ),
                          label: const Text('Run Evaluation Now'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await ref
                                .read(notificationGatewayProvider)
                                .showImmediate(
                                  id: 999999,
                                  title: 'donforget Test Alert',
                                  body:
                                      'Local notifications are configured and ready.',
                                  taskId: 'diagnostic-test',
                                );
                          },
                          icon: const ExcludeSemantics(
                            child: Icon(
                              Icons.notifications_active_outlined,
                              size: 18,
                            ),
                          ),
                          label: const Text('Send Test Alert'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Account & Multi-Device Sync (Phase 5)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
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
                            Icons.storage_outlined,
                            size: 18,
                            color: c.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Offline-First Local Mode Active',
                            style: Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'All reminders and completion logs are stored locally on this device. Optional Google Account sign-in for multi-device delta sync arrives in Phase 5.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
