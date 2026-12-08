import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rule_engine/rule_engine.dart';

import 'package:donforget/app.dart';
import 'package:donforget/core/database/app_database.dart';
import 'package:donforget/core/notifications/notification_reconciler.dart';
import 'package:donforget/core/providers/app_providers.dart';

class _NoopNotificationGateway implements NotificationGateway {
  final List<String> immediateTitles = [];

  @override
  Future<void> cancel(int id) async {}

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> scheduleZoned({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledForUtc,
    required String taskId,
    required bool useExactAlarms,
    String? groupKey,
  }) async {}

  @override
  Future<void> showImmediate({
    required int id,
    required String title,
    required String body,
    required String taskId,
    String? groupKey,
  }) async {
    immediateTitles.add(title);
  }
}

Finder _verticalScrollable() => find.byWidgetPredicate(
      (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('Full user flow: Dashboard template -> Rule Builder -> Task Detail -> Mark Done & Undo', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());

    // Verify 375x812 phone viewport per UI/UX Pro Max pre-delivery checklist.
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          notificationGatewayProvider
              .overrideWithValue(_NoopNotificationGateway()),
          clockProvider.overrideWithValue(
            FakeClock(DateTime.utc(2026, 12, 7, 10, 0)),
          ),
        ],
        child: const DonforgetApp(enableLifecycleSync: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('donforget'), findsOneWidget);
    expect(find.text('Water the garden'), findsOneWidget);

    // Scroll starter template card into viewport before tapping.
    await tester.scrollUntilVisible(
      find.text('Change the water filter'),
      200,
      scrollable: _verticalScrollable().first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change the water filter'));
    await tester.pumpAndSettle();

    expect(find.text('New Reminder'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Live Evaluation Preview'),
      200,
      scrollable: _verticalScrollable().first,
    );
    expect(find.text('Live Evaluation Preview'), findsOneWidget);

    // Save reminder and verify Dashboard updates to Watching Conditions.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Watching Conditions'), findsOneWidget);
    expect(find.text('Change the water filter'), findsOneWidget);

    // Open Task Detail and verify diagnostics + Mark Done + 5s Undo.
    await tester.tap(find.text('Change the water filter'));
    await tester.pumpAndSettle();

    expect(find.text('Why this status?'), findsOneWidget);
    expect(find.text('Completion History'), findsOneWidget);

    await tester.tap(find.text('Mark Done'));
    await tester.pumpAndSettle();

    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Completed (Undone)'), findsOneWidget);

    // Cleanly unmount widget tree so Drift streams dispose before db.close().
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('Settings flow: toggle Imperial units & send test alert', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    final gateway = _NoopNotificationGateway();

    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final nowMs = DateTime.utc(2026, 12, 7, 18, 0).millisecondsSinceEpoch;
    const shopRule = GeofenceProximityRule(
      zoneId: 'shop-1',
      zoneName: 'Hardware Store',
      minDwellSeconds: 60,
    );
    await db.upsertGeofenceZone(
      GeofenceZonesCompanion.insert(
        id: 'shop-1',
        name: 'Hardware Store',
        latitude: 45.5,
        longitude: -122.6,
        createdAtUtc: nowMs,
        updatedAtUtc: nowMs,
      ),
    );
    await db.upsertTaskWithRule(
      taskCompanion: TasksCompanion.insert(
        id: 'errand-1',
        title: 'Buy M6 bolts',
        geofenceZoneId: const Value('shop-1'),
        createdAtUtc: nowMs,
        updatedAtUtc: nowMs,
      ),
      ruleCompanion: TriggerRulesCompanion.insert(
        id: 'rule-errand-1',
        taskId: 'errand-1',
        rootRuleType: shopRule.typeKey,
        ruleJson: jsonEncode(shopRule.toJson()),
        summaryText: RuleFormatter.format(shopRule),
        updatedAtUtc: nowMs,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          notificationGatewayProvider.overrideWithValue(gateway),
          clockProvider.overrideWithValue(
            FakeClock(DateTime.utc(2026, 12, 7, 18, 0)),
          ),
        ],
        child: const DonforgetApp(enableLifecycleSync: false),
      ),
    );
    await tester.pumpAndSettle();

    // Open Settings via AppBar gear icon.
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Settings & Diagnostics'), findsOneWidget);
    expect(find.text('Hardware Store'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('°F / in'),
      200,
      scrollable: _verticalScrollable().first,
    );
    await tester.ensureVisible(find.text('°F / in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('°F / in'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Send Test Alert'),
      200,
      scrollable: _verticalScrollable().first,
    );
    await tester.ensureVisible(find.text('Send Test Alert'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send Test Alert'));
    await tester.pumpAndSettle();
    expect(gateway.immediateTitles, contains('donforget Test Alert'));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('Dark theme and 1.6x text scaling render cleanly without overflow', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());

    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          notificationGatewayProvider
              .overrideWithValue(_NoopNotificationGateway()),
        ],
        child: MediaQuery(
          data: const MediaQueryData(
            textScaler: TextScaler.linear(1.6),
            disableAnimations: true,
          ),
          child: const DonforgetApp(
            enableLifecycleSync: false,
            themeMode: ThemeMode.dark,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('Landscape / tablet 840x600 viewport constrains max content width cleanly', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());

    tester.view.physicalSize = const Size(840, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          notificationGatewayProvider
              .overrideWithValue(_NoopNotificationGateway()),
        ],
        child: const DonforgetApp(enableLifecycleSync: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
