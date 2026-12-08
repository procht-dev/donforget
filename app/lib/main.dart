import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app.dart';
import 'core/background/background_worker.dart';
import 'core/notifications/flutter_notification_gateway.dart';
import 'core/providers/app_providers.dart';
import 'core/routing/app_router.dart';
import 'core/time/iana_timezone_converter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await IanaTimeZoneConverter.ensureInitialized();

  final router = createAppRouter();
  final gateway = FlutterNotificationGateway();
  final container = ProviderContainer(
    overrides: [
      notificationGatewayProvider.overrideWithValue(gateway),
    ],
  );

  await gateway.initialize(
    onForegroundResponse: (NotificationResponse response) async {
      await _handleNotificationResponse(container, router, response);
    },
    onBackgroundResponse: donforgetNotificationBackgroundHandler,
  );

  try {
    await gateway.requestNotificationPermissions();
    await BackgroundScheduler.initializeAndRegister();
  } catch (_) {
    // Non-mobile test runners or denied permissions degrade gracefully.
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: DonforgetApp(router: router),
    ),
  );
}

Future<void> _handleNotificationResponse(
  ProviderContainer container,
  GoRouter router,
  NotificationResponse response,
) async {
  final raw = response.payload;
  if (raw == null || raw.isEmpty) return;
  try {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final taskId = map['taskId'] as String?;
    if (taskId == null || taskId == 'diagnostic-test') return;

    final tracker = container.read(completionTrackerProvider);
    if (response.actionId == kActionMarkDone) {
      await tracker.markDone(taskId);
    } else if (response.actionId == kActionSnooze1Day) {
      await tracker.snooze(taskId, const Duration(days: 1));
    } else {
      router.push(AppRoutes.taskDetail(taskId));
    }
  } catch (_) {}
}
