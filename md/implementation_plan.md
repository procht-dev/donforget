# Condition- & Event-Triggered Reminder Engine (`donforget`) — Implementation Plan (v2)

> [!NOTE]
> **Approved Stack & Updated Scope:** Incorporates all review feedback — **Flutter (Option A)** is locked in, target scenarios are broadened to everyday condition/context reminders, the SQLite schema and Rule AST are expanded accordingly, a **commercial-ready weather strategy** is included, **UI/UX Pro Max** design tokens are integrated (`md/design-system/`), and a dedicated **Google Account multi-device sync** architecture and [`md/roadmap.md`](./roadmap.md) are defined.

---

## 1. Product Vision & Core Architectural Principles

Most reminder apps revolve around dates and times, with some supporting basic location triggers. Yet many real-world tasks simply cannot be put on a rigid calendar:
- **Water the garden** after 3 consecutive days without rain.
- **Change the water filter** 2 months after I actually last changed it.
- **Winterize the swimming pool** once a year, when the weather gets sufficiently cold.
- **Change car air filters or car parts** every X months or years.
- **Buy something when I'm near a particular shop**, *but not on my way to work*.
- **Cover the seedlings** when overnight frost is forecast, *during spring*.

**donforget** is an **offline-first commercial prototype mobile utility** (built in Flutter) whose reminders respond to real-world elapsed completion intervals, cached environmental telemetry, seasonal gates, and battery-friendly geofence/commute context.

### Core Design Tenets
1. **Offline-First Core, Zero Sign-In Wall:** Local SQLite (`Drift`) is the authoritative source of truth. Every core capability—interval math, weather evaluation against cached data, geofence region checks, and local notification scheduling—works without an account, cloud server, or persistent internet.
2. **Sync-Ready Data Model from Day 1, Optional Google Account Later:** User tables use locally generated UUIDs, UTC timestamps, soft-delete tombstones (`deleted_at_utc`), and `sync_version` metadata so **optional Google Account multi-device sync** (Phase 5) attaches cleanly without destructive schema rewrites.
3. **Pure, Deterministic Rule Engine:** All rule AST evaluation (`INTERVAL_SINCE_COMPLETION`, `WEATHER_THRESHOLD`, `DRY_SPELL_STREAK`, `SEASON_WINDOW`, `GEOFENCE_PROXIMITY`, `TIME_CONTEXT_WINDOW`, and `COMPOUND` `ALL`/`ANY`/`NOT`) lives in a zero-dependency Dart package (`packages/rule_engine`)—100% unit-testable with mocked clocks and deterministic fixtures.
4. **Resilient Against OS Throttling (Hybrid Lookahead Pre-Scheduling):** Because Android `WorkManager` and iOS `BGAppRefreshTask` are opportunistic rather than strict cron daemons, the engine pre-schedules both deterministic interval triggers and forecast-projected weather alerts up to 7 days ahead whenever the app opens or a background sync succeeds—reconciling and cancelling invalidated alerts as forecasts evolve.
5. **Honest Degradation Over False Alarms:** Missing weather records never default to `0 mm` of rain. Offline gaps exceeding TTL mark weather clauses `STALE_WEATHER` while interval, seasonal, and local geofence reminders continue uninterrupted.

---

## 2. Committed Tech Stack & Commercial Trade-offs

### 2.1 Core Mobile Stack (Flutter — Option A Approved)

