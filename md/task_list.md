# Condition- & Event-Triggered Reminder Engine (`donforget`) — Phased Task List (v2)

> Committed Stack: **Flutter + Drift (SQLite) + Riverpod + `workmanager` + `flutter_local_notifications`** · Design System: [`design-system/MASTER.md`](./design-system/MASTER.md) · Roadmap: [`roadmap.md`](./roadmap.md)

---

## Phase 0: Project Scaffolding, Pure Domain Package & Design Tokens
- [x] Verify / install Flutter & Dart SDK on local workstation (`Flutter 3.50.2` / `Dart 3.14.2` installed at `C:\Users\oneze\develop\flutter`; note Android SDK/Java/Xcode are not installed locally for native APK/IPA builds)
- [x] Initialize repository layout (`packages/rule_engine` pure Dart package + `app/` Flutter application + `.gitignore`)
- [x] Define pure domain models (`TriggerRule` AST v1 including `INTERVAL_SINCE_COMPLETION`, `WEATHER_THRESHOLD`, `DRY_SPELL_STREAK`, `SEASON_WINDOW`, `GEOFENCE_PROXIMITY`, `TIME_CONTEXT_WINDOW`, `COMPOUND` `ALL`/`ANY`/`NOT`, plus `WeatherWindow`, `GeofenceStateSnapshot`, `CompletionRecord`, `RuleEvaluationResult`, `ClauseDiagnostic`)
- [x] Create `Clock` and `TimeZoneConverter` ports with deterministic `FakeClock` test utility
- [x] Author sync-ready Drift SQLite schema (`weather_locations`, `geofence_zones`, `geofence_events`, `tasks`, `trigger_rules`, `completion_logs`, `weather_snapshots`, `weather_daily_records`, `weather_hourly_records`, `rule_evaluation_states`, `scheduled_notifications`, `app_settings`, `sync_account_state`) with UUIDv4 PKs, tombstones, `sync_version`, `dirty_flag`, and WAL mode
- [x] Implement Flutter `ThemeData` (Light + Dark) and `DonforgetColors` extension from `md/design-system/tokens.json` with `Inter` typography and vector icon set (zero emojis)
- [x] Set up Riverpod dependency injection container and typed GoRouter shell
- [x] **Verification Checkpoint 0:** `dart test` in `packages/rule_engine` passes (`18/18`) with zero Flutter imports; in-memory Drift migration & CRUD tests pass; `flutter analyze` passes (`0 issues`)

---

## Phase 1 (MVP): Interval Engine, Local Storage & Local Notifications
- [x] Implement `IntervalEvaluator` supporting `DAYS`, `WEEKS`, `MONTHS`, and `YEARS` (calendar-aware month/leap-year clamping, DST-safe local date arithmetic, `LAST_COMPLETED_OR_CREATED` anchor)
- [x] Implement snooze, skip, and 5-second undo voiding semantics inside `RuleEngine` & `CompletionTracker`
- [x] Build Drift DAOs for `tasks`, `trigger_rules`, `completion_logs`, `rule_evaluation_states`, `scheduled_notifications`, and `app_settings`
- [x] Implement `FlutterNotificationGateway` (`flutter_local_notifications` + `timezone`) with Android channels, default `inexactAllowWhileIdle`, `BOOT_COMPLETED` manifest receiver, and notification quick actions ("Mark Done" / "Snooze 1d")
- [x] Implement `NotificationReconciler` with idempotent diffing and iOS 60-pending-notification sliding window cap
- [x] Build **Dashboard** screen ("Needs Attention Today", "Watching Conditions", collapsible Snoozed/Paused, `+ New Reminder` FAB)
- [x] Build **Interval Rule Builder** screen (task title, category, plain-English `DAYS`/`WEEKS`/`MONTHS`/`YEARS` chips, preferred reminder time)
- [x] Build **Task Detail & Completion History** screen (Mark Done / Snooze / Skip actions, condition status card, immutable timeline, average interval stat)
- [x] Build **Settings** screen (default reminder time, notification permission status check)
- [x] **Verification Checkpoint 1 (Automated):**
  - [x] `IntervalEvaluator` unit tests pass (leap year Feb 29, Jan 31 + 1 month, 2-year car maintenance, DST/timezone shifts, snooze/skip/undo)
  - [x] Drift CRUD & `NotificationReconciler` tests pass (75-task → 60-slot iOS truncation & cancellation diffing verified)
  - [x] Widget test walkthrough passes: create 2-month water filter task from template → Mark Done → Undo
  - [ ] Physical device walkthrough on Android/iOS hardware (pending local Android SDK / Xcode runner)

---

