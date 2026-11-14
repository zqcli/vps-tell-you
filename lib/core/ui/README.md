# `lib/core/ui` – design-system components

iOS look on both platforms, no `Platform` / `TargetPlatform` branching (the one exception is `app_glass.dart`, which reads the iOS version to pick the glass style). Visual
source of truth: `docs/ui-redesign/{style.css,app.js}`.

```dart
import '../core/ui/ui.dart';      // everything below + AppPalette / context.palette
```

Files: `app_scaffold` (page skeleton, nav bar, modal), `app_list` (sections, rows),
`app_form` (form rows, text field, switch), `app_controls` (search field, segmented, stepper,
chips, buttons), `app_widgets` (card, pill, banner, empty state, progress), `app_avatar`,
`app_overlays` (sheets, pickers, confirm, toast), `app_metrics`, `app_search_list`, `app_glass`.

## Rules of thumb

* **Colours**: never hardcode hex. `final p = context.palette;` →
  `p.bg, p.surface, p.text, p.text2, p.text3, p.separator, p.fill, p.primary,
  p.primarySoft, p.green/greenSoft, p.amber/amberSoft, p.red/redSoft`.
  `AppTints.{accent,amber,red,neutral}` select the `AppIconSquare` tile (soft background + coloured glyph); default = accent, `red` only for destructive rows, `amber` only for attention. Colour roles: accent = interactive/selected, amber = due ≤ 30 days, red = overdue/error/destructive, green = real success/online only, everything else neutral. `AppColors` (in
  `app_theme.dart`) is only for the PNG export renderer – do not use it in UI.
* **Numbers** (money, days, counters): `TextStyle(fontFeatures: kTabularFigures)`.
  Monospace (host, fingerprint): `kMonoTextStyle`.
* **Horizontal margin**: top-level blocks (`AppSection`, `AppCard`,
  `AppSearchField`, `AppMetricStrip`, `AppBanner`) already
  include the 16 px page margin. Do **not** pad the page body again.
  `AppChipRow` scrolls edge to edge with its own 16 px padding.
* **No outlined buttons / text fields.** Fields live in `AppFormRow`; actions
  are rows (`AppRow(center: true)`), `AppButton` (primary / tonal / plain) or
  nav bar buttons.
* A `StatusPill` next to long text must be wrapped in `Flexible` (it ellipsises).
* `ListView` + `AppBar` pages are replaced by `AppScaffold`; keep every
  `ValueKey`, put it on the widget that performs the action (`AppRow(key:)`,
  `AppNavButton.icon(key:)`, …).

## Page skeleton

| Component | Usage |
|---|---|
| `AppScaffold` | `AppScaffold(title: l10n.settings, subtitle: '…', actions: [AppNavButton.icon(Icons.add, tooltip: l10n.add, onPressed: add)], onRefresh: controller.refresh, children: [...])`. Large title that collapses to a centred small one with a blurred bar. Pushed pages get a back button labelled with the previous page's title automatically (`backLabel:` to override). `largeTitle: false` → small title only; `revealTitleOnScroll: true` hides it until the content scrolls (hero headers). `slivers: [...]` instead of `children` for long lists (`SliverList.builder`). `bottomBar:` fixed footer (e.g. a primary `AppButton`). Works inside Material `Scaffold` machinery: SnackBars, `ScaffoldMessenger`, dialogs unchanged; `RefreshFailureNotice` & friends are ordinary children. |
| `AppScaffold.modal` | Page-sheet form: `AppScaffold.modal(title: l10n.addServer, onAction: valid ? save : null, actionLabel: l10n.save, onCancel: confirmDiscard, actionBusy: saving, children: [...])`. "Cancel" left, bold action right (grey while `onAction == null`). |
| `showAppModal<T>` | `await showAppModal<bool>(context, builder: (_) => ServerFormPage(...))` – iOS page sheet (slides up, drag to dismiss, page behind scales). Close with `Navigator.pop(context, result)`. |
| `AppNavButton.icon / .text` | Items for `actions:`, iOS 26 rules: secondary buttons are monochrome (`text`) and neighbouring ones share ONE capsule (glass on iOS ≥ 26, subtle fill otherwise); `primary: true` = the single accent-tinted action ("+", "Save", never grouped); `bare: true` = plain accent glyph inside a row. Back = neutral circle with a chevron (label only for accessibility). |

## Grouped lists