| Layer | Committed Choice | Justification vs. Battery, OS Throttling & Offline Reliability |
| :--- | :--- | :--- |
| **Framework** | **Flutter 3.44+ (Dart)** | AOT native ARM compilation gives low cold-start latency and small memory footprint inside iOS's strict ~30s `BGAppRefreshTask` window and Android `WorkManager` headless isolates. |
| **Local Database** | **SQLite via Drift** (WAL mode + `shareAcrossIsolates`) | ACID transactions, compile-time verified SQL, native reactive `.watch()` streams for UI, indexed date-range queries over hourly/daily weather series, and automated schema migration testing. |
| **State Management** | **Riverpod 2.x** (`AsyncNotifier` / `StreamProvider`) | Composes cleanly over Drift streams, provides compile-time DI scoping (trivially swapping `Clock`, `WeatherProvider`, `NotificationService`, and `GeofenceService` in tests). |
| **Background Scheduler** | **`workmanager`** (Android `WorkManager` + iOS `BGAppRefreshTask`) | Respects Doze mode, App Standby Buckets, and battery-not-low constraints. Uses `NetworkType.connected` on Android so offline devices never waste battery waking the worker for network sync. |
| **Local Notifications** | **`flutter_local_notifications`** + **`timezone`** | 100% on-device scheduling, Android channels, `BOOT_COMPLETED` reboot restoration, default `inexactAllowWhileIdle` (low battery, no mandatory exact-alarm prompt), opt-in exact alarms, and shade quick actions ("Mark Done" / "Snooze 1d"). |
| **Geofencing (Phase 4)** | **`geofence_foreground_service`** / Native `GeofencingClient` + `CLLocationManager` | Delegates region monitoring to low-power OS hardware (`>=150m` radius + dwell delay) rather than continuous GPS polling. Enforces Android's 100-active-geofence ceiling cleanly. |
| **UI Design System** | **UI/UX Pro Max Flat Utility System** | Defined in [`md/design-system/MASTER.md`](./design-system/MASTER.md) & [`tokens.json`](./design-system/tokens.json): WCAG AA/AAA light & dark palettes, `Inter` typography, 8dp spacing, vector-only icons (zero emojis), `>=48dp` touch targets, reduced-motion & Dynamic Type compliance. |

### 2.2 Commercial Prototype Weather API Strategy

Because this project is a **prototype for a commercial application**, Open-Meteo's free tier (strictly non-commercial CC BY 4.0) **cannot** be used in commercial production or paid client pilots. We isolate all weather fetching behind an abstract **`WeatherProvider` port** so switching providers or tiers requires modifying only one adapter:

| Phase / Stage | Weather Strategy | Cost & Licensing Fit | Technical Notes |
| :--- | :--- | :--- | :--- |
| **Prototype & Internal Validation (Phases 2–3)** | **Option 1 (Fastest):** **WeatherAPI.com Commercial Free Tier** (100k calls/mo; commercial use allowed; `$7/mo` Starter for 3M calls) **OR** **Open-Meteo Commercial Plan** (`$29/mo` for 1M calls/mo, 99.9% SLA) | Commercially compliant from prototype day one. | Note: WeatherAPI free tier limits forecast horizon (3 days) & history calls compared to Open-Meteo's single-call `past_days=14&forecast_days=7` endpoint. Open-Meteo Commercial (`$29/mo`) or self-hosted Open-Meteo avoids multi-call stitching and provides ECMWF/DWD high-resolution models. |
| **Commercial Launch & Scale (Phase 4+)** | **Lightweight Edge Grid Caching Proxy** (Cloudflare Worker / Edge Function) → **Open-Meteo Commercial (`$29/mo`)** | Protects commercial API keys (never embedded in APK/IPA), cuts API volume **10x–50x** via shared ~2–5 km H3/grid cell caching, and hides user IPs from upstream weather vendors. | Coordinates are snapped to 2 decimal places (~1.1 km) on-device before leaving the phone. |

---

## 3. System Architecture & Module Breakdown

We enforce a **Clean Architecture + Feature-First** modular split so all business logic is completely decoupled from Flutter, SQLite, HTTP, and OS location/notification APIs.

### 3.1 Architecture Diagram

