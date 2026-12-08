# Page Override: Location, Geofence, Account & System Settings (`settings.md`)

> Inherits from [`../MASTER.md`](../MASTER.md).

## Layout & Settings Groups
1. **Weather Region & Units:**
   - Saved weather locations (city search, one-shot GPS, manual lat/lon, hemisphere), unit toggle (`Metric °C/mm/km·h` vs `Imperial °F/in/mph`), and visible weather data attribution.
2. **Saved Places & Commute Windows (Geofencing):**
   - Manage named geofence places (e.g., *Hardware Store*, *Grocery*, *Work*) with radius slider (`>=150m` minimum enforced for battery & GPS accuracy) and reusable **Exclusion Windows** (e.g., *Weekday Morning Commute: Mon–Fri 07:30–09:30*).
3. **Notifications & Quiet Hours:**
   - Quiet hours time pickers (`21:00–07:30`), default morning reminder hour, grouped digest toggle, and Android opt-in **Exact Delivery** switch with permission rationale.
4. **System Health & Diagnostics:**
   - Notification permission status, background location permission status, last weather sync timestamp, last background worker status, pending OS notification count (`X / 60` on iOS), **"Run Evaluation Now"**, **"Send Test Notification"**, and OEM battery optimization tips.
5. **Cloud Sync & Account (Phase 5):**
   - Optional *"Sign in with Google to sync across devices"* card — clearly labeled optional, showing local-first sync status (`All reminders saved locally`) when signed out.