| Component | Usage |
|---|---|
| `AppSection` | `AppSection(header: 'Ledger', headerAction: AppLinkButton(label: 'Edit', onPressed: edit), footer: 'Explanatory footnote', children: [rows])` – inset hairlines, radius 14, no border. `footerWidget:` for rich footers. |
| `AppRow` | `AppRow(icon: Icons.folder_outlined, title: 'Groups', subtitle: '…', value: '3', chevron: true, onTap: open)`; `leading: ProviderAvatar(...)`; `trailing: StatusPill(...)`; `destructive: true`; `center: true` (blue centred button row); `enabled: false`; `AppRow.custom(child: …)` for special content inside the row chrome. |
| `AppSwitchRow` | `AppSwitchRow(title: 'Notifications', value: on, onChanged: setOn)` (tap anywhere toggles). |
| `AppFormRow` | `AppFormRow(label: 'Name', required: true, errorText: err, child: AppTextField(controller: c, hint: 'HK-01'))`; `AppFormRow.pick(label: 'Provider', value: name, placeholder: 'Unspecified', onTap: choose)`; `stacked: true` for multi-line notes. |
| `AppPinnedSearch` + `AppLazySections` | Long searchable lists (hundreds of rows): `AppScaffold(title: …, slivers: [AppPinnedSearch(controller: q, placeholder: …, onChanged: (_) => setState(() {})), AppLazySections(sections: [AppListSection(header: 'Mine', count: n, itemBuilder: (ctx, i) => AppRow(...))])])`. The search field is pinned under the bar (autofocus off by default); sections look like `AppSection` but rows are built lazily; empty sections vanish. `AppListMessage('No matches.')` for an empty result. Matching helpers (accent/case/width-folded, CJK substring, `2 GB` ≙ `2gb`): `lib/core/search_match.dart`. Also used inside `AppScaffold.modal` for full-height pickers. |
| `AppTextField` | Borderless right-aligned `TextField` wrapper (`textAlign: TextAlign.start` for notes, `label:` = a11y label). |
| `AppKeyValueRow` | `AppKeyValueRow(label: 'OS', value: 'Debian 12', mono: false, onLongPress: copy)`; empty value shows "—". |
| `AppIconSquare` | `AppIconSquare(icon: Icons.key)` (30 px; 38 for tool tiles); `color: AppTints.red` for destructive. |

## Content components

| Component | Usage |
|---|---|
| `AppCard` | `AppCard(child: …, onTap: …)` free-form surface (radius 14). `margin: EdgeInsets.zero` when nested. |
| `StatusPill` | `StatusPill('Expired 2 days', tone: AppTone.red, dot: true)`; tones `neutral, amber, red, green, blue`. |
| `ExpiryPill` | `ExpiryPill(text, tone: expiryTone(days))` – due/expiry label: normal = plain text2 text (no pill), ≤ 30 days amber soft pill, overdue red soft pill; same height/weight. |
| `AppPressable` | `AppPressable(child: …)` – springy scale on press (used by `AppButton`, `AppChip`, tappable `AppCard`); no motion with Reduce Motion. |
| `ProviderAvatar` | `ProviderAvatar(name: provider?.name, mark: 'BWG', size: 42, starred: favorite)`; neutral tile with initials (no hashed colour), grey `?` for null. `logo: FileImage(file)` shows a picture on a white tile with a hairline border (both themes; decoded at `size × devicePixelRatio`, initials if it cannot be decoded); the semantics label is the name. In screens use `ProviderLogo(ledger:, provider:)` / `ProviderLogo(ledger:, directoryId:, name:)` (lib/providers/directory_widgets.dart), which finds the cached directory logo, so a provider looks the same everywhere. |
| `AppSearchField` | `AppSearchField(controller: q, placeholder: l10n.search, onChanged: …)`. Behaves like `UISearchBar`: a plain accent Cancel slides in while focused / non-empty (clears, `onChanged('')`, dismisses the keyboard); the Search key dismisses the keyboard and keeps the query. `AppScaffold` pages and sheets dismiss the keyboard on scroll drag and on a tap on empty space, so every search field and form behaves the same. |
| `AppSegmented<T>` | `AppSegmented<String>(options: {'a': 'GiB', 'b': 'TiB'}, value: v, onChanged: set, compact: true)` (compact inside form rows). |
| `AppStepper` | `AppStepper(value: vcpu, min: 1, max: 128, onChanged: set)`. |
| `AppSwitch` | `AppSwitch(value: v, onChanged: set, semanticLabel: '…')`. |
| `AppChip` / `AppChipRow` | `AppChipRow(children: [AppChip(label: 'All', count: 6, selected: true, onTap: …), AppChip(label: 'Filter', icon: Icons.tune_rounded, outlined: true)])` – selected = dark filled. |
| `AppMetricStrip` | **The rule for any "several small KPIs in a row"** (remaining value / days left / daily rate, counters …): `AppCard(child: AppMetricStrip(metrics: [AppMetric(label: 'Value left', value: r'$12.40'), AppMetric(label: 'Days left', value: '7 days'), AppMetric(label: 'Daily', value: r'$0.1370')]))`. 2–4 equal-width columns split by 0.5 px hairlines, **caption and figure both centered** (caption 13 secondary above figure 17 semibold tabular). Keep captions to 1–2 short words and figures pre-formatted (unknown → `—`). It measures real text and falls back to rows of two columns, then to caption-left / figure-right lines, so nothing clips at 320 px / 2× text. Never build ad-hoc `Row`s of `Column`s for this. `AppMetric(onTap:)` makes a column tappable (filters / drill-down, e.g. the server list counters, reminder overview); `onGradient: true` is the white-on-gradient variant. |
| `AppButton` | `AppButton(label: 'Add', icon: Icons.add, kind: AppButtonKind.tonal, compact: true, destructive: false, busy: saving, expand: true, onPressed: …)`. |
| `AppProgressBar` | `AppProgressBar(value: .92, tone: AppTone.amber)`. |
| `AppBanner` | `AppBanner(tone: AppTone.amber, icon: Icons.warning_amber_rounded, text: '…', onTap: …)`; `action:` puts a control with its own tap target (44 pt) where the chevron would be – connection errors use `ErrorBanner(text:, details:)` (lib/connections/error_details_ui.dart), which adds the ⓘ "Error Details" button. |
| `AppLogo` | `AppLogo(size: 64)`. The app mark (`AppLogoPainter`); decorative unless `semanticLabel` is set. Launcher icons are exported from the same painter: `flutter test tool/app_icon_test.dart && uv run --with pillow python tool/app_icons.py`. |
| `AppEmptyState` | `AppEmptyState(icon: Icons.dns_outlined, title: '…', message: '…', messageAccessory: ErrorDetailsButton(details: d), actions: [AppButton(...)])`. |