```mermaid
flowchart TD
    subgraph UI["Presentation Layer (Flutter + Riverpod + Design System)"]
        Dash["Dashboard (Needs Attention / Watching)"]
        Builder["Plain-English Rule Builder + Live Preview"]
        Detail["Task Detail, Why Trace & Timeline"]
        Settings["Places, Weather, Health & Account Settings"]
    end

    subgraph App["Application / Orchestration Layer"]
        EvalOrch["Evaluation & Scheduling Orchestrator"]
        CompSvc["Completion & Interval Tracker"]
        SyncCoord["Weather Sync Coordinator"]
        GeoCoord["Geofence & Commute Event Coordinator (Phase 4)"]
        NotifRec["Notification Reconciler (iOS 60-Cap / Android)"]
        AccountSync["Optional Google Account Delta Sync (Phase 5)"]
    end

    subgraph Pure["Pure Domain Package (packages/rule_engine — Zero OS/UI Deps)"]
        AST["TriggerRule AST v1 (ALL / ANY / NOT)"]
        Eval["Evaluators: Interval, Weather, DrySpell, Season, Geofence, TimeWindow"]
        Lookahead["7-Day Lookahead Projector"]
        Hyst["Cooldown & Hysteresis Engine"]
        Clock["Clock & TimeZone Port"]
    end

    subgraph Infra["Infrastructure & Platform Layer"]
        DB[("Drift SQLite (WAL Mode, Sync-Ready UUIDs/Tombstones)")]
        WeatherPort["WeatherProvider Port (WeatherAPI / Open-Meteo Commercial / Proxy)"]
        BGWorker["Background Worker (WorkManager / BGAppRefreshTask)"]
        OSGeo["OS Hardware Geofencing (GeofencingClient / CLLocationManager)"]
        OSNotif["OS Local Notifications (UNUserNotificationCenter / AlarmManager)"]
        GAuth["Google Sign-In + Sync Backend (Phase 5)"]
    end

    UI --> App
    BGWorker --> EvalOrch
    OSGeo --> GeoCoord
    GeoCoord --> DB
    GeoCoord --> EvalOrch
    EvalOrch --> SyncCoord
    EvalOrch --> Pure
    EvalOrch --> NotifRec
    CompSvc --> DB
    CompSvc --> EvalOrch
    SyncCoord --> WeatherPort
    SyncCoord --> DB
    EvalOrch --> DB
    NotifRec --> DB
    NotifRec --> OSNotif
    AccountSync --> DB
    AccountSync --> GAuth
    AccountSync --> EvalOrch
```

### 3.2 Module Breakdown

1. **Pure Rule & Condition Engine (`packages/rule_engine`):**
   - Pure Dart library with **zero Flutter/SQLite/HTTP dependencies**.
   - Evaluates a task's `TriggerRule` AST against immutable snapshots: `CompletionHistorySnapshot`, `WeatherWindow`, `GeofenceStateSnapshot`, `Clock`, and `RuleEvaluationState`.
   - Emits `RuleEvaluationResult`: `status` (`DUE_NOW`, `UPCOMING_FORECAST`, `WATCHING`, `SNOOZED`, `STALE_WEATHER`, `PAUSED`), `projectedTriggers` (next 7 days), `clauseDiagnostics` (per-clause reason & observed/target figures), and `nextLatchState`.
2. **Weather Sync & Cache Layer (`lib/features/weather`):**
   - Talks exclusively to the `WeatherProvider` port interface.
   - Only fetches when active non-paused tasks contain weather nodes and cache age exceeds 6h (or user pulls to refresh).
   - Stores canonical SI units (`°C`, `mm`, `km/h`, `%`) in indexed daily/hourly SQLite tables and prunes old rows (`>14d` hourly, `>90d` daily).
3. **Geofence & Context Coordinator (`lib/features/geofences` — Phase 4):**
   - Registers saved `geofence_zones` (`>=150m` radius) with OS hardware region monitoring (re-registering up to 100 nearest zones on Android and 20 regions on iOS).
   - Appends immutable `geofence_events` (`ENTER`, `DWELL`, `EXIT`) to SQLite and triggers immediate rule evaluation (where `NOT(TIME_CONTEXT_WINDOW)` suppresses commute false alarms).
4. **Completion & Interval Tracker (`lib/features/completions`):**
   - Append-only `completion_logs` (`COMPLETED`, `SKIPPED`, `SNOOZED`, plus `voided_at_utc` for 5-second Undo).
   - Atomically updates completion log, clears condition latches/snoozes, cancels pending OS alerts for that task, recalculates next due timestamp, and reconciles OS notifications.
