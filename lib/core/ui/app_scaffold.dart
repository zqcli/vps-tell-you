import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show
        CupertinoButton,
        CupertinoPageScaffoldBackgroundColor,
        CupertinoSheetRoute,
        CupertinoSliverRefreshControl,
        showCupertinoSheet;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, SystemUiOverlayStyle;

import '../../l10n/locale_preference.dart';
import '../app_palette.dart';
import 'app_glass.dart';
import 'app_nav_motion.dart';
import 'app_scroll_edge.dart';

/// Remembers the title of each page so that a pushed page can label its back
/// button with the previous page's title ("‹ Servers"), like iOS.
///
/// Add [AppRouteTitles.createObserver] to `MaterialApp.navigatorObservers` (done in
/// `LedgerApp`). Without the observer (for example a bare test app) the back
/// button simply reads "Back". [AppScaffold] registers its title
/// automatically; nothing to do in pages.
abstract final class AppRouteTitles {
  static final _titles = Expando<String>('AppRouteTitles.title');
  static final _previous = Expando<Route<dynamic>>('AppRouteTitles.previous');
  static final _next = Expando<Route<dynamic>>('AppRouteTitles.next');

  /// Creates an observer recording the route stack. Use one per `Navigator`
  /// (`MaterialApp.navigatorObservers`).
  static NavigatorObserver createObserver() => _TitleObserver();

  /// Title registered for the page that is below [route], if any.
  static String? previousTitle(Route<dynamic> route) {
    final previous = _previous[route];
    return previous == null ? null : _titles[previous];
  }

  /// The route most recently pushed on top of [route] (it stays set while
  /// that route is being popped, so a reversing transition keeps its kind).
  /// `null` without the observer.
  static Route<dynamic>? nextOf(Route<dynamic> route) => _next[route];

  /// Whether [route] is covered by a sheet (`showAppModal` /
  /// `showCupertinoSheet`) rather than by a full-screen page.
  static bool coveredBySheet(Route<dynamic> route) =>
      _next[route] is CupertinoSheetRoute;

  /// Registers [title] as the title of the route that owns [context].
  static void register(BuildContext context, String title) {
    final route = ModalRoute.of(context);
    if (route != null) _titles[route] = title;
  }
}

class _TitleObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppRouteTitles._previous[route] = previousRoute;
    if (previousRoute != null) AppRouteTitles._next[previousRoute] = route;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null && oldRoute != null) {
      final below = AppRouteTitles._previous[oldRoute];
      AppRouteTitles._previous[newRoute] = below;
      if (below != null) AppRouteTitles._next[below] = newRoute;
    }
  }
}

/// Button for the navigation bar, following the iOS 26 bar-item rules:
///
/// * **Secondary** (default): monochrome – the glyph / label uses the text
///   colour. Neighbouring secondary buttons of `AppScaffold.actions` are
///   grouped into ONE capsule (glass on iOS ≥ 26, a subtle fill otherwise).
/// * **Primary** (`primary: true`): the single prominent action ("+", "Save")
///   – an accent-tinted capsule with an on-accent glyph. It is never grouped.
/// * **Bare** (`bare: true`): a plain accent glyph for use inside rows (not in
///   a bar): no capsule.
///
/// ```dart
/// AppScaffold(title: l10n.servers, actions: [
///   AppNavButton.icon(Icons.tune, tooltip: l10n.filter, onPressed: filter),
///   AppNavButton.icon(Icons.add, primary: true, tooltip: l10n.add, onPressed: add),
/// ], …)
/// ```
class AppNavButton extends StatelessWidget {
  /// Icon button (40 × 36 inside its capsule).
  const AppNavButton.icon(
    IconData this.icon, {
    super.key,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.primary = false,
    this.bare = false,
  }) : label = null,
       bold = false;

  /// Text button; [bold] gives the confirming action look ("Save").
  const AppNavButton.text(
    String this.label, {
    super.key,
    required this.onPressed,
    this.bold = false,
    this.color,
    this.primary = false,
    this.bare = false,
  }) : icon = null,
       tooltip = null;

  final IconData? icon;
  final String? label;

  /// `null` renders the disabled look.
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool bold;

  /// Overrides the glyph colour (e.g. red for a destructive action, amber for
  /// an active favourite star).
  final Color? color;

  /// The one prominent, accent-tinted action of a bar.
  final bool primary;

  /// Plain accent glyph without a capsule (inside rows).
  final bool bare;

  static const double _height = 36;

