# donforget — Product & Engineering Roadmap

> **Purpose:** Tracks the phased progression from pure offline-first prototype to commercial multi-device release.  
> **Architecture Reference:** [`implementation_plan.md`](./implementation_plan.md) · **UI Tokens:** [`design-system/MASTER.md`](./design-system/MASTER.md) · **Execution Checklist:** [`task_list.md`](./task_list.md)

---

## Release Milestones at a Glance

```mermaid
flowchart LR
    P0["Phase 0\nPure Domain & DB"] --> P1["Phase 1 (MVP)\nIntervals & Local Notifs"]
    P1 --> P2["Phase 2\nWeather, Dry Spells & Seasons"]
    P2 --> P3["Phase 3\nCompound Logic & Polish"]
    P3 --> P4["Phase 4\nGeofence, Commute & Weather Proxy"]
    P4 --> P5["Phase 5\nGoogle Account & Multi-Device Sync"]
```

---

## Phase 0 — Foundation, Pure Domain Package & Design Tokens
**Goal:** Establish zero-dependency deterministic business logic, sync-ready SQLite schema, and UI design tokens before building platform services.
- Initialize monorepo layout (`packages/rule_engine` + `app/`).
- Define `TriggerRule` AST v1 (all node types stubbed/typed cleanly: `INTERVAL_SINCE_COMPLETION`, `WEATHER_THRESHOLD`, `DRY_SPELL_STREAK`, `SEASON_WINDOW`, `GEOFENCE_PROXIMITY`, `TIME_CONTEXT_WINDOW`, `COMPOUND` `ALL`/`ANY`/`NOT`).
- Create sync-ready Drift SQLite schema (UUIDv4 PKs, `updated_at_utc`, `deleted_at_utc` tombstones, `sync_version`, `dirty_flag`, WAL mode).
- Implement Flutter `ThemeData` (Light + Dark) and `DonforgetColors` generated from [`design-system/tokens.json`](./design-system/tokens.json).
- **Exit Gate:** `dart test` passes with zero Flutter imports; in-memory Drift migrations pass; app theme compiles cleanly.

---

## Phase 1 (MVP) — Elapsed-Interval Engine & Local Notifications
**Goal:** Deliver a genuinely useful offline-first app for interval-based everyday reminders (*"Change water filter 2 months after last changed"*, *"Change car air filters every 1–2 years"*).
- Implement `IntervalEvaluator` (`DAYS`, `WEEKS`, `MONTHS`, `YEARS`, leap-year clamping, DST-safe local calendar arithmetic).
- Build `CompletionTracker` (append-only `completion_logs`, `COMPLETED`/`SKIPPED`/`SNOOZED`, 5-second Undo).
- Build `NotificationService` + `NotificationReconciler` (iOS 60-slot sliding window, Android channels, `inexactAllowWhileIdle`, `BOOT_COMPLETED` recovery, notification shade quick actions).
- Ship MVP Dashboard, Interval Rule Builder, Task Detail & History, and basic Notification Settings.
- **Exit Gate:** 100% branch coverage on `IntervalEvaluator`; reconciler unit tests pass (75-task → 60-slot iOS cap); manual end-to-end Mark Done flow cancels old alert and schedules next exact interval.

---

## Phase 2 — Commercial Weather Sync, Condition Rules, Seasonal Gating & Background Worker
**Goal:** Add weather- and season-driven triggers (*"Water garden after 3 dry days"*, *"Cover seedlings when overnight frost forecast during spring"*, *"Winterize pool once a year when sufficiently cold"*).
- Define `WeatherProvider` port and implement commercial-safe prototype adapter (WeatherAPI.com commercial tier or Open-Meteo Commercial `past_days=14&forecast_days=7`), rounding coordinates to 2 decimals on-device.
- Implement `WeatherSyncCoordinator` + normalized SQLite daily/hourly caching + 4-tier staleness model + automatic pruning.
- Implement `WeatherThresholdEvaluator` (including `CONSECUTIVE_DAYS` & `AVG` sustained-cold aggregations), `DrySpellStreakEvaluator` (with contiguous-data guard), and `SeasonWindowEvaluator` (hemisphere-aware spring/autumn/custom date spans).
- Implement 7-Day Lookahead Projector + `leadTimeHours` warning offset.
- Wire up `workmanager` headless background worker (Android 6h `NetworkType.connected`; iOS `BGAppRefreshTask` self-rescheduling).
- **Exit Gate:** Deterministic fixture tests pass for frost, 3-day dry spell + trace rain, spring gating, and 4-day offline `STALE_WEATHER` protection; background worker verified on Android emulator/device.

---