5. **Background Evaluation Worker (`lib/core/background`):**
   - `@pragma('vm:entry-point')` headless worker opening WAL-mode Drift SQLite with a 20s execution budget. Runs sync (if weather tasks exist & stale) → rule evaluation → state persist → `NotificationReconciler`.
6. **Optional Cloud Account & Delta Sync (`lib/features/account_sync` — Phase 5):**
   - Strictly opt-in Google Sign-In (`google_sign_in`) layered over the local-first outbox without ever blocking offline usage.

### 3.3 Proposed Directory & Folder Structure

```text
donforget/
├── md/                                       # All project documentation (.md)
│   ├── implementation_plan.md
│   ├── roadmap.md                            # Full Phase 0–5 development & sync roadmap
│   ├── task_list.md
│   └── design-system/                        # UI/UX Pro Max specifications & tokens
│       ├── MASTER.md
│       ├── tokens.json
│       └── pages/
│           ├── dashboard.md
│           ├── rule_builder.md
│           ├── task_detail.md
│           └── settings.md
├── packages/
│   └── rule_engine/                          # PURE DART PACKAGE (zero OS/Flutter/DB deps)
│       ├── pubspec.yaml
│       ├── lib/
│       │   ├── rule_engine.dart
│       │   └── src/
│       │       ├── models/                   # TriggerRule AST v1, WeatherWindow, GeofenceSnapshot, EvalResult
│       │       ├── evaluators/               # Interval, WeatherThreshold, DrySpell, Season, Geofence, TimeWindow, Compound
│       │       ├── scheduling/               # LookaheadProjector, QuietHoursAdjuster, HysteresisPolicy
│       │       ├── time/                     # Clock interface, CalendarDate & Leap/DST math
│       │       └── formatting/               # Plain-English prose & diagnostic formatter
│       └── test/
│           ├── fixtures/                     # Deterministic JSON fixtures for all 6 core scenarios
│           └── *_test.dart
├── app/                                      # Flutter Mobile Application
│   ├── pubspec.yaml
│   ├── android/                              # WorkManager, BOOT_COMPLETED, Geofence permissions, Channels
│   ├── ios/                                  # BGTaskSchedulerPermittedIdentifiers, Location/Background Modes
│   ├── lib/
│   │   ├── main.dart
│   │   ├── app.dart
│   │   ├── core/
│   │   │   ├── database/                     # Drift AppDatabase, sync-ready tables, DAOs, migrations
│   │   │   ├── background/                   # Headless isolate dispatcher & pipeline
│   │   │   ├── notifications/                # Local notifications, reconciler (iOS 60-cap), quick actions
│   │   │   ├── permissions/                  # Notification, Exact Alarm, Location, OEM battery checks
│   │   │   └── theme/                        # Generated ThemeData + DonforgetColors from tokens.json
│   │   └── features/
│   │       ├── dashboard/                    # Needs Attention vs. Watching UI
│   │       ├── rule_builder/                 # Plain-English sentence-chip builder + templates + live preview
│   │       ├── task_detail/                  # Why trace, completion timeline, Mark Done / Snooze / Skip
│   │       ├── completions/                  # CompletionTracker + 5s Undo
│   │       ├── weather/                      # WeatherProvider port, commercial adapter, SyncCoordinator
│   │       ├── geofences/                    # Saved places, hardware geofences, commute exclusion windows (Phase 4)
│   │       ├── account_sync/                 # Optional Google Sign-In & delta sync engine (Phase 5)
│   │       └── settings/                     # Regions, Places, Units, Quiet Hours, System Health, Account
│   └── test/
└── .gitignore
```

---

## 4. Adjusted Data Model & Rule Schema

The database schema is explicitly expanded to cover **every scenario** from Comment 1 (including multi-year vehicle maintenance, annual cold-triggered pool winterization, seasonal frost gating, and shop geofencing with commute suppression) while preserving **offline-first durability** and **sync-ready metadata** (Comment 2 & 5).

### 4.1 Local SQLite Schema (ER Diagram)