## Phase 2: Commercial Weather Sync, Weather/Dry-Spell/Season Rules & Background Worker
- [x] Define `WeatherProvider` port interface and implement both `OpenMeteoWeatherProvider` (`past_days=14&forecast_days=7`, configurable proxy/commercial URL, 2-decimal rounding, 10s timeout, gzip) and `WeatherApiCommercialProvider` (`WeatherAPI.com` commercial adapter)
- [x] Implement geocoding city/ZIP search + optional one-shot GPS coordinate lookup (`Geolocator`, no background GPS)
- [x] Implement `WeatherSyncCoordinator` and cache repository (atomic daily/hourly SQLite upserts, freshness tiers `<6h`/`6–24h`/`24–48h`/`>48h`, retention pruning `>14d` hourly / `>90d` daily)
- [x] Implement `WeatherThresholdEvaluator` (`MIN_TEMP_C`, `MAX_TEMP_C`, `AVG_TEMP_C`, `PRECIPITATION_*`, `WIND_*`, `HUMIDITY_*` across `PAST_DAYS`, `NEXT_HOURS`, `NEXT_DAYS`, `TONIGHT_OVERNIGHT`, supporting `MIN`, `MAX`, `AVG`, `SUM`, and `CONSECUTIVE_DAYS`)
- [x] Implement `DrySpellStreakEvaluator` (`consecutiveDays`, configurable `maxDailyPrecipitationMm` default `1.0 mm`, `resetOnTaskCompletion`, strict contiguous data-coverage guard returning `STALE_WEATHER` on gaps)
- [x] Implement `SeasonWindowEvaluator` (hemisphere-aware `SPRING`, `SUMMER`, `AUTUMN`, `WINTER`, and custom `startMonth/startDay`–`endMonth/endDay` including wrap-around winter ranges)
- [x] Implement **7-Day Lookahead Projector** with `leadTimeHours` offset
- [x] Wire up `workmanager` headless background worker (`donforgetBackgroundDispatcher`, `@pragma('vm:entry-point')`) with Android 6h periodic `NetworkType.connected` + battery-not-low constraints and iOS `BGAppRefreshTask` registration + `Info.plist` identifiers
- [x] Build **Weather Region Settings** screen + Dashboard **Weather & Sync Status Pill** + Weather/Dry-Spell/Season Rule Builder chips
- [ ] **Verification Checkpoint 2:**
  - [x] Fixture-driven unit tests pass for overnight frost + spring window, sustained cold pool winterization (`CONSECUTIVE_DAYS`), 3-day dry spell + trace rain, and 4-day offline gap `STALE_WEATHER` safety
  - [x] Mocked HTTP JSON parsing & `WeatherSyncCoordinator` tests pass (fresh skip, failure fallback, pruning verification)
  - [ ] Physical/emulator Android `WorkManager` & iOS `BGAppRefreshTask` runtime simulation (requires Android SDK / Xcode)

---

## Phase 3: Compound Rules, Hysteresis, Polish & Prototype Release Readiness
- [x] Implement `CompoundEvaluator` (`ALL` / `ANY` / `NOT` AST evaluation) with clause-by-clause diagnostics and explicit stale-weather propagation
- [x] Implement `HysteresisPolicy` (time-based `cooldown_hours` + condition-reset `hysteresisMargin` latch)
- [x] Implement `QuietHoursAdjuster` (`21:00–07:30` deferral) and grouped notification key batching
- [x] Upgrade **Rule Builder** to full multi-clause Plain-English Sentence Builder (with 6 scenario Starter Templates & **Live Evaluation Preview Card**)
- [x] Add **Condition Breakdown ("Why this status?")** view inside Task Detail powered by `clauseDiagnostics`
- [x] Implement timezone-change auto-reconciliation on resume, OS-revoked permission Health Banner, opt-in Android Exact Delivery toggle, System Health & Diagnostics card, and Metric/Imperial display unit conversion
- [x] **Verification Checkpoint 3:**
  - [x] Compound truth-table tests pass (all 6 core scenarios verified end-to-end in pure engine)
  - [x] Hysteresis oscillation, quiet-hours deferral, timezone shift (`UTC-5 → UTC+8`), and 7-day offline resilience tests pass
  - [x] Automated `ui-ux-pro-max` widget layout tests pass across Light/Dark themes, `375px` width, `840x600` landscape, `1.6x` text scaling, reduced motion, and `Semantics` labels (TalkBack/VoiceOver manual swipe testing pending physical device)

---

## Phase 4: Geofencing, Commute Suppression & Commercial Weather Proxy
- [x] Implement `GeofenceProximityEvaluator` (`INSIDE_OR_DWELL`, `ON_ENTER`, `ON_EXIT`, recency window) and `TimeContextWindowEvaluator` (with `NOT` commute suppression) in `packages/rule_engine`
- [x] Build **Saved Places** UI in Settings with `>=150m` radius + local Arrive/Leave event simulation & Rule Builder geofence/suppression chips
- [ ] Integrate OS native hardware geofencing (`geofence_foreground_service` / native `GeofencingClient` + `CLLocationManager`, `60s` dwell, `BOOT_COMPLETED` zone re-registration, Android 100-zone / iOS 20-zone cap manager)
- [ ] Deploy lightweight **Edge Grid Weather Proxy** (Cloudflare Worker + ~2–5 km grid cell cache backed by Open-Meteo Commercial) and wire `WEATHER_PROXY_BASE_URL`
- [ ] **Verification Checkpoint 4:**
  - [x] Pure domain geofence + dwell + commute exclusion tests pass (`shop proximity` during `Mon–Fri 07:30–09:30` suppressed; evening visit triggers)
  - [ ] Hardware OS geofence trigger tests & deployed edge-proxy integration test

---

## Phase 5: Optional Google Account Accessibility & Multi-Device Sync
- [ ] Implement `google_sign_in` optional authentication flow (strictly opt-in from Settings; app launches straight into `LOCAL_ONLY` mode)
- [ ] Build thin Sync Client (`SyncEngine`) pushing dirty outbox rows and pulling deltas via `last_server_cursor`
- [ ] Implement deterministic conflict resolution (`completion_logs` append-only UUID union CRDT; mutable entities LWW via `updated_at_utc` + `device_id` tiebreaker + tombstones)
- [ ] Implement guest-to-account seamless merge on first sign-in and explicit sign-out data-retention prompt
- [ ] Wire post-sync `RuleEngine` + `NotificationReconciler` pass so completions on Device A immediately clear overdue alerts on Device B
- [ ] **Verification Checkpoint 5:**
  - [ ] Two-device offline-mutation merge tests converge identically with zero lost completion logs and zero duplicate notifications
  - [ ] Guest-to-Google-account merge and sign-out retention flows verified end-to-end
