# Page Override: Task Detail & Completion History (`task_detail.md`)

> Inherits from [`../MASTER.md`](../MASTER.md).

## Layout & Transparency
1. **Header & Primary Action Row:**
   - Category chip + task title + plain-English full rule summary.
   - Three clear actions (`>=48dp` height, spaced `8dp` apart): **Mark Done** (primary CTA), **Snooze** (opens preset sheet), **Skip Cycle** (resets interval/latch without claiming maintenance happened).
2. **Condition Breakdown ("Why this status?"):**
   - One row per clause from `ClauseDiagnostic`:
     - Leading semantic icon + text status (`Met`, `Waiting`, `Blocked by window`, `Stale data`) — never color alone.
     - Observed vs. target value in tabular figures (`Observed: 0.4 mm / Target: < 2.0 mm over 3 days`).
3. **Completion & Event Timeline (`SliverList.builder`):**
   - Immutable audit trail with action badge (`Completed`, `Skipped`, `Snoozed`, `Voided`), local date/time, and optional note.
   - Summary metric header: *"Average actual interval: 6.4 days across 8 completions"*.