```mermaid
erDiagram
    weather_locations ||--o{ tasks : "scopes weather"
    weather_locations ||--o{ weather_snapshots : "sync logs"
    weather_locations ||--o{ weather_daily_records : "daily cache"
    weather_locations ||--o{ weather_hourly_records : "hourly cache"
    geofence_zones ||--o{ tasks : "scopes proximity"
    geofence_zones ||--o{ geofence_events : "records"
    tasks ||--|| trigger_rules : "defined by"
    tasks ||--o{ completion_logs : "records"
    tasks ||--|| rule_evaluation_states : "caches state"
    tasks ||--o{ scheduled_notifications : "projects to OS"

    weather_locations {
        TEXT id PK "UUIDv4"
        TEXT name
        REAL latitude
        REAL longitude
        REAL rounded_lat
        REAL rounded_lon
        TEXT iana_timezone
        TEXT hemisphere "NORTH | SOUTH"
        INTEGER is_default
        INTEGER created_at_utc
        INTEGER updated_at_utc
        INTEGER deleted_at_utc "Sync tombstone"
        INTEGER sync_version
        INTEGER dirty_flag
    }

    geofence_zones {
        TEXT id PK "UUIDv4"
        TEXT name "e.g. Hardware Store, Work"
        TEXT zone_type "SHOP | WORK | HOME | CUSTOM"
        REAL latitude
        REAL longitude
        INTEGER radius_meters "Min 150m"
        INTEGER dwell_seconds "Default 60s"
        INTEGER is_active
        TEXT last_event_type "ENTER | EXIT | DWELL | NONE"
        INTEGER last_event_at_utc
        INTEGER created_at_utc
        INTEGER updated_at_utc
        INTEGER deleted_at_utc "Sync tombstone"
        INTEGER sync_version
        INTEGER dirty_flag
    }

    geofence_events {
        TEXT id PK "UUIDv4"
        TEXT zone_id FK
        TEXT event_type "ENTER | EXIT | DWELL"
        INTEGER occurred_at_utc
        REAL accuracy_meters
        TEXT source "OS_GEOFENCE | MANUAL_TEST"
    }

    tasks {
        TEXT id PK "UUIDv4"
        TEXT title
        TEXT notes
        TEXT category "HOME | GARDEN | AUTO | POOL | ERRANDS | GENERAL"
        TEXT weather_location_id FK "Nullable"
        TEXT geofence_zone_id FK "Nullable"
        INTEGER is_paused
        INTEGER is_archived
        INTEGER notify_hour
        INTEGER notify_minute
        INTEGER cooldown_hours "Default 24"
        INTEGER snoozed_until_utc
        INTEGER created_at_utc
        INTEGER updated_at_utc
        INTEGER deleted_at_utc "Sync tombstone"
        INTEGER sync_version
        INTEGER dirty_flag
    }

    trigger_rules {
        TEXT id PK "UUIDv4"
        TEXT task_id FK
        INTEGER schema_version
        TEXT root_rule_type
        TEXT rule_json "AST v1"
        TEXT summary_text
        INTEGER updated_at_utc
        INTEGER deleted_at_utc
        INTEGER sync_version
        INTEGER dirty_flag
    }

    completion_logs {
        TEXT id PK "UUIDv4"
        TEXT task_id FK
        TEXT action_type "COMPLETED | SKIPPED | SNOOZED"
        INTEGER occurred_at_utc
        TEXT local_date
        TEXT iana_timezone
        TEXT notes
        TEXT eval_snapshot_json
        INTEGER voided_at_utc
        INTEGER updated_at_utc
        INTEGER sync_version
        INTEGER dirty_flag
    }

    weather_snapshots {
        TEXT id PK
        TEXT location_id FK
        TEXT provider
        INTEGER fetched_at_utc
        TEXT iana_timezone
        TEXT horizon_start_date
        TEXT horizon_end_date
        TEXT status
        TEXT error_message
    }

    weather_daily_records {
        TEXT location_id PK
        TEXT local_date PK
        INTEGER is_forecast
        REAL temp_min_c
        REAL temp_max_c
        REAL temp_avg_c
        REAL precip_sum_mm
        INTEGER precip_prob_max_pct
        REAL wind_speed_max_kmh
        REAL wind_gust_max_kmh
        INTEGER humidity_min_pct
        INTEGER humidity_max_pct
        INTEGER updated_at_utc
    }

    weather_hourly_records {
        TEXT location_id PK
        INTEGER timestamp_utc PK
        TEXT local_date
        INTEGER local_hour
        INTEGER is_forecast
        REAL temp_c
        REAL precip_mm
        INTEGER precip_prob_pct
        REAL wind_speed_kmh
        REAL wind_gust_kmh
        INTEGER humidity_pct
        INTEGER updated_at_utc
    }

    rule_evaluation_states {
        TEXT task_id PK
        INTEGER last_evaluated_at_utc
        TEXT status
        INTEGER next_projected_trigger_utc
        INTEGER is_condition_latched
        INTEGER latched_at_utc
        INTEGER last_notified_at_utc
        TEXT explanation_text
        TEXT diagnostics_json
    }

    scheduled_notifications {
        INTEGER os_notification_id PK
        TEXT task_id FK
        INTEGER scheduled_for_utc
        TEXT trigger_reason
        TEXT payload_hash
        INTEGER created_at_utc
    }

    app_settings {
        TEXT key PK
        TEXT value_json
        INTEGER updated_at_utc
    }

    sync_account_state {
        TEXT id PK "singleton 'primary'"
        TEXT google_uid "Nullable when offline-only"
        TEXT email
        TEXT display_name
        INTEGER last_successful_sync_utc
        TEXT last_server_cursor
        TEXT sync_status "LOCAL_ONLY | SYNCED | SYNCING | ERROR"
    }
```

