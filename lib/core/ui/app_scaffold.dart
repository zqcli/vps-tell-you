import 'dart:math' as math;

import 'package:flutter/cupertino.dart'
    show
        CupertinoButton,
        CupertinoPageScaffoldBackgroundColor,
        CupertinoSliverRefreshControl,
        showCupertinoSheet;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HapticFeedback, SystemUiOverlayStyle;

import '../../l10n/locale_preference.dart';
import '../app_palette.dart';
import 'app_glass.dart';
import 'app_nav_motion.dart';
import 'app_scroll_edge.dart';

/// Button for the navigation bar, following the iOS 26 bar-item rules:
///
/// * **Secondary** (default): monochrome – the glyph / label uses the text
///   colour. Neighbouring secondary buttons of `AppScaffold.actions` are
///   grouped into one solid capsule.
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
  /// Icon button with a 44 pt target around a 36 pt circle.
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
            width: _height,
            height: _height,
            child: Center(
              child: Icon(icon, size: bare ? 24 : 22, color: fg),
            ),
          )
        : Padding(
            padding: EdgeInsets.symmetric(horizontal: primary ? 12 : 9),
            child: SizedBox(
              height: _height,
              child: Center(
                widthFactor: 1,
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.25,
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
            ),
          );
    final button = CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(44),
      onPressed: onPressed,
      child: child,
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }

  @override
  Widget build(BuildContext context) {
    // Inside a shared capsule only the glyph is drawn.
    final scope = context.getInheritedWidgetOfExactType<_NavGroupScope>();
    final item = _item(context);
    return Semantics(
      container: true,
      child: bare || scope != null
          ? item
          : _NavCapsule(
              primary: primary,
              enabled: onPressed != null,
              children: [item],
            ),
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
    return Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: primary ? (enabled ? p.primary : p.fill) : p.surface,
                borderRadius: AppGlass.capsule,
              ),
            ),
          ),
        ),
        _NavGroupScope(
          child: Row(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ],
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
          child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.surface),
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
  final _scrollPixels = ValueNotifier<double>(0);

  @override
  void dispose() {
    _scrollPixels.dispose();
    super.dispose();
  }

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

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth == 0) {
      final pixels = notification.metrics.pixels.clamp(0.0, 200.0);
      if ((pixels - _scrollPixels.value).abs() >= .5 ||
          (pixels == 0 && _scrollPixels.value != 0)) {
        _scrollPixels.value = pixels;
      }
    }
    return false;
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
        padding: EdgeInsetsDirectional.only(start: widget.modal ? 12 : 12),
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
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: grouped),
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
        scrollPixels: _scrollPixels,
      ),
    );

    final scroll = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: CustomScrollView(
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
      ),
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

const double _kBarHeight = 44;
const double _kRootLargeTopGap = 14;
const double _kLargeTitleExtent = 54;
const double _kLargeTitleSize = 32;

/// Linear 0…1 ramp of [v] between [from] and [to].
double _ramp(double v, double from, double to) =>
    ((v - from) / (to - from)).clamp(0.0, 1.0);