## Overlays

| Function | Usage |
|---|---|
| `showAppSheet<T>` | `showAppSheet<T>(context, title: 'Filter', builder: (ctx) => AppSection(children: [...]))` – grabber, title, ✕, scrollable, keyboard-aware. `Navigator.pop(ctx, value)` returns. |
| `showAppPicker<T>` | `await showAppPicker<int>(context, title: 'Cycle', selected: cycle, options: [AppPickerOption(value: 1, title: 'Monthly')], footnote: '…')` → value or `null` (use a sentinel such as `''` for a "None" option). |
| `showAppActionMenu<T>` | `showAppActionMenu<void>(context, title: server.name, actions: [AppMenuAction(label: 'Copy address', onPressed: copy), AppMenuAction(label: 'Archive', destructive: true, onPressed: archive)])` – callbacks run after the sheet closed; returns the chosen `value`. |
| `showAppConfirm` | `if (await showAppConfirm(context, title: …, message: …, action: …, dangerous: true))` – same signature/return as `confirmAction`. Dangerous → action sheet with red button; otherwise Cupertino alert. Full message always shown. |
| `showAppToast` | `showAppToast(context, 'Archived', actionLabel: 'Undo', onAction: undo)` – floating dark toast. |

## Old → new

| Old | New |
|---|---|
| `Scaffold` + `AppBar` + `ListView` | `AppScaffold(children: …)` |
| full-screen edit form route | `showAppModal` + `AppScaffold.modal` |
| `LedgerCard(child: Column(...))` of rows | `AppSection(children: [AppRow, …])` |
| `LedgerCard` for free content | `AppCard` |
| `InfoNote('…')` under a group | `AppSection(footer: '…')` |
| `LedgerBadge` | `StatusPill` |
| `confirmAction(...)` | `showAppConfirm(...)` (same args) |
| `showDialog(AlertDialog(... DropdownButton ...))` filters | `showAppPicker` / `showAppSheet` |
| `FilledButton` / `OutlinedButton` full width | `AppButton` (tonal / primary) or a centred `AppRow` |
| `OutlinedButton` in `Wrap` actions | `AppSection` rows or sheet items |
| `SwitchListTile` / `Switch.adaptive` | `AppSwitchRow` / `AppSwitch` |
| `SegmentedButton` / `ChoiceChip` row | `AppSegmented` / `AppChipRow` |
| `TextField` with outline | `AppFormRow(child: AppTextField(...))` |
| `ScaffoldMessenger…showSnackBar` | `showAppToast` (`showFailure` still works) |

The legacy widgets (`LedgerCard`, `LedgerBadge`, `InfoNote`,
`confirmAction`, `showFailure`) stay and are
restyled, so unmigrated pages already look close; `confirmAction` still shows a
Material `AlertDialog` (iOS-styled) so existing `find.byType(AlertDialog)` test
finders keep working until a page switches to `showAppConfirm`
(`CupertinoAlertDialog` / `CupertinoActionSheet`).

## Testing notes

* Back button: `find.byKey(const ValueKey('app-nav-back'))` (also has the
  "Back" tooltip). Sheet close: `ValueKey('app-sheet-close')`.