### 4.2 Why `weather_locations` and `geofence_zones` Are Separate
- **`weather_locations`** round coordinates to 2 decimal places (`~1.1 km`) before querying weather APIs for privacy and cache reuse across tasks (e.g., garden watering + pool winterization + spring frost all share `"Home"` weather cache!).
- **`geofence_zones`** store exact shop/work pins with a `>=150m` radius and dwell duration, completely separate from weather regions.

### 4.3 `TriggerRule` JSON AST Schema (`schema_version: 1`)

Every everyday scenario maps cleanly onto composable AST nodes using `ALL` (AND), `ANY` (OR), and unary `NOT`:

| Node Type | Real-World Scenarios Covered | Key Parameters |
| :--- | :--- | :--- |
| **`INTERVAL_SINCE_COMPLETION`** | Water filter every **2 months**; car air filters / parts every **X months or years**; pool winterization **once a year**. | `intervalValue`, `intervalUnit` (`DAYS` \| `WEEKS` \| `MONTHS` \| **`YEARS`**), `anchorStrategy` (`LAST_COMPLETED_OR_CREATED`). Handles Feb 29 leap-year clamping cleanly. |
| **`WEATHER_THRESHOLD`** | Overnight frost (`<= 1°C` tonight); sustained cold to winterize pool (`DAILY_MIN_TEMP_C <= 5°C` for **`CONSECUTIVE_DAYS` = 3** or 5-day avg `<= 7°C`). | `metric`, `operator` (`LT`, `LTE`, `GT`, `GTE`), `threshold`, `hysteresisMargin`, `windowScope` (`PAST_DAYS`, `NEXT_HOURS`, `NEXT_DAYS`, `TONIGHT_OVERNIGHT`), `windowDuration`, `aggregation` (`MIN`, `MAX`, `AVG`, `SUM`, **`CONSECUTIVE_DAYS`**), `leadTimeHours`. |
| **`DRY_SPELL_STREAK`** | Water garden after **3 consecutive days without rain**. | `consecutiveDays`, `maxDailyPrecipitationMm` (default `1.0`), `resetOnTaskCompletion`, `includeTodayForecast`. Requires contiguous weather history (gaps → `STALE_WEATHER`). |
| **`SEASON_WINDOW`** | Cover seedlings **during spring**; winterize pool only in autumn/winter. | `seasonPreset` (`SPRING` \| `SUMMER` \| `AUTUMN` \| `WINTER` \| `CUSTOM`), `startMonth`, `startDay`, `endMonth`, `endDay` (supports wrap-around ranges like `Nov 1 – Feb 28`, resolved using location hemisphere!). |
| **`GEOFENCE_PROXIMITY`** | Buy something when **near a particular shop**. | `zoneId`, `triggerMode` (`INSIDE_OR_DWELL` \| `ON_ENTER` \| `ON_EXIT`), `minDwellSeconds`, `recencyWindowMinutes` (prevents stale enter triggers). |
| **`TIME_CONTEXT_WINDOW`** | Suppress reminders **on my way to work** (combined with `NOT`). | `daysOfWeek` (`MON..SUN`), `startLocalTime` (`"07:30"`), `endLocalTime` (`"09:30"`), optional `activeExclusionZoneId` (e.g., if user is in/leaving `"Work"` corridor). |
| **`COMPOUND` / `NOT`** | Any combination of the above! | `logic`: `ALL` \| `ANY` \| `NOT` (`child` / `children`). |

