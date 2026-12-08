import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/providers/app_providers.dart';
import 'core/routing/app_router.dart';
import 'core/theme/donforget_theme.dart';
import 'core/time/iana_timezone_converter.dart';

class DonforgetApp extends ConsumerStatefulWidget {
  const DonforgetApp({
    super.key,
    this.enableLifecycleSync = true,
    this.router,
    this.themeMode = ThemeMode.system,
  });

  final bool enableLifecycleSync;
  final GoRouter? router;
  final ThemeMode themeMode;

  @override
  ConsumerState<DonforgetApp> createState() => _DonforgetAppState();
}

class _DonforgetAppState extends ConsumerState<DonforgetApp>
    with WidgetsBindingObserver {
  late final GoRouter _router;
  late final bool _ownsRouter;

  @override
  void initState() {
    super.initState();
    _ownsRouter = widget.router == null;
    _router = widget.router ?? createAppRouter();
    if (widget.enableLifecycleSync) {
      WidgetsBinding.instance.addObserver(this);
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncOnResume());
    }
  }

  @override
  void dispose() {
    if (_ownsRouter) {
      _router.dispose();
    }
    if (widget.enableLifecycleSync) {
      WidgetsBinding.instance.removeObserver(this);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.enableLifecycleSync) {
      _syncOnResume();
    }
  }

  Future<void> _syncOnResume() async {
    try {
      final tzName = await IanaTimeZoneConverter.ensureInitialized();
      await ref.read(evaluationOrchestratorProvider).evaluateAndReconcile(
            syncWeatherIfNeeded: true,
            emitImmediateAlerts: false,
            currentDeviceTimezone: tzName,
          );
    } catch (_) {
      // Offline or cold-start races should never crash the UI shell.
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'donforget',
      debugShowCheckedModeBanner: false,
      theme: DonforgetTheme.light(),
      darkTheme: DonforgetTheme.dark(),
      themeMode: widget.themeMode,
      routerConfig: _router,
    );
  }
}
