# `lib/core/ui` – design-system components

iOS look on both platforms, with the approved G 清朗微彩 design as the visual
source of truth. There is no visual `Platform` / `TargetPlatform` branching
except the existing iOS-version glass-style gate in `app_glass.dart`.

```dart
import '../core/ui/ui.dart';      // everything below + AppPalette / context.palette
```

Files: `app_scaffold` (page skeleton, nav bar, modal), `app_list` (sections, rows),
`app_form` (form rows, text field, switch), `app_controls` (search field, segmented, stepper,
chips, buttons), `app_widgets` (card, pill, banner, empty state, progress), `app_avatar`,
`app_overlays` (sheets, pickers, confirm, toast), `app_metrics`, `app_search_list`, `app_glass`.

## Rules of thumb

* **Colours**: use `final p = context.palette;` rather than hardcoded colours.
  `p.bg`, `p.surface`, text, separator, fill and `p.primary` supply the neutral
  surfaces and blue actions. Use `p.text2` for ordinary row glyphs. `p.green` means
  actual success/online, `p.amber` attention, and `p.red` overdue/error or
  destructive action. Use colour with a descriptive label, not on its own.
  `AppColors` in `app_theme.dart` is only for the PNG export renderer.
* **Numbers** (money, days, counters): `TextStyle(fontFeatures: kTabularFigures)`.
  Monospace (host, fingerprint): `kMonoTextStyle`.
* **Horizontal margin**: top-level blocks (`AppSection`, `AppCard`,
  `AppSearchField`, `AppBanner`) already include the 16 px page margin.
  `AppMetricStrip` itself has no outer margin. Do **not** pad a page body twice.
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
| `AppRow` | `AppRow(icon: Icons.folder_outlined, title: 'Groups', subtitle: '…', value: '3', chevron: true, onTap: open)`; glyphs are neutral, with colour reserved for state and risk. `AppRow.custom(leading: AppRowIcon(icon: …), child: …)` keeps the same 21 px glyph, 24 px slot and separator inset. Use `AppDisclosureIcon(expanded: …)` for inline disclosure and `chevron: true` for navigation. |
| `AppSwitchRow` | `AppSwitchRow(title: 'Notifications', value: on, onChanged: setOn)` (tap anywhere toggles). |
| `AppFormRow` | `AppFormRow(label: 'Name', required: true, errorText: err, child: AppTextField(controller: c, hint: 'HK-01'))`; `AppFormRow.pick(label: 'Provider', value: name, placeholder: 'Unspecified', onTap: choose)`; `stacked: true` for multi-line notes. |
| `AppPinnedSearch` + `AppLazySections` | Long searchable lists (hundreds of rows): `AppScaffold(title: …, slivers: [AppPinnedSearch(controller: q, placeholder: …, onChanged: (_) => setState(() {})), AppLazySections(sections: [AppListSection(header: 'Mine', count: n, itemBuilder: (ctx, i) => AppRow(...))])])`. The search field is pinned under the bar (autofocus off by default); sections look like `AppSection` but rows are built lazily; empty sections vanish. `AppListMessage('No matches.')` for an empty result. Matching helpers (accent/case/width-folded, CJK substring, `2 GB` ≙ `2gb`): `lib/core/search_match.dart`. Also used inside `AppScaffold.modal` for full-height pickers. |
| `AppTextField` | Borderless right-aligned `TextField` wrapper (`textAlign: TextAlign.start` for notes, `label:` = a11y label). |
| `AppKeyValueRow` | `AppKeyValueRow(label: 'OS', value: 'Debian 12', mono: false, onLongPress: copy)`; empty value shows "—". |
| `AppIconSquare` | A soft icon tile for existing specialised uses. Prefer `AppRow(icon: ...)` for ordinary grouped lists rather than adding a tile to every row. |

## Content components