#### Concrete Examples Serialized in AST v1
- **Scenario 3 (Winterize pool once a year when weather gets sufficiently cold):**
  `ALL` [ `INTERVAL(1, YEARS)`, `SEASON_WINDOW(AUTUMN_WINTER: Sep 15–Dec 15)`, `WEATHER_THRESHOLD(MIN_TEMP_C <= 5.0, aggregation: CONSECUTIVE_DAYS, windowDuration: 3)` ]
- **Scenario 5 (Buy hardware item near store, NOT on way to work):**
  `ALL` [ `GEOFENCE_PROXIMITY(zone: "Hardware Store", mode: INSIDE_OR_DWELL, dwell: 60s)`, `NOT(TIME_CONTEXT_WINDOW(days: [MON..FRI], 07:30–09:30))` ]
- **Scenario 6 (Cover seedlings when overnight frost forecast during spring):**
  `ALL` [ `SEASON_WINDOW(SPRING: Mar 1–May 31)`, `WEATHER_THRESHOLD(MIN_TEMP_C <= 1.0, scope: TONIGHT_OVERNIGHT, leadTimeHours: 12)` ]

### 4.4 Edge-Case Mitigation Summary
- **Notification Fatigue & Hysteresis:** Dual guard — `cooldown_hours` (24h default) + Schmitt-trigger `hysteresisMargin` latch (`is_condition_latched`) + Quiet Hours deferral (`21:00–07:30`) + same-minute grouped notification summaries.
- **Timezone & DST Changes:** All instants stored in UTC epoch ms; calendar intervals & weather/season buckets computed in local `YYYY-MM-DD` dates in IANA timezones. Foreground resume & Android `TIMEZONE_CHANGED` re-anchor all pending notifications.
- **Offline Periods Exceeding Cache TTL:** Interval, seasonal, and geofence rules keep evaluating offline indefinitely. Weather clauses explicitly transition to `STALE_WEATHER` past 48h without fabricating `0 mm`.
- **iOS 64-Notification Cap & Android Exact Alarms:** `NotificationReconciler` enforces a 60-slot chronological sliding window on iOS and defaults to `inexactAllowWhileIdle` on Android (with opt-in exact delivery + `BOOT_COMPLETED` recovery).
- **Geofence Drive-By False Positives:** Minimum `150m` radius + `60s` dwell delay + `NOT(commute window)` suppresses fleeting highway passes on the way to work.

---

## 5. Post-Offline-First Google Account & Multi-Device Sync Approach (Phase 5)

To keep **offline-first reliability uncompromised** while supporting seamless switching between phones and tablets:

1. **Zero Auth Friction at Onboarding:** Users create tasks, attach weather/geofences, and receive alerts immediately with `sync_account_state.sync_status = LOCAL_ONLY`.
2. **Opt-In Google Sign-In (`google_sign_in`):** Available anytime in Settings → *Account & Cloud Sync* (or non-intrusive card). Authenticates against a thin sync backend (e.g., Supabase Postgres / Firebase Auth + Delta Sync REST API) using Google ID Tokens.
3. **Sync Scope (Only User Intent, Never Ephemeral Telemetry):**
   - **Synced across devices:** `tasks`, `trigger_rules`, `completion_logs`, `weather_locations`, `geofence_zones`, and user preference subset of `app_settings`.
   - **Device-local only (never synced):** `weather_snapshots`, `weather_daily_records`, `weather_hourly_records`, `geofence_events`, `scheduled_notifications`, and `rule_evaluation_states` (each device re-evaluates locally!).