  /// Glyph / label colour of this button.
  Color _foreground(AppPalette p) {
    if (primary) return onPressed == null ? p.text3 : p.onPrimary;
    if (onPressed == null) return p.text3;
    return color ?? (bare ? p.primary : p.text);
  }

  /// The tappable glyph without any capsule around it.
  Widget _item(BuildContext context) {
    final p = context.palette;
    final fg = _foreground(p);
    final Widget child = icon != null
        ? SizedBox(
            width: primary ? 38 : 40,
            height: _height,
            child: Center(child: Icon(icon, size: 22, color: fg)),
          )
        : Padding(
            padding: EdgeInsets.symmetric(horizontal: primary ? 12 : 9),
            child: SizedBox(
              height: _height,
              child: Center(
                widthFactor: 1,
                child: Text(
                  label!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: bold || primary
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: fg,
                  ),
                ),
              ),
            ),
          );
    final button = CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(36, _height),
      onPressed: onPressed,
      child: child,
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }

  @override
  Widget build(BuildContext context) {
    // Inside a shared capsule only the glyph is drawn.
    if (context.getInheritedWidgetOfExactType<_NavGroupScope>() != null) {
      return _item(context);
    }
    if (bare) {
      final p = context.palette;
      final fg = _foreground(p);
      final button = CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(40, 40),
        onPressed: onPressed,
        child: icon != null
            ? Icon(icon, size: 24, color: fg)
            : Text(label!, style: TextStyle(fontSize: 17, color: fg)),
      );
      return tooltip == null
          ? button
          : Tooltip(message: tooltip!, child: button);
    }
    return _NavCapsule(
      primary: primary,
      enabled: onPressed != null,
      children: [_item(context)],
    );
  }
}

/// Marks the subtree of a shared capsule: [AppNavButton]s inside draw only
/// their glyph (the capsule paints the background).
class _NavGroupScope extends InheritedWidget {
  const _NavGroupScope({required super.child});

  @override
  bool updateShouldNotify(_NavGroupScope old) => false;
}

/// Capsule that holds one or more bar items (iOS 26 toolbar grouping).
class _NavCapsule extends StatelessWidget {
  const _NavCapsule({
    required this.children,
    this.primary = false,
    this.enabled = true,
  });