| Component | Usage |
|---|---|
| `AppCard` | `AppCard(child: …, onTap: …)` free-form surface (radius 14). `margin: EdgeInsets.zero` when nested. |
| `StatusPill` | `StatusPill('Expired 2 days', tone: AppTone.red, dot: true)`; tones `neutral, amber, red, green, blue`. |
| `ExpiryPill` | `ExpiryPill(text, tone: expiryTone(days))` – normal = plain text2, 0–29 days = amber, overdue = red. Projected repeat renewals stay neutral. |
| `AppPressable` | `AppPressable(child: …)` – springy scale on press (used by `AppButton`, `AppChip`, tappable `AppCard`); no motion with Reduce Motion. |
| `ProviderAvatar` | `ProviderAvatar(name: provider?.name, mark: 'BWG', size: 42, starred: favorite)`; neutral tile with initials (no hashed colour), grey `?` for null. `logo: FileImage(file)` shows a picture on a white tile with a hairline border (both themes; decoded at `size × devicePixelRatio`, initials if it cannot be decoded); the semantics label is the name. In screens use `ProviderLogo(ledger:, provider:)` / `ProviderLogo(ledger:, directoryId:, name:)` (lib/providers/directory_widgets.dart), which finds the cached directory logo, so a provider looks the same everywhere. |
| `AppSearchField` | `AppSearchField(controller: q, placeholder: l10n.search, onChanged: …)`. Behaves like `UISearchBar`: a plain accent Cancel slides in while focused / non-empty (clears, `onChanged('')`, dismisses the keyboard); the Search key dismisses the keyboard and keeps the query. `AppScaffold` pages and sheets dismiss the keyboard on scroll drag and on a tap on empty space, so every search field and form behaves the same. |
| `AppSegmented<T>` | `AppSegmented<String>(options: {'a': 'GiB', 'b': 'TiB'}, value: v, onChanged: set, compact: true)` (compact inside form rows); `maxLines: 2` reserves two lines for labels that need to wrap. |
| `AppStepper` | `AppStepper(value: vcpu, min: 1, max: 128, onChanged: set)`. |
| `AppSwitch` | `AppSwitch(value: v, onChanged: set, semanticLabel: '…')`. |
| `AppChip` / `AppChipRow` | `AppChipRow(children: [AppChip(label: 'All', count: 6, selected: true, onTap: …), AppChip(label: 'Filter', icon: Icons.tune_rounded, outlined: true)])` – selected = dark filled; `wrap: true` allows long labels to use multiple lines. |
| `AppMetricStrip` | `AppMetricStrip(metrics: [AppMetric(label: 'Value left', value: r'$12.40'), AppMetric(label: 'Days left', value: '7 days')])` uses equal-width centred columns and tabular figures. By default it reflows when text does not fit; `keepRow: true` retains a single row for page summaries, wrapping captions and fitting long figures. `AppMetric(onTap:)` makes a column tappable with button semantics; `semanticLabel:` can supply a complete localized spoken label including the value when the visual caption is abbreviated. Put it directly on the page or inside an `AppCard` as appropriate. |
| `AppButton` | `AppButton(label: 'Add', icon: Icons.add, kind: AppButtonKind.tonal, compact: true, destructive: false, busy: saving, expand: true, onPressed: …)`. |
| `AppProgressBar` | `AppProgressBar(value: .92, tone: AppTone.amber)`. |
| `AppBanner` | `AppBanner(tone: AppTone.amber, icon: Icons.warning_amber_rounded, text: '…', onTap: …)`; `action:` puts a control with its own tap target (44 pt) where the chevron would be – connection errors use `ErrorBanner(text:, details:)` (lib/connections/error_details_ui.dart), which adds the ⓘ "Error Details" button. |
| `AppLogo` | `AppLogo(size: 64)`. The app mark (`AppLogoPainter`); decorative unless `semanticLabel` is set. Launcher icons are exported from the same painter: `flutter test tool/app_icon_test.dart && uv run --with pillow python tool/app_icons.py`. |
| `AppEmptyState` | `AppEmptyState(icon: Icons.dns_outlined, title: '…', message: '…', messageAccessory: ErrorDetailsButton(details: d), actions: [AppButton(...)])`. |

## Overlays

| Function | Usage |
|---|---|
| `showAppSheet<T>` | `showAppSheet<T>(context, title: 'Filter', builder: (ctx) => AppSection(children: [...]))` – grabber, title, ✕, scrollable, keyboard-aware. `Navigator.pop(ctx, value)` returns. |
| `AppChoiceMenu<T extends Enum>` | Anchored, single-choice menu for short lists (sort order, payment window). Show the current value in the trigger and a checkmark in the menu. |
| `AppSwipeRow` | Reveal `leading` or `trailing` actions without triggering them. Keep a tap or menu alternative. Give each action a stable key and a full `semanticLabel` when using a short label. |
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

`InfoNote`, `confirmAction`, and `showFailure` remain for their existing
call sites; the unused `LedgerCard` and `LedgerBadge` have been removed.
`confirmAction` still shows a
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

* **`AppTabBar` + `AppTabPages`** (`app_tab_bar.dart`, `app_tab_pages.dart`; used by `HomeShell`). Both glass styles use an inset floating bar with a small blue marker behind the selected icon. A tap springs the marker to the new tab; press-and-drag scrubs it, gives `selectionClick` per tab passed and selects on release. A plain tap gives one selection haptic; re-tapping the selected tab calls `onSelect` again so the shell scrolls it to the top. Icon/label colours follow the marker; animation repaints only the bar. `AppTabPages` retains visited pages and switches with a 120 ms cross-dissolve. Reduce Motion jumps the marker and switches instantly. Keys: `tab-$i`, `tab-page-$i`, `tab-lens`.
* **Nav bar** (`AppScaffold`): the trailing action aligns with an expanded large title and moves into the toolbar as it collapses. Large title, inline title and the **scroll-edge effect** (`AppScrollEdge(amount:)`) vary continuously with the scroll offset; the large title fades / shrinks as the inline title and blurred edge appear. Back button and action capsules are wrapped in `AppBarItemsTransition`: on push the incoming page's items fade / scale in and the covered page's items fade / scale out, driven by the route animations (an interactive edge swipe drags them along). Sheets (`AppScaffold.modal`) are not wrapped. A covered page no longer sprouts a back button (`route.isFirst` instead of `Navigator.canPop`).
* Tests: lens geometry via `tester.state<AppTabBarState>(find.byType(AppTabBar)).lensRect` (strip-local) – see `test/r20_motion_test.dart`. Pump once after starting an animation before measuring (tickers start on the next frame).