4. **Deterministic Conflict Resolution:**
   - **`completion_logs`:** **Append-only CRDT Set (union merge by UUID)**. Marking a task done on Phone A while offline and another task on Tablet B preserves both events losslessly (`voided_at_utc` uses LWW).
   - **`tasks` / `trigger_rules` / `weather_locations` / `geofence_zones`:** Row-level **Last-Write-Wins (LWW)** using `updated_at_utc` + deterministic `device_id` tiebreaker, with soft-delete tombstones (`deleted_at_utc`).
5. **Guest-to-Account Merge & Post-Sync Reconcile:**
   - First Google Sign-In uploads local dirty rows without overwriting remote history—merging sets seamlessly.
   - Immediately after any pull delta completes, the receiving device executes `RuleEngine` + `NotificationReconciler`, cancelling stale notifications for tasks already completed on another device.

---

## 6. UX & Core User Flows (`ui-ux-pro-max`)

All screens implement the flat, accessible utility system in [`md/design-system/MASTER.md`](./design-system/MASTER.md):
1. **Dashboard ([`pages/dashboard.md`](./design-system/pages/dashboard.md)):** Context weather/place pill, conditional health banner, **"Needs Attention Today"** (one-tap Done + 5s Undo + Snooze), **"Watching Conditions"** (live progress/countdown telemetry), collapsible Snoozed/Paused footer, and single `+ New Reminder` FAB.
2. **Rule Builder ([`pages/rule_builder.md`](./design-system/pages/rule_builder.md)):** Starter template pills covering all 6 real-world scenarios, wrapping plain-English sentence chips (`ALL`/`ANY`/`NOT`), bottom-sheet editors, **Live Evaluation Preview Card** against local cache, and progressive-disclosure delivery drawer.
3. **Task Detail & Completion History ([`pages/task_detail.md`](./design-system/pages/task_detail.md)):** Mark Done / Snooze / Skip Cycle buttons, **"Why this status?"** clause-by-clause diagnostics, and immutable timeline with average actual cadence.
4. **Location, Geofence, Health & Account Settings ([`pages/settings.md`](./design-system/pages/settings.md)):** Weather regions, saved geofence places + reusable commute exclusion windows, metric/imperial units, quiet hours, System Health diagnostics, and optional Google Account Sync card.

---

## 7. Phased Roadmap & Verification Strategy

The complete milestone progression is tracked in [`md/roadmap.md`](./roadmap.md) and [`md/task_list.md`](./task_list.md):
- **Phase 0:** Workspace Scaffolding, Pure Domain Package (`packages/rule_engine`), Sync-Ready Drift Schema, Design Tokens.
- **Phase 1 (MVP):** Interval Engine (`DAYS`/`WEEKS`/`MONTHS`/`YEARS`), Completion Tracker + 5s Undo, Local Notifications & Reconciler (iOS 60-cap / Android), Core UI.
- **Phase 2:** Commercial Weather Adapter (`WeatherProvider`), Weather Thresholds (`CONSECUTIVE_DAYS`/`AVG`/frost), Dry-Spell Streak, `SEASON_WINDOW` (spring/autumn gating), Background Worker (`WorkManager` / `BGAppRefreshTask`).
- **Phase 3:** Compound `ALL`/`ANY`/`NOT` Evaluator, Hysteresis Latch & Quiet Hours, Full Sentence Builder + Live Preview, Timezone & Permission Hardening, Light/Dark & Accessibility Audit.
- **Phase 4:** Battery-Friendly Geofencing (`geofence_zones`, dwell delay) + Commute Suppression (`TIME_CONTEXT_WINDOW`) + Commercial Edge Grid Weather Proxy.
- **Phase 5:** Optional Google Account Sign-In (`google_sign_in`), Outbox Delta Sync Engine, Conflict Resolution, and Cross-Device Notification Reconciliation.