  final List<Widget> children;
  final bool primary;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final row = _NavGroupScope(
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
    final Widget capsule;
    if (primary) {
      capsule = DecoratedBox(
        decoration: BoxDecoration(
          color: enabled ? p.primary : Color.alphaBlend(p.fill, p.surface),
          borderRadius: AppGlass.capsule,
        ),
        child: row,
      );
    } else {
      capsule = AppGlass(
        kind: AppGlassKind.control,
        borderRadius: AppGlass.capsule,
        blur: false,
        frostedFill: p.fill,
        child: row,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: capsule,
    );
  }
}

/// Lays out the `actions:` of a bar: runs of secondary [AppNavButton]s share
/// one capsule, a primary button stands alone, anything else is kept as is.
List<Widget> _groupNavActions(List<Widget> actions) {
  final out = <Widget>[];
  var run = <Widget>[];
  void flush() {
    if (run.isEmpty) return;
    out.add(run.length == 1 ? run.first : _NavCapsule(children: run));
    run = <Widget>[];
  }

  for (final a in actions) {
    if (a is AppNavButton && !a.primary && !a.bare) {
      run.add(a);
    } else {
      flush();
      out.add(a);
    }
  }
  flush();
  return out;
}

/// iOS 26 back button: a neutral circle with a chevron. The previous page's
/// title is kept as the accessibility label and tooltip.
class _BackButton extends StatelessWidget {
  const _BackButton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tooltip = MaterialLocalizations.of(context).backButtonTooltip;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        label: label,
        button: true,
        excludeSemantics: true,
        onTap: () => Navigator.maybePop(context),
        child: CupertinoButton(
          key: const ValueKey('app-nav-back'),
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.maybePop(context),
          child: AppGlass(
            kind: AppGlassKind.control,
            borderRadius: AppGlass.capsule,
            blur: false,
            frostedFill: p.fill,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Center(
                child: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 18,
                  color: p.text,
                  textDirection: Directionality.of(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Page skeleton of the redesigned UI: a [CustomScrollView] under an iOS
/// navigation bar.
///
/// * **Large title** (default): big left-aligned title that collapses into a
///   centred small title with a translucent blurred bar when scrolled.
/// * `largeTitle: false`: always-small centred title (detail pages, sheets).
/// * Pushed pages automatically get a back button labelled with the previous
///   page's title (see [AppRouteTitles]); override with [backLabel].
/// * [AppScaffold.modal] is the page-sheet variant for forms: "Cancel" on
///   the left, a bold [actionLabel] on the right (disabled while [onAction] is
///   null). Open it with [showAppModal].
/// * Pass [onRefresh] for iOS pull-to-refresh.
///
/// It is a Material [Scaffold] underneath, so SnackBars, `SnackBar`s and
/// dialogs behave as before, and widgets such as `RefreshFailureNotice` can be
/// used as ordinary children.
///
/// Provide either [children] (simple pages) or [slivers] (long lists:
/// `SliverList.builder`). Children are laid out edge to edge – the grouped
/// building blocks ([AppSection], [AppCard], …) already include the 16 px
/// page margin. Bottom padding for the tab bar / home indicator is added
/// automatically.
///
/// ```dart
/// AppScaffold(
///   title: l10n.settings,
///   subtitle: 'v0.1.0',
///   onRefresh: controller.refresh,
///   actions: [AppNavButton.icon(Icons.add, onPressed: add)],
///   children: [
///     AppSection(header: l10n.ledger, children: [AppRow(title: 'Groups', chevron: true, onTap: open)]),
///   ],
/// )
/// ```
class AppScaffold extends StatefulWidget {
  const AppScaffold({
    super.key,
    required this.title,
    this.largeTitle = true,
    this.subtitle,
    this.backLabel,
    this.leading,
    this.actions = const [],
    this.children = const [],
    this.slivers,
    this.onRefresh,
    this.controller,
    this.bottomBar,
    this.revealTitleOnScroll = false,
    this.resizeToAvoidBottomInset = true,
  }) : modal = false,
       cancelLabel = null,
       onCancel = null,
       actionLabel = null,
       onAction = null,
       actionBusy = false;

  /// Page-sheet variant for add / edit forms.
  const AppScaffold.modal({
    super.key,
    required this.title,
    this.cancelLabel,
    this.onCancel,
    this.actionLabel,
    this.onAction,
    this.actionBusy = false,
    this.children = const [],
    this.slivers,
    this.controller,
    this.bottomBar,
    this.resizeToAvoidBottomInset = true,
  }) : modal = true,
       largeTitle = false,
       subtitle = null,
       backLabel = null,
       leading = null,
       actions = const [],
       onRefresh = null,
       revealTitleOnScroll = false;

  /// Title shown large and, collapsed, in the centre of the bar.
  final String title;

  /// `false` for a permanently small centred title.
  final bool largeTitle;

  /// Grey caption below the large title; scrolls away with the content.
  final String? subtitle;

  /// Text of the back button. Defaults to the previous page's title.
  final String? backLabel;

  /// Replaces the automatic back button.
  final Widget? leading;

  /// Trailing bar buttons, usually [AppNavButton]s.
  final List<Widget> actions;

  /// Body widgets (ignored when [slivers] is given).
  final List<Widget> children;

  /// Body slivers for long lists.
  final List<Widget>? slivers;

  /// Enables pull-to-refresh; the returned future ends the spinner.
  final Future<void> Function()? onRefresh;

  /// Scroll controller; defaults to the [PrimaryScrollController].
  final ScrollController? controller;

  /// Fixed widget under the content, e.g. a primary [AppButton]. It is
  /// wrapped in a blurred bar with a hairline and the bottom safe area.
  final Widget? bottomBar;

  /// With `largeTitle: false`: keep the title transparent until content
  /// scrolls under the bar (hero headers on the detail page).
  final bool revealTitleOnScroll;

  final bool resizeToAvoidBottomInset;

  /// Whether this is the page-sheet form variant.
  final bool modal;

  /// Modal: left button text (default "Cancel").
  final String? cancelLabel;

  /// Modal: left button action (default: `Navigator.maybePop`). Use it to ask
  /// for discard confirmation.
  final VoidCallback? onCancel;

  /// Modal: right bold button text (default "Save").
  final String? actionLabel;

  /// Modal: right button action; `null` disables it.
  final VoidCallback? onAction;

  /// Modal: shows a spinner instead of the action label and ignores taps.
  final bool actionBusy;

  @override
  State<AppScaffold> createState() => _AppScaffoldState();
}

class _AppScaffoldState extends State<AppScaffold> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _registerTitle();
  }

  @override
  void didUpdateWidget(AppScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.title != widget.title) _registerTitle();
  }

  void _registerTitle() {
    // Hidden tabs keep their state but must not claim the route's title.
    if (TickerMode.valuesOf(context).enabled) {
      AppRouteTitles.register(context, widget.title);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final l10n = context.l10n;
    // `isFirst`, not `Navigator.canPop`: a page that gets covered must not
    // sprout a back button while the next one slides in.
    final route = ModalRoute.of(context);
    final canPop = route != null && !route.isFirst;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    Widget? leading = widget.leading;
    if (widget.modal) {
      leading = AppNavButton.text(
        widget.cancelLabel ?? l10n.cancel,
        onPressed: widget.onCancel ?? () => Navigator.maybePop(context),
      );
    } else if (leading == null && canPop) {
      leading = _BackButton(
        label:
            widget.backLabel ??
            AppRouteTitles.previousTitle(route) ??
            MaterialLocalizations.of(context).backButtonTooltip,
      );
    }

    // Items arrive / leave with the route transition (not for sheets).
    Widget? wrapItems(Widget? w) =>
        w == null || widget.modal ? w : AppBarItemsTransition(child: w);

    if (leading != null) {
      leading = Padding(
        padding: const EdgeInsetsDirectional.only(start: 8),
        child: leading,
      );
    }

    final actions = widget.modal
        ? <Widget>[
            widget.actionBusy
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : AppNavButton.text(
                    widget.actionLabel ?? l10n.save,
                    bold: true,
                    primary: true,
                    onPressed: widget.onAction,
                  ),
          ]
        : widget.actions;
    final grouped = _groupNavActions(actions);
    final trailing = grouped.isEmpty
        ? null
        : Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < grouped.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  grouped[i],
                ],
              ],
            ),
          );