* Modal save/cancel: `find.text(l10n.save)` / `find.text(l10n.cancel)`.
* `AppSwitch` is a `CupertinoSwitch`; `AppSegmented` a
  `CupertinoSlidingSegmentedControl`; confirmations are `CupertinoAlertDialog` /
  `CupertinoActionSheet` (dangerous).
* `AppScaffold` is a `CustomScrollView`, so `find.byType(ListView)` no longer
  matches migrated pages – use `find.byType(Scrollable).first` or
  `CustomScrollView`.
* Pump with `pump(Duration)` instead of `pumpAndSettle` while an `AppButton`
  with `busy: true` is on screen (its spinner never settles).
* Do not use `Cupertino` icons (`CupertinoIcons`): the `cupertino_icons`
  package is not a dependency. Use Material icons.

## Alignment rules

* Section / list headers: use `AppSection(header:, headerAction:)` or, for custom
  headers, `AppHeaderRow(title:, action:)` – the action is always flush right,
  both sides shrink instead of overflowing at 320 px / 2×.
* Centered: metric-strip columns, stat tiles, quick actions, buttons (icon +
  label), empty states, "nothing here" placeholder rows inside a group, sheet
  and dialog titles / messages. Left-aligned: row titles, form labels,
  footnotes, banners.

## Glass (`AppGlass`)

Translucent chrome comes in two looks selected by `AppGlassStyle` (one code path, same sizes):
`frosted` (blur + palette tint + hairline; iOS < 26, Android, other) and `liquid` (iOS ≥ 26: blur + saturation,
lighter tint, 1 px specular rim, faint inner highlight – an emulation, Flutter has no Liquid Glass widget).
Resolution: `AppGlassScope` → `AppGlassConfig.debugOverride` → `--dart-define=APP_GLASS=liquid|frosted` → OS
detection (`AppGlassConfig.styleFor`, `osVersionReader` is injectable). `MediaQuery.highContrast` turns every
`AppGlass` into an opaque outlined surface.

Use `AppGlass(kind: bar | floating | control, …)` only for chrome over content (bars, nav buttons, search,
sheet top) – never for rows, cards or content. `context.glassStyle.isLiquid` for the few look differences
(floating tab bar, glass nav buttons).

## Haptics

`selectionClick` on segment / picker / tab / chip selection changes, `lightImpact` on swipe-action trigger and favourite toggle, `mediumImpact` when a `showAppModal` closes with a result (saved), `heavyImpact` right before a dangerous `showAppConfirm`. Never on plain taps.

## Motion & navigation (iOS 26/27)

* **`AppTabBar` + `AppTabPages`** (`app_tab_bar.dart`, `app_tab_pages.dart`; used by `HomeShell`). The tab bar is a floating glass capsule (iOS ≥ 26) or flat blurred bar with a *lens* under the selected tab. A tap springs the lens to the new tab: its leading edge on a stiff spring, the trailing edge on a softer one (stretch along the travel direction, ~3 % overshoot, ≈ 0.4 s). Press-and-drag scrubs the lens (it lifts and follows the finger almost directly), gives `selectionClick` per tab passed and selects on release; a plain tap gives one `selectionClick`; re-tapping the selected tab calls `onSelect` again (the shell scrolls the page to the top via `AppTabPagesState.scrollToTop`). Icon / label colours follow the lens position. Springs are integrated by hand (`_Spring`) and only repaint the bar – pages are never rebuilt during the animation. `AppTabPages` keeps visited pages alive, hands out identical widget instances and switches with a 120 ms cross-dissolve (no slide). Reduce Motion: lens jumps, no lift, instant page switch. Keys: tabs `ValueKey('tab-$i')`, pages `ValueKey('tab-page-$i')`, lens `ValueKey('tab-lens')`.
* **Nav bar** (`AppScaffold`): large title, inline title and the **scroll-edge effect** (`AppScrollEdge(amount:)`) are continuous functions of the scroll offset – the large title slides under the bar fading / shrinking slightly, the inline title fades in; blur + tint + soft edge (glass) or the classic bar fill + hairline (no glass) grow while content passes under the bar. Back button and action capsules are wrapped in `AppBarItemsTransition`: on push the incoming page's items fade / scale in and the covered page's items fade / scale out, driven by the route animations (an interactive edge swipe drags them along). Sheets (`AppScaffold.modal`) are not wrapped. A covered page no longer sprouts a back button (`route.isFirst` instead of `Navigator.canPop`).
* Tests: lens geometry via `tester.state<AppTabBarState>(find.byType(AppTabBar)).lensRect` (strip-local) – see `test/r20_motion_test.dart`. Pump once after starting an animation before measuring (tickers start on the next frame).