/// Pinned navigation bar of [AppScaffold].
///
/// The scroll offset drives the layout and title handoff:
///
/// * on root large-title pages (`leading == null`), the large title and
///   trailing action sit near the top below the status bar (avoiding an empty
///   44 px band above them) and glide smoothly into the compact 44 px bar;
/// * on pushed large-title pages (`leading != null`), the back button and
///   trailing actions share the top 44 px row and the full-width large title
///   sits underneath;
/// * the centred **inline title** fades in as the large one disappears;
/// * the **scroll-edge effect** ([AppScrollEdge]) – blur / tint / soft edge,
///   or the classic bar fill without glass – grows while content passes under
///   the bar.
///
/// Small-title pages (`largeExtent == 0`, sheets) read the true scroll offset
/// from [scrollPixels] so `revealTitleOnScroll` and the edge blur reach full
/// opacity even when `topInset == 0` (landscape or modals).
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
    required this.scrollPixels,
  });

  final double topInset;
  final String title;
  final Widget? leading, trailing;
  final AppPalette palette;
  final bool revealTitleOnScroll, modal;
  final double largeExtent;
  final ValueListenable<double> scrollPixels;

  // A page sheet starts below the status bar, so it needs no top inset.
  double get _top => modal ? 0 : topInset;
  double get _toolbar => _top + _kBarHeight;
  bool get _rootLarge => largeExtent > 0 && leading == null;

  @override
  double get minExtent => _toolbar;

  @override
  double get maxExtent => largeExtent > 0
      ? (_rootLarge
            ? _top + _kRootLargeTopGap + largeExtent
            : _toolbar + largeExtent)
      : _toolbar;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final s = shrinkOffset;
    final large = largeExtent;
    final rootLarge = _rootLarge;
    final collapse = maxExtent - minExtent;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    Widget buildBar(double pixels) {
      final scroll = math.max(s, pixels);
      final double edge;
      final double inlineOpacity;
      if (large > 0) {
        edge = _ramp(scroll, collapse * .45, collapse + 20);
        // Pushed titles lose their space below the toolbar much earlier.
        final handoff = rootLarge ? collapse * .68 : 10.0;
        inlineOpacity = reduceMotion
            ? (scroll >= handoff ? 1 : 0)
            : _ramp(scroll, handoff - 3, handoff + 3);
      } else {
        edge = _ramp(scroll, 0, 24);
        inlineOpacity = revealTitleOnScroll ? _ramp(scroll, 40, 70) : 1;
      }

      final progress = large > 0 && collapse > 0 ? _ramp(s, 0, collapse) : 1.0;
      // With Reduce Motion both items simply centre in the available height.
      final gap = reduceMotion ? 0.0 : _kRootLargeTopGap * (1 - progress);
      final trailingOffset = rootLarge
          ? (collapse * (1 - progress) + gap) / 2
          : 0.0;
      final largeTitleTop = rootLarge ? _top + gap : _toolbar;

      Widget? largeTitle;
      if (large > 0) {
        // The inline title owns the single persistent heading node.
        largeTitle = ClipRect(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Opacity(
              opacity: 1 - inlineOpacity,
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: _kLargeTitleSize,
                        height: 1.15,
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
              rootLarge: rootLarge,
              largeTitleTop: largeTitleTop,
              trailingOffset: trailingOffset,
              leading: leading,
              trailing: trailing,
              largeTitle: largeTitle,
              middle: Opacity(
                opacity: inlineOpacity,
                alwaysIncludeSemantics: large > 0,
                child: Semantics(
                  container: true,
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
        ],
      );
    }

    if (large == 0) {
      return ValueListenableBuilder<double>(
        valueListenable: scrollPixels,
        builder: (context, pixels, _) => buildBar(pixels),
      );
    }
    return buildBar(0);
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
      largeExtent != old.largeExtent ||
      scrollPixels != old.scrollPixels;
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
    required this.rootLarge,
    required this.largeTitleTop,
    required this.trailingOffset,
    this.leading,
    this.middle,
    this.trailing,
    this.largeTitle,
  });

  final double topInset, largeTitleTop, trailingOffset;
  final bool rootLarge;
  final Widget? leading, middle, trailing, largeTitle;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _BarToolbarLayout(
      Directionality.of(context),
      topInset,
      rootLarge,
      largeTitleTop,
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
  _BarToolbarLayout(
    this.direction,
    this.topInset,
    this.rootLarge,
    this.largeTitleTop,
    this.trailingOffset,
  );

  final TextDirection direction;
  final bool rootLarge;
  final double topInset, largeTitleTop, trailingOffset;
  static const _gap = 6.0;
  static const _barHeight = _kBarHeight;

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
              math.max(0.0, size.height - topInset - _barHeight),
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
      final width = math.max(
        0.0,
        size.width - (rootLarge && trail > 0 ? trail + _gap : 0),
      );
      final height = math.max(0.0, size.height - largeTitleTop);
      layoutChild(#large, BoxConstraints.tight(Size(width, height)));
      positionChild(
        #large,
        Offset(rtl ? size.width - width : 0, largeTitleTop),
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
      old.rootLarge != rootLarge ||
      old.largeTitleTop != largeTitleTop ||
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