    // Large titles keep a line of the (clamped) text scale, like iOS.
    final largeExtent = widget.largeTitle
        ? math.max(
            _kLargeTitleExtent,
            12 +
                1.2 *
                    MediaQuery.textScalerOf(context)
                        .clamp(maxScaleFactor: 1.3)
                        .scale(_kLargeTitleSize),
          )
        : 0.0;
    final bar = SliverPersistentHeader(
      pinned: true,
      delegate: _BarDelegate(
        topInset: MediaQuery.paddingOf(context).top,
        title: widget.title,
        leading: wrapItems(leading),
        trailing: wrapItems(trailing),
        palette: p,
        revealTitleOnScroll: widget.revealTitleOnScroll,
        modal: widget.modal,
        largeExtent: largeExtent,
      ),
    );

    final scroll = CustomScrollView(
      controller: widget.controller,
      // Dragging the page puts the keyboard away (iOS "interactive" dismiss).
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        bar,
        if (widget.onRefresh != null)
          CupertinoSliverRefreshControl(onRefresh: widget.onRefresh),
        if (widget.subtitle != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                widget.subtitle!,
                style: TextStyle(fontSize: 13, height: 1.4, color: p.text2),
              ),
            ),
          ),
        if (widget.slivers != null)
          ...widget.slivers!
        else
          SliverList(delegate: SliverChildListDelegate(widget.children)),
        SliverToBoxAdapter(child: SizedBox(height: bottomInset + 28)),
      ],
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (p.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: p.bg,
          ),
      child: CupertinoPageScaffoldBackgroundColor(
        color: p.bg,
        child: Scaffold(
          backgroundColor: p.bg,
          resizeToAvoidBottomInset: widget.resizeToAvoidBottomInset,
          // A tap on empty page space also puts the keyboard away. The
          // detector only sees taps no child (row, button, field) claimed,
          // because the deepest tap recognizer wins the arena.
          body: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: scroll,
          ),
          bottomNavigationBar: widget.bottomBar == null
              ? null
              : _BottomBar(child: widget.bottomBar!),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AppGlass(
    edge: AppGlassEdge.top,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: child,
      ),
    ),
  );
}

const double _kLargeTitleExtent = 52;
const double _kLargeTitleSize = 32;