## Phase 3 — Compound Rules, Hysteresis, Polish & Prototype Release Readiness
**Goal:** Unify multi-condition logic, eliminate alert fatigue, and reach commercial-prototype UX quality.
- Implement `CompoundEvaluator` (`ALL` / `ANY` / `NOT`) with clause-by-clause diagnostics and stale-weather propagation.
- Implement `HysteresisPolicy` (`cooldown_hours` + Schmitt-trigger `hysteresisMargin` latch) and `QuietHoursAdjuster` + grouped notification digests.
- Upgrade Rule Builder to full Plain-English multi-clause Sentence Builder, 6 starter templates, and **Live Evaluation Preview Card**.
- Harden timezone/DST shifts, OS-revoked permission banners, opt-in Android Exact Delivery, System Health diagnostics card, and Metric/Imperial display toggles.
- **Exit Gate:** Compound truth tables, temperature oscillation hysteresis, quiet-hours deferral, and 7-day airplane-mode resilience tests pass; full `ui-ux-pro-max` Light/Dark/375px/Dynamic-Type/Reduced-Motion audit passes.

---

## Phase 4 — Geofencing, Commute/Context Suppression & Commercial Weather Proxy
**Goal:** Support location-triggered reminders with smart context exclusion (*"Buy something when near a particular shop, but not on my way to work"*) and harden commercial unit economics.
- **Geofencing & Commute Exclusion:**
  - Integrate hardware-assisted OS region monitoring (`geofence_foreground_service` / native `GeofencingClient` + `CLLocationManager`, `>=150m` radius, configurable `dwell_seconds`).
  - Build **Saved Places & Commute Exclusion Windows** UI in Settings and `GEOFENCE_PROXIMITY` + `NOT(TIME_CONTEXT_WINDOW)` chips in Rule Builder.
  - Handle Android 100-geofence / iOS 20-region limits via proximity prioritization and `BOOT_COMPLETED` zone re-registration.
- **Commercial Weather Edge Proxy:**
  - Deploy thin edge caching proxy (Cloudflare Worker / Edge Function) in front of Open-Meteo Commercial (`$29/mo`).
  - Snap client coordinates to ~2–5 km grid cells, cache responses 3–6 hours across users in the same cell, and remove third-party API keys from mobile app binaries.
- **Exit Gate:** Hardware geofence + dwell + commute exclusion tests pass (entering shop zone during `Mon–Fri 07:30–09:30` suppresses alert; entering at `17:45` triggers alert); commercial proxy handles load & rate limits cleanly.

---

## Phase 5 — Optional Google Account Accessibility & Multi-Device Sync
**Goal:** Allow users switching between phones and tablets to back up and synchronize reminders seamlessly while keeping **offline-first local SQLite primary**.

### Sync Architecture & Rollout Approach
1. **Zero-Friction Offline Onboarding Preserved:**
   - App never requires sign-in on launch; `sync_account_state` stays `LOCAL_ONLY` until the user opts in via Settings → *Account & Cloud Sync*.
2. **Authentication & Backend:**
   - Integrate `google_sign_in` for Android & iOS OAuth sign-in, exchanging the Google ID Token with a lightweight sync backend (Supabase Postgres + Auth or custom REST delta API with PostgreSQL).
   - *(Why thin Postgres Delta API over raw Google Drive AppData? Clean row-level conflict resolution across iOS + Android, fast partial deltas, and unified commercial entitlement support.)*
3. **Sync Scope & Conflict-Free Rules:**
   - **Synced Entities:** `tasks`, `trigger_rules`, `completion_logs`, `weather_locations`, `geofence_zones`, and preference keys in `app_settings`.
   - **Device-Local Only:** `weather_snapshots`, `weather_daily_records`, `weather_hourly_records`, `geofence_events`, `scheduled_notifications`, `rule_evaluation_states`.
   - **Merge Rules:**
     - `completion_logs`: Append-only **CRDT union merge** by UUID (`voided_at_utc` resolved by LWW). Two devices completing tasks offline never clobber each other's audit logs.
     - Mutable entities (`tasks`, `trigger_rules`, `places`): **LWW per row** (`updated_at_utc` + `device_id` tiebreaker) using `deleted_at_utc` soft tombstones.
4. **Seamless Guest-to-Account Merge & Post-Sync Reconciliation:**
   - Signing in on a device with existing local reminders automatically marks local rows dirty and uploads/merges them rather than wiping local data.
   - Signing out offers explicit user choice: *"Keep reminders locally on this device"* vs. *"Remove local copy"*.
   - After every pull sync, the receiving device runs `RuleEngine` + `NotificationReconciler` so completions logged on Phone A immediately cancel overdue notifications on Tablet B.
- **Exit Gate:** Offline-edit merge simulation (two devices modifying/completing while offline, then reconnecting) converges identically with zero lost `completion_logs` and zero stale OS notifications.
