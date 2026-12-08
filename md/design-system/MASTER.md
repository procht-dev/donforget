# donforget — Master Design System (`ui-ux-pro-max`)

> **Style:** Flat Design (Precision Everyday Utility) · **Modes:** Light & Dark (dual-tested) · **Stack:** Flutter 3.44+ (Material 3 + Platform-Adaptive Idioms)  
> **Token Source:** [`tokens.json`](./tokens.json)

---

## 1. Visual Direction & Philosophy

**donforget** handles everyday context-driven life reminders (home filters, car maintenance, pool winterization, garden watering, seasonal frost, location-aware errands). Its UI must feel **calm, legible outdoors or indoors, scannable in under 2 seconds, and zero-clutter**:

- **No heavy drop shadows or glossy gradients:** Flat cards differentiated cleanly by 1dp hairline borders and tonal surface contrast.
- **Vector icons only (Zero structural emojis):** Use a single consistent outline/rounded vector family (`lucide_icons` or `material_symbols_rounded` at consistent `1.75–2.0px` stroke weight). Never render emoji characters in navigation, status badges, or controls.
- **No color-only status:** Every urgency/health state pairs color with an icon and explicit text badge (`Due now`, `Watching`, `Snoozed`, `Weather stale`).

---

## 2. Semantic Color Tokens (WCAG AA/AAA Verified)

Never embed raw `Color(0xFF...)` hex literals in feature widgets; always resolve via `Theme.of(context).colorScheme` and a custom `DonforgetColors` `ThemeExtension`.

| Semantic Token | Light Mode Hex | Dark Mode Hex | Usage & Minimum Contrast |
| :--- | :--- | :--- | :--- |
| `primary` | `#0F766E` (Teal 700) | `#2DD4BF` (Teal 400) | Primary brand actions, active filters, rule chips (`>=5.4:1` light, `>=9.8:1` dark with paired `onPrimary`) |
| `onPrimary` | `#FFFFFF` | `#042F2E` | Labels/icons inside filled primary buttons |
| `primaryContainer` | `#CCFBF1` | `#115E59` | Tappable sentence-builder chips, active category pills |
| `onPrimaryContainer` | `#115E59` | `#CCFBF1` | Text inside chips (`>=6.8:1`) |
| `accent` | `#C2410C` (Orange 700) | `#FB923C` (Orange 400) | "Due Now / Needs Attention" highlights & Mark Done CTA |
| `onAccent` | `#FFFFFF` | `#1C0A00` | Text on accent badges/buttons (`>=5.1:1`) |
| `background` | `#F4FAF9` | `#0B1315` | Scaffold canvas |
| `foreground` | `#0F172A` | `#F1F5F9` | Primary body & title text (`>=15:1`) |
| `card` | `#FFFFFF` | `#111D20` | Task cards, live preview panel, settings groups |
| `muted` | `#E2EEEC` | `#1B2A2E` | Watching/paused surface fills, weather bar |
| `mutedForeground` | `#475569` | `#CBD5E1` | Secondary telemetry (`Synced 2h ago`, `Day 2 of 3`) (`>=4.5:1`) |
| `border` | `#B8D8D3` | `#2A4146` | 1dp card outlines & dividers (visible in both modes) |
| `warning` | `#B45309` | `#FBBF24` | `STALE_WEATHER` / revoked permission banners |
| `success` | `#15803D` | `#4ADE80` | Condition met / completed timeline checkmarks |
| `destructive` | `#B91C1C` | `#F87171` | Delete task, clear local cache, reset actions |

---

## 3. Typography & Spacing Rhythm

- **Font Family:** `Inter` (loaded locally via bundled asset / `google_fonts` with offline fallback to system sans-serif so offline cold-starts never show invisible text).
- **Type Scale (Dynamic Type / `MediaQuery.textScalerOf` safe):**
  - `display` (`28sp`, Weight `700`, line-height `1.2`) — Screen headlines
  - `headline` (`22sp`, Weight `600`, line-height `1.25`) — Section headers ("Needs Attention")
  - `title` (`18sp`, Weight `600`, line-height `1.3`) — Task card titles
  - `body` (`16sp`, Weight `400`, line-height `1.5`) — Rule prose, notes, helper copy (**minimum 16sp body**)
  - `label` (`14sp`, Weight `500`, line-height `1.35`) — Chips, buttons, action labels
  - `caption` (`12sp`, Weight `500`, line-height `1.4`) — Telemetry metadata (`fontFeatures: [FontFeature.tabularFigures()]` for counters, timers, temperatures, and millimeter amounts!)
- **8dp Spacing Rhythm:** `4 / 8 / 16 / 24 / 32 dp`. Page horizontal gutter: `16dp` on phones (`<600dp`), `24dp` + max content width `680dp` centered on tablets/foldables (`>=600dp`).

---

## 4. Flutter Interaction, Motion & Accessibility Rules

1. **Touch Targets:** Every interactive control (buttons, chips, list icons, snooze triggers) must be at least **`48×48dp`** (`44×44pt` on iOS) using `MaterialTapTargetSize.padded` or explicit hit-area padding, with **`>=8dp` spacing** between adjacent targets.
2. **Screen Reader & Semantics:**
   - Wrap custom tappable chips/cards with `Semantics(button: true, label: ...)`; never ship raw `GestureDetector` controls without `Semantics`.
   - Mark purely decorative icons beside visible text with `ExcludeSemantics()`.
   - Preserve logical reading order and typed GoRouter route parameters (`TaskDetailRoute(taskId: ...)`).
3. **Motion Tokens (Respecting `MediaQuery.disableAnimationsOf(context)`):**
   - Enter/Expand: `220ms`, `Curves.easeOutCubic`
   - Exit/Dismiss: `140ms`, `Curves.easeInCubic` (~65% of enter duration)
   - Press feedback: `100ms` ink/opacity transition — **no layout-shifting scale/padding jumps**.
   - Use `AnimatedContainer` / `AnimatedOpacity` / `AnimatedCrossFade` for simple state transitions; dispose all explicit `AnimationController`s and `TextEditingController`s in `dispose()`.
4. **Lists & Scroll Performance:**
   - Use `CustomScrollView` + `SliverList.builder` (with `itemExtent` where row heights are uniform) rather than nested `ListView`s.
   - Always wrap scrollables in `SafeArea` (or `SliverSafeArea`) and account for bottom navigation/FAB inset so the last card is never obscured.
5. **Forms & Undo Discipline:**
   - Use `Form` + `GlobalKey<FormState>`, validate on submit/blur (not premature keystroke nag), preserve user input on error, show inline error messages below the field, and confirm destructive discards only when form state is dirty.
   - Provide an immediate **5-second Undo SnackBar** on "Mark Done" and "Delete".

---

## 5. Pre-Delivery Verification Gate (Every UI Phase)

- [ ] Tested in both Light and Dark themes (`ThemeMode.light` & `ThemeMode.dark`)
- [ ] Tested at `375px` narrow phone width, landscape orientation, and `2.0x` system font scaling without horizontal overflow or clipped labels
- [ ] Verified with `MediaQuery.disableAnimations == true` (reduced motion)
- [ ] Verified all icons are vector (zero emojis) and all interactive elements have `Semantics` labels & `>=48dp` targets
- [ ] Verified `flutter test` golden/widget tests cover Dashboard, Rule Builder, Task Detail, and Settings
