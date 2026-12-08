import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../features/dashboard/dashboard_screen.dart';
import '../../features/rule_builder/rule_builder_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/task_detail/task_detail_screen.dart';

/// Type-safe route helpers avoiding dynamic untyped argument maps.
abstract final class AppRoutes {
  static String home() => '/';
  static String newRule({String? templateId}) => templateId == null
      ? '/builder'
      : '/builder?template=${Uri.encodeQueryComponent(templateId)}';
  static String editRule(String taskId) =>
      '/builder?taskId=${Uri.encodeQueryComponent(taskId)}';
  static String taskDetail(String taskId) =>
      '/task/${Uri.encodeComponent(taskId)}';
  static String settings() => '/settings';
}

GoRouter createAppRouter({GlobalKey<NavigatorState>? navigatorKey}) => GoRouter(
      navigatorKey: navigatorKey,
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const DashboardScreen(),
        ),
        GoRoute(
          path: '/builder',
          builder: (context, state) => RuleBuilderScreen(
            taskId: state.uri.queryParameters['taskId'],
            templateId: state.uri.queryParameters['template'],
          ),
        ),
        GoRoute(
          path: '/task/:taskId',
          builder: (context, state) => TaskDetailScreen(
            taskId: state.pathParameters['taskId']!,
          ),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsScreen(),
        ),
      ],
    );
