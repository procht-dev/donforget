# Page Override: Dashboard (`dashboard.md`)

> Inherits from [`../MASTER.md`](../MASTER.md).

## Layout & Information Hierarchy
1. **Top Bar + Status Pill:**
   - App title + Quick Sync / Settings gear icon (`48×48dp`, `Semantics(label: 'Settings')`).
   - Compact **Context Pill** below header: displays active weather region + cached telemetry (`"Home · 18°C · 0.4 mm last 3d · Synced 2h ago"`) and optional active geofence monitoring indicator (`"2 places watched"`). Pull-to-refresh triggers weather + rule re-evaluation.
2. **Conditional Health Banner (Zero noise when healthy):**
   - Rendered only when: (a) OS notification permission is revoked, (b) weather cache exceeds 48h (`STALE_WEATHER`), or (c) geofence background permission is downgraded. Never blocks access to the task list.
3. **Section 1 — Needs Attention Today (`DUE_NOW`):**
   - Accent left border (`4dp` `#C2410C` light / `#FB923C` dark) + status chip (`Due now`).
   - Shows plain-English reason (`"6 days since watered · 0.4 mm rain in 3d"` or `"Near Hardware Store · outside work commute"`).
   - Single primary CTA per card: **Done** (elevated tonal button, `48dp` min height, triggers 5s Undo snackbar) + overflow **Snooze** (`1d`, `3d`, `1w`).
4. **Section 2 — Watching Conditions (`WATCHING` / `UPCOMING_FORECAST`):**
   - Muted flat card surface; tabular progress telemetry (`"Day 2 of 3 dry"`, `"18 days left"`, `"Spring frost watch active"`, `"Car cabin filter · 5 months left"`).
5. **Collapsed Footer — Snoozed & Paused:**
   - Expandable disclosure row (`ExpansionTile` / explicit button) keeping non-actionable items out of sight.
6. **Primary Floating Action Button:**
   - Single `+ New Reminder` extended/standard FAB respecting `SafeArea` bottom inset.