/// Linear 0…1 ramp of [v] between [from] and [to].
double _ramp(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// Pinned navigation bar of [AppScaffold].
///
/// Everything is a continuous function of the scroll offset (no toggles):
///
/// * the **large title** lives at the bottom of the header, so it scrolls
///   with the content; while it slides under the bar it fades and shrinks a
///   little, anchored at its leading baseline (and stretches slightly on
///   overscroll);
/// * the centred **inline title** fades in as the large one disappears;
/// * the **scroll-edge effect** ([AppScrollEdge]) – blur / tint / soft edge,
///   or the classic bar fill without glass – grows while content passes under
///   the bar.
///
/// Small-title pages (`largeExtent == 0`, sheets) show the inline title at once
/// and ramp the scroll-edge effect over the first 24 px of scrolling.
class _BarDelegate extends SliverPersistentHeaderDelegate {
  _BarDelegate({
    required this.topInset,
    required this.title,
    required this.leading,
    required this.trailing,
    required this.palette,
    required this.revealTitleOnScroll,
    required this.modal,
    required this.largeExtent,
  });

  final double topInset;
  final String title;
  final Widget? leading, trailing;
  final AppPalette palette;
  final bool revealTitleOnScroll, modal;
  final double largeExtent;

  // A page sheet starts below the status bar, so it needs no top inset.
  double get _top => modal ? 0 : topInset;
  double get _toolbar => _top + 44;

  @override
  double get minExtent => _toolbar;

  @override
  double get maxExtent => _toolbar + largeExtent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // A pinned header whose min and max extent are equal never reports
    // `overlapsContent`; the scroll offset (shrinkOffset) is the reliable signal.
    final s = shrinkOffset;
    final large = largeExtent;

    final double edge;
    final double inlineOpacity;
    if (large > 0) {
      // Content only reaches the bar once the large title is gone.
      edge = _ramp(s, large - 8, large + 16);
      inlineOpacity = _ramp(s, large - 22, large - 2);
    } else {
      edge = _ramp(s, 0, 24);
      inlineOpacity = revealTitleOnScroll ? _ramp(s, 40, 70) : 1;
    }

    Widget? largeTitle;
    if (large > 0) {
      final slide = _ramp(s, large * .25, large * .85);
      final stretch = s < 0 ? (-s).clamp(0.0, 90.0) / 90 * .06 : 0.0;
      final scale = 1 - .06 * slide + stretch;
      // Clipped at the toolbar: the title slides *under* the bar.
      largeTitle = ClipRect(
        child: Align(
          alignment: AlignmentDirectional.bottomStart,
          child: Opacity(
            opacity: 1 - slide,
            child: Transform.scale(
              scale: scale,
              alignment: AlignmentDirectional.bottomStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: 20,
                  end: 20,
                  bottom: 8,
                ),
                child: ExcludeSemantics(
                  excluding: inlineOpacity >= .5,
                  child: Semantics(
                    header: true,
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: _kLargeTitleSize,
                          fontWeight: FontWeight.w700,
                          letterSpacing: .2,
                          color: palette.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        Positioned.fill(child: AppScrollEdge(amount: edge)),
        Positioned.fill(
          child: _BarToolbar(
            topInset: _top,
            trailingOffset: large > 0 ? math.max(0, large - s) : 0,
            leading: leading,
            trailing: trailing,
            largeTitle: largeTitle,
            middle: Opacity(
              opacity: inlineOpacity,
              child: ExcludeSemantics(
                excluding: inlineOpacity < .5,
                child: Semantics(
                  header: true,
                  // Bars keep a dynamic-type ceiling, like UIKit's.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: _BarTitle(title: title, color: palette.text),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  bool shouldRebuild(_BarDelegate old) =>
      topInset != old.topInset ||
      title != old.title ||
      leading != old.leading ||
      trailing != old.trailing ||
      palette != old.palette ||
      revealTitleOnScroll != old.revealTitleOnScroll ||
      modal != old.modal ||
      largeExtent != old.largeExtent;
}

/// Opens [builder] (usually returning an [AppScaffold.modal]) as an iOS page
/// sheet that slides up below the status bar, can be dragged down to dismiss
/// and scales the page behind it.
///
/// Pop it with `Navigator.pop(context, result)`; the result completes the
/// returned future.
///
/// ```dart
/// final saved = await showAppModal<bool>(
///   context,
///   builder: (_) => ServerFormPage(controller: controller),
/// );
/// ```
Future<T?> showAppModal<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  RouteSettings? settings,
}) => showCupertinoSheet<T>(
  context: context,
  settings: settings,
  scrollableBuilder: (sheetContext, controller) => PopScope<T>(
    // A modal closed with a result (`true` after "Save") is a successful
    // save: confirm it with a medium tap. Cancel / drag-down give none.
    onPopInvokedWithResult: (didPop, result) {
      if (didPop && result != null && result != false) {
        HapticFeedback.mediumImpact();
      }
    },
    child: PrimaryScrollController(
      controller: controller,
      child: Builder(builder: builder),
    ),
  ),
);

/// Leading / middle / trailing layout of the bar.
///
/// Like `NavigationToolbar(centerMiddle: true)` the title is centred on the
/// bar – but when it would not fit between asymmetric buttons ("Cancel" vs a
/// primary "Save") it slides toward the roomier side instead of being
/// ellipsised early, and only truncates when the space between the buttons is
/// really used up.
class _BarToolbar extends StatelessWidget {
  const _BarToolbar({
    required this.topInset,
    required this.trailingOffset,
    this.leading,
    this.middle,
    this.trailing,
    this.largeTitle,
  });

  final double topInset, trailingOffset;
  final Widget? leading, middle, trailing, largeTitle;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _BarToolbarLayout(
      Directionality.of(context),
      topInset,
      trailingOffset,
    ),
    children: [
      if (largeTitle != null) LayoutId(id: #large, child: largeTitle!),
      if (leading != null) LayoutId(id: #leading, child: leading!),
      if (middle != null) LayoutId(id: #middle, child: middle!),
      if (trailing != null) LayoutId(id: #trailing, child: trailing!),
    ],
  );
}

class _BarToolbarLayout extends MultiChildLayoutDelegate {
  _BarToolbarLayout(this.direction, this.topInset, this.trailingOffset);

  final TextDirection direction;
  final double topInset, trailingOffset;
  static const _gap = 6.0;
  static const _barHeight = 44.0;

  @override
  void performLayout(Size size) {
    final rtl = direction == TextDirection.rtl;
    double place(Symbol id, {required bool atStart}) {
      if (!hasChild(id)) return 0;
      final child = layoutChild(
        id,
        BoxConstraints(maxWidth: size.width, maxHeight: _barHeight),
      );
      final onLeft = atStart != rtl;
      final offset = atStart
          ? 0.0
          : math.min(
              trailingOffset,
              math.max(0, size.height - topInset - _barHeight),
            );
      positionChild(
        id,
        Offset(
          onLeft ? 0 : size.width - child.width,
          topInset + (_barHeight - child.height) / 2 + offset,
        ),
      );
      return child.width;
    }

    final lead = place(#leading, atStart: true);
    final trail = place(#trailing, atStart: false);
    if (hasChild(#large)) {
      final width = math.max(0.0, size.width - (trail > 0 ? trail + _gap : 0));
      final height = math.max(0.0, size.height - topInset - _barHeight);
      layoutChild(#large, BoxConstraints.tight(Size(width, height)));
      positionChild(
        #large,
        Offset(rtl ? size.width - width : 0, topInset + _barHeight),
      );
    }
    if (!hasChild(#middle)) return;
    // Space between the buttons, in physical left/right terms.
    final left = (rtl ? trail : lead) + (lead + trail > 0 ? _gap : 0);
    final right =
        size.width - (rtl ? lead : trail) - (lead + trail > 0 ? _gap : 0);
    final available = (right - left).clamp(0.0, size.width);
    final title = layoutChild(
      #middle,
      BoxConstraints(maxWidth: available, maxHeight: _barHeight),
    );
    final centred = (size.width - title.width) / 2;
    final x = centred
        .clamp(left, math.max(left, right - title.width))
        .toDouble();
    positionChild(
      #middle,
      Offset(x, topInset + (_barHeight - title.height) / 2),
    );
  }

  @override
  bool shouldRelayout(_BarToolbarLayout old) =>
      old.direction != direction ||
      old.topInset != topInset ||
      old.trailingOffset != trailingOffset;
}

/// Inline bar title. It is 17 pt semibold; when it does not fit between the
/// bar buttons it first shrinks (down to [minSize], like iOS shrink-to-fit
/// titles) and only then ends in an ellipsis.
class _BarTitle extends StatelessWidget {
  const _BarTitle({required this.title, required this.color});

  final String title;
  final Color color;

  static const size = 17.0;
  static const minSize = 14.0;

  /// Font size for a title that measures [naturalWidth] at [size] when
  /// [available] px are free.
  @visibleForTesting
  static double fittedSize(double naturalWidth, double available) =>
      naturalWidth <= available || naturalWidth <= 0
      ? size
      : (size * (available - 1) / naturalWidth).clamp(minSize, size);

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(
      TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: color),
    );
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: title, style: base),
          textDirection: direction,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final fitted = fittedSize(painter.width, constraints.maxWidth);
        painter.dispose();
        return Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: base.copyWith(fontSize: fitted),
        );
      },
    );
  }
}
