# Page Override: Rule Builder (`rule_builder.md`)

> Inherits from [`../MASTER.md`](../MASTER.md).

## Layout & Sentence-Chip Interaction
1. **Starter Template Strip (Horizontal `ListView.separated`, `48dp` chip height):**
   - Templates covering all everyday scenarios:
     - *Water garden (3 dry days)*
     - *Replace filter (every 2 months)*
     - *Car service / part (every X years)*
     - *Winterize pool (annual + cold)*
     - *Errand near shop (exclude commute)*
     - *Spring frost cover (forecast + season)*
2. **Plain-English Sentence Canvas:**
   - Wraps naturally via `Wrap(spacing: 8, runSpacing: 10)` so long chips never overflow or truncate on `375px` screens.
   - Tappable value chips (`primaryContainer` fill + subtle border + edit icon) open a focused bottom sheet (`showModalBottomSheet` with drag handle, close button, and explicit Apply button).
   - Clause list supports `ALL (AND)` / `ANY (OR)` toggle plus per-clause `EXCLUDE (NOT)` toggle for suppression rules (e.g., commute windows).
3. **Live Evaluation Preview Card:**
   - Evaluates the unsaved rule immediately against local cached weather, completion anchor, season calendar, and geofence state:
     - Shows *"Right now: Would NOT trigger (Weekday commute window 07:30–09:30 active)"* or *"Right now: WOULD trigger (2 months elapsed since Oct 7)"*.
4. **Progressive Disclosure Drawer ("Delivery & Safeguards"):**
   - Collapsed by default unless edited: preferred reminder hour, cooldown hours (`24h`), category tag, weather location / geofence zone binding, and quiet hours respect toggle.
5. **Unsaved Changes Guard:**
   - Prompts confirmation via `PopScope` only when draft state differs from initial state.
